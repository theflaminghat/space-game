extends SceneTree

## What the December 2026 economy audit found, each held to its fix.
##
## ── What was wrong ──
##
## SPENDING BEFORE INCOME. A frame's draws on the reserve and the stores ran before its generation
## was credited and its ore dug: on the reserve the frame before had left, clamped to its cap.  A
## long fast-forward frame could spend one full reserve at most, so at 10⁶× the Disassembler ran
## 33 000× slower per game-day than at 1×, Hydroponics Bays got a fortieth of their power, coal
## plants idled beside a growing coal pile, and the star lifters and core mixers slowed at every
## rung whose frame asked for more than the cap.
##
## STARVATION BY FRAME. Deaths were pop·(1 − e^(−k·unfed·dd)), which overshoots in a long frame:
## one year-long frame of a 4 % shortfall killed a quarter of the world, a 10⁹× frame everyone.
##
## MOON DISASSEMBLY. A moon has no mass in PlanetData, so its binding energy was 0 and it came
## apart for nothing, and every moon carries one generic crust of ~1.1e25 g.
##
## MATTER CAP. The cap clamped the readout and nothing else: the stores filled to four times it.
##
## FREE FACTORY FLOOR. A production line on Luna or an unsettled Mercury got BASE_MC of its own,
## which nobody staffed: Luna doubled Earth's output from Earth's stores.
##
## UNFED HABITATS. An Orbital Habitat at the Sun or over Luna was promised people, got migrants,
## and nothing fed them or counted them.
##
## UNFED CAPACITY. A Climate-Controlled Farm with no CO₂ or NH₃ added its full arable capacity.
##
## IDLE STORAGE. Depots, batteries, the Space Elevator and Bunkers switched off kept their effect.
##
## HUD ENERGY. The top bar's net energy left out the habitats' and farms' draws on the reserve.
##
## INFO COMPUTE. The planet page's compute left the policy multiplier off the people's share.
##
## DEAD BUILD RULES. An automation rule for a structure that can never stand on its world was
## accepted and listed like any other.

## Every frame here is driven by hand at the 10 000× rung, so the real-time delta the game sees
## stays under a few seconds: an autosave timer the player has turned on never comes due.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## The sandbox, outside user://saves so it never shows in the load list.
const SANDBOX := "user://econ_audit_sandbox.json"

var rt: Node
var ss: Node

## A fresh game, held still: the tree paused so only the calls made here move it.
func _enter(load_path: String = "") -> Node:
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = load_path != ""
	if load_path != "":
		gs.current_save_path = load_path
	gs.setup = {"neighbours": 0, "front": 0}
	paused = false
	ss.ui_paused = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30):
		await process_frame
	paused = true
	ss.paused = false
	ss.ui_paused = false
	return current_scene

## Fast mode (the 10 000× rung), so a frame of any length is one economy step.
func _fast(g: Node) -> float:
	g._user_speed_mult = 1.0e4
	ss.seconds_per_day = g.TIMESCALE_BASE / 1.0e4
	g.time_accum = 0.0
	return ss.seconds_per_day

func _step(g: Node, days: float, frames: int) -> void:
	var spd: float = ss.seconds_per_day
	for _i in range(frames):
		g._process(spd * days)
		if not g._pending_threat.is_empty():
			g._on_threat_accept()
		ss.paused = false
		ss.ui_paused = false

func _unlock_all() -> void:
	for n in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))

func _removed(g: Node, body: String) -> float:
	var t := 0.0
	for layer in g._body_removed.get(body, {}):
		for c in g._body_removed[body][layer]:
			t += float(g._body_removed[body][layer][c])
	return t

func _food(g: Node, world: String = "earth") -> float:
	var inv: Dictionary = g._planet_inv(world)
	var t := 0.0
	for fk in g.FOOD_TYPES:
		t += float(inv.get(fk, 0.0))
	return t

func _close(a: float, b: float, rel: float) -> bool:
	return absf(a - b) <= rel * maxf(absf(a), absf(b)) + 1e-9

func _run() -> void:
	rt = root.get_node("ResearchTree")
	ss = root.get_node("SolarSystem")
	await _income_first()
	await _star_work()
	await _starvation()
	await _matter_cap()
	await _worlds_and_lines()
	await _capacity_and_readouts()
	await _build_rules()
	print("FAILS: ", fails)
	quit()

# ── Income before spending: the same span at two frame sizes ─────────────────

## Earth on fusion with a thousand Hydroponics Bays, and a Disassembler on Mercury asking for far
## more power than there is: it takes what is left, so what it takes measures the frame's income.
func _rig_disassembly(g: Node) -> void:
	_unlock_all()
	g.colonized_planets.append("mercury")
	g.world_pop["mercury"] = 1.0e6
	g.planet_buildings["mercury"] = ["Planetary Disassembler", "Orbital Habitat"]
	for _i in range(1000):
		g.planet_buildings["earth"].append("Hydroponics Bay")
	for _i in range(3000):
		g.planet_buildings["earth"].append("Fusion Reactor")
	g._add_stockpile("He3", 1.0e18, "earth")
	g._mark_prod_dirty()
	g._get_total_production()
	rt.resources["energy"] = 0.0

func _income_first() -> void:
	var out: Array = []
	for spec in [[1.0, 730], [365.25, 2]]:
		var g: Node = await _enter()
		_rig_disassembly(g)
		_fast(g)
		var cap: float = float(g._cached_storage_caps["energy"])
		_step(g, float(spec[0]), int(spec[1]))
		out.append({"days": float(spec[0]) * float(spec[1]), "cap": cap,
			"dug": _removed(g, "mercury"),
			"hydro": float(g._fuel_factor.get("earth", {}).get("Hydroponics Bay", -1.0)),
			"coal": float(g._fuel_factor.get("earth", {}).get("Coal Plant", -1.0)),
			"co2": float(g.atmospheric_co2.get("earth", 0.0)),
			"food": _food(g), "pop": float(g.world_pop.get("earth", 0.0))})
	var a: Dictionary = out[0]
	var b: Dictionary = out[1]
	check(a["dug"] > 0.0, "the Disassembler takes Mercury apart: %s g" % a["dug"])
	check(_close(a["dug"], b["dug"], 0.02),
		"two years of disassembly the same in day-long and year-long frames: %s vs %s g" % [a["dug"], b["dug"]])
	check(a["hydro"] == 1.0 and b["hydro"] == 1.0,
		"Hydroponics fully powered in both, generation being 30× their draw: %s / %s" % [a["hydro"], b["hydro"]])
	check(a["coal"] == 1.0 and b["coal"] == 1.0,
		"coal plants burn the year's coal as it is dug: %s / %s" % [a["coal"], b["coal"]])
	check(_close(a["co2"], b["co2"], 0.02), "the same CO₂: %s vs %s" % [a["co2"], b["co2"]])
	check(_close(a["food"], b["food"], 0.05), "the same larder: %s vs %s" % [a["food"], b["food"]])
	check(_close(a["pop"], b["pop"], 0.001), "the same people: %s vs %s" % [a["pop"], b["pop"]])

## The sandbox's star lifters and core mixers draw 6.7e23 W against a 5.4e27 W·day reserve, so a
## century-long frame asks for five reserves.  Lifted per year must not care.
func _star_work() -> void:
	load("res://sandbox_save.gd").write(SANDBOX)
	var out: Array = []
	for spec in [[365.25, 100], [36525.0, 1]]:
		var g: Node = await _enter(SANDBOX)
		g.year = 20000000
		g._update_timescale()
		g._extinction_checked_year = g.year
		var far: int = g.year + 2000000000
		g._next_impact_year = far
		g._next_pandemic_year = far
		g._next_nuclear_year = far
		g._next_ai_year = far
		g.incoming_attacks = []
		_fast(g)
		var m0: float = ss.star_lifted_msun
		var a0: float = ss.star_age_offset_years
		var want: float = g.star_lift_demand_w() * float(spec[0])
		var cap: float = float(g._cached_storage_caps.get("energy", 0.0))
		_step(g, float(spec[0]), int(spec[1]))
		out.append({"lift": ss.star_lifted_msun - m0, "young": ss.star_age_offset_years - a0,
			"rate": g._star_lift_rate_w, "demand": g.star_lift_demand_w(),
			"want": want, "cap": cap})
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SANDBOX))
	var a: Dictionary = out[0]
	var b: Dictionary = out[1]
	check(b["want"] > b["cap"] * 2.0,
		"the long frame asks for more than the reserve holds (%s of %s), as at the top rungs" % [b["want"], b["cap"]])
	check(a["lift"] > 0.0 and _close(a["lift"], b["lift"], 1e-3),
		"a century of lifting the same in year-long and century-long frames: %s vs %s M☉" % [a["lift"], b["lift"]])
	check(a["young"] > 0.0 and _close(a["young"], b["young"], 1e-3),
		"and of core mixing: %s vs %s yr" % [a["young"], b["young"]])
	check(_close(b["rate"], b["demand"], 1e-6),
		"the lifters drew their whole demand through the long frame: %s of %s W" % [b["rate"], b["demand"]])

# ── Starvation is a share of the unfed ────────────────────────────────────────

func _set_food(g: Node, grams: float) -> void:
	var inv: Dictionary = g._planet_inv("earth")
	for fk in g.FOOD_TYPES:
		inv[fk] = 0.0
	inv["Wheat"] = grams

func _starvation() -> void:
	var g: Node = await _enter()
	ss.paused = true
	var P: float = 1.0e10
	var daily: float = 0.96 * P * g.FOOD_PER_CAPITA   # a 4 % shortfall at the starting headcount
	g.world_pop["earth"] = P
	for _d in range(365):
		_set_food(g, daily)
		g._consume_food(1.0)
	var by_day: float = float(g.world_pop["earth"])
	g.world_pop["earth"] = P
	_set_food(g, daily * 365.0)
	g._consume_food(365.0)
	var by_year: float = float(g.world_pop["earth"])
	var dd: float = (1.0 / 60.0) / 2.5e-10   # one frame at the 10⁹× rung
	g.world_pop["earth"] = P
	_set_food(g, daily * dd)
	g._consume_food(dd)
	var by_aeon: float = float(g.world_pop["earth"])
	check(P - by_day <= 0.04 * P * 1.0001, "a year of day-long frames loses no more than the unfed 4 %%: %s" % (1.0 - by_day / P))
	check(_close(by_day, by_year, 1e-4), "a year-long frame the same: %s vs %s" % [by_day, by_year])
	check(P - by_aeon <= 0.04 * P * 1.0001 and P - by_aeon >= 0.039 * P,
		"a 10⁹× frame loses the unfed share, not everyone: %s" % (1.0 - by_aeon / P))
	g.world_pop["earth"] = P
	_set_food(g, 0.999 * P * g.FOOD_PER_CAPITA * dd)
	g._consume_food(dd)
	check(float(g.world_pop["earth"]) >= 0.998 * P, "a 0.1 %% shortfall costs about 0.1 %%: %s" % float(g.world_pop["earth"]))
	ss.paused = false

# ── The Matter cap holds the stores ───────────────────────────────────────────

func _matter_cap() -> void:
	var out: Array = []
	for spec in [[10.0, 80], [400.0, 2]]:
		var g: Node = await _enter()
		_fast(g)
		var pool0: float = float(rt.resources["minerals"])
		check(_close(pool0, g._solar_matter_total(), 1e-9), "the Matter readout is what the stores hold at the start")
		_step(g, float(spec[0]), int(spec[1]))
		var cap: float = float(g._cached_storage_caps["minerals"])
		var pool: float = float(rt.resources["minerals"])
		var food: float = _food(g)
		out.append({"food": food, "rock": pool - food})
		check(_close(pool, g._solar_matter_total(), 1e-6),
			"%s-day frames: the readout is still what the stores hold: %s vs %s" % [spec[0], pool, g._solar_matter_total()])
		check(pool - food <= cap * (1.0 + 1e-9),
			"%s-day frames: the mines fill the stores to the cap and no further: %s of %s" % [spec[0], pool - food, cap])
		# Full, the stores take in no more rock however long the mines keep digging.
		var rock0: float = pool - food
		_step(g, float(spec[0]), 3)
		var rock1: float = float(rt.resources["minerals"]) - _food(g)
		check(rock1 <= rock0 * (1.0 + 1e-9), "a full store gains no rock: %s → %s" % [rock0, rock1])
		check(_food(g) > food, "but the harvest is kept: %s → %s" % [food, _food(g)])
	check(_close(out[0]["food"], out[1]["food"], 0.05),
		"the larder the same in 10- and 400-day frames: %s vs %s" % [out[0]["food"], out[1]["food"]])

# ── Moons, settled worlds, habitats ──────────────────────────────────────────

func _worlds_and_lines() -> void:
	var g: Node = await _enter()
	_unlock_all()
	# The Disassembler does not fit a moon, is not offered there, and one standing does nothing.
	var d: Dictionary = g._find_building_def("Planetary Disassembler")
	check(not g._fits_body(d, "earth_moon_0"), "a Disassembler does not fit Luna")
	check(g._fits_body(d, "mercury"), "it fits Mercury")
	for res in d["cost"]:
		g._add_stockpile(res, float(d["cost"][res]) * 10.0, "earth")
	rt.resources["energy"] = float(g._cached_storage_caps["energy"])
	check(not g.try_build("earth_moon_0", "Planetary Disassembler"), "and Luna refuses one")
	g.current_planet = "earth_moon_0"
	var offered := false
	for e in g._get_catalog_for_display():
		if str(e["name"]).begins_with("Planetary Disassembler"):
			offered = true
	check(not offered, "the build list does not offer one on Luna")
	g.current_planet = "earth"
	g.planet_buildings["earth_moon_0"] = ["Planetary Disassembler"]
	g._mark_prod_dirty()
	g._get_total_production()
	var r0: float = _removed(g, "earth_moon_0")
	for _i in range(10):
		rt.resources["energy"] = 0.0
		g._run_disassembly(1.0)
	check(_removed(g, "earth_moon_0") == r0, "one an old save left on Luna takes nothing")
	g.planet_buildings.erase("earth_moon_0")
	g._mark_prod_dirty()
	g._get_total_production()   # as _process does before the lines run

	# A production line has no floor where nothing is built.
	rt.resources["energy"] = float(g._cached_storage_caps["energy"])
	g._add_stockpile("Fe2O3", 1.0e18, "earth")
	g._add_stockpile("Coal", 1.0e18, "earth")
	g._add_stockpile("CaCO3", 1.0e18, "earth")
	var jobs: Array = g._production_jobs.duplicate(true)
	for j in jobs:
		if j["recipe"] == "Iron Smelting":
			j["rate"] = 1.0e12
	g._on_production_changed(jobs)
	g._process_production(0.0001)
	var fe0: float = float(g._planet_inv("earth").get("Fe", 0.0))
	g._process_production(1.0)
	var earth_alone: float = float(g._planet_inv("earth").get("Fe", 0.0)) - fe0
	jobs.append({"id": 999, "recipe": "Iron Smelting", "planet": "earth_moon_0", "rate": 1.0e12})
	g._add_stockpile("Fe2O3", 1.0e15, "mercury")
	g._add_stockpile("Coal", 1.0e15, "mercury")
	jobs.append({"id": 1000, "recipe": "Iron Smelting", "planet": "mercury", "rate": 1.0e12})
	g._on_production_changed(jobs)
	g._process_production(0.0001)
	fe0 = float(g._planet_inv("earth").get("Fe", 0.0))
	var m0: float = float(g._planet_inv("mercury").get("Fe", 0.0))
	g._process_production(1.0)
	var with_luna: float = float(g._planet_inv("earth").get("Fe", 0.0)) - fe0
	check(earth_alone > 0.0 and _close(earth_alone, with_luna, 1e-9),
		"a line on Luna adds nothing to Earth's: %s vs %s" % [earth_alone, with_luna])
	check(float(g._planet_inv("mercury").get("Fe", 0.0)) == m0, "and one on an unsettled Mercury makes nothing")
	check(g.production_site("earth") and not g.production_site("earth_moon_0") and not g.production_site("mercury"),
		"Earth is a production site; Luna and Mercury with nothing built are not")
	g.production_panel.set_planet("earth_moon_0")
	check(g.production_panel._add_button.disabled, "the Production tab does not offer a line on Luna")
	g.production_panel.set_planet("earth")
	check(g.production_panel.can_host.is_valid() and g.production_panel._site_open(), "and does on Earth")
	jobs = jobs.slice(0, jobs.size() - 2)
	g._on_production_changed(jobs)

	# Habitats at the Sun and over Luna are lived in, fed and counted.
	for res in ["Steel", "Al", "Glass", "Plastic", "Superconductor"]:
		g._add_stockpile(res, 1.0e15, "sun")
		g._add_stockpile(res, 1.0e15, "earth")
	rt.resources["energy"] = float(g._cached_storage_caps["energy"])
	for _i in range(5):
		g.try_build("sun", "Orbital Habitat")
		g.try_build("earth_moon_0", "Orbital Habitat")
	for p in ["sun", "earth_moon_0"]:
		for job in g.build_queue.get(p, []).duplicate():
			g._complete_build(p, job)
		g.build_queue.erase(p)
	g._mark_prod_dirty()
	g._get_total_production()
	check(g._count_building("sun", "Orbital Habitat") > 0 and g._count_building("earth_moon_0", "Orbital Habitat") > 0,
		"habitats stand at the Sun and over Luna")
	_fast(g)
	_step(g, 20.0, 200)
	var worlds: Array = g._system_pop_worlds()
	check(worlds.has("sun") and worlds.has("earth_moon_0"), "both are walked as homes: %s" % [worlds])
	check(float(g.world_pop.get("earth_moon_0", 0.0)) > 0.0, "people live over Luna: %s" % g.world_pop.get("earth_moon_0", 0.0))
	check(g._famine.has("sun"), "the Sun's habitat is fed from its own stores, which hold no food")
	var sum := 0.0
	for w in worlds:
		sum += float(g.world_pop.get(w, 0.0))
	check(_close(sum, g._solar_population(), 1e-9), "and the workforce counts them: %s vs %s" % [sum, g._solar_population()])

# ── Capacity that needs inputs or the switch on; the two readouts ─────────────

func _capacity_and_readouts() -> void:
	var g: Node = await _enter()
	_unlock_all()
	g._get_total_production()
	# Storage, the elevator and the Bunkers count switched-on copies.
	var mcap_on: float = float(g._cached_storage_caps["minerals"])
	g.set_active_count("earth", "Matter Depot", 0)
	g._get_total_production()
	check(float(g._cached_storage_caps["minerals"]) < mcap_on * 0.1,
		"idle depots hold nothing: %s → %s" % [mcap_on, g._cached_storage_caps["minerals"]])
	g.set_active_count("earth", "Matter Depot", g._count_building("earth", "Matter Depot"))
	for _i in range(100):
		g.planet_buildings["earth"].append("Battery Bank")
	g.planet_buildings["earth"].append("Space Elevator")
	for _i in range(10):
		g.planet_buildings["earth"].append("Bunker")
	g._mark_prod_dirty("earth")
	g._get_total_production()
	var ecap_on: float = float(g._cached_storage_caps["energy"])
	var mods_on: Dictionary = g._planet_launch_mods("earth")
	var shelter_on: float = g._shelter_capacity("earth")
	check(float(mods_on["cost"]) < 1.0 and shelter_on > 0.0, "an elevator and Bunkers on: %s, %s" % [mods_on, shelter_on])
	g.set_active_count("earth", "Battery Bank", 0)
	g.set_active_count("earth", "Space Elevator", 0)
	g.set_active_count("earth", "Bunker", 0)
	g._get_total_production()
	check(float(g._cached_storage_caps["energy"]) < ecap_on, "idle batteries hold nothing: %s → %s" % [ecap_on, g._cached_storage_caps["energy"]])
	check(float(g._planet_launch_mods("earth")["cost"]) == 1.0, "an idle elevator cuts no launch bill")
	check(g._shelter_capacity("earth") == 0.0, "idle Bunkers shelter nobody")
	for b in ["Battery Bank", "Space Elevator", "Bunker"]:
		g.set_active_count("earth", b, g._count_building("earth", b))

	# Climate-Controlled Farms grow only what their inputs allow.
	var inv: Dictionary = g._planet_inv("earth")
	inv.erase("CO2")
	inv.erase("NH3")
	var f0: float = g._pool_built("farm", "earth")
	for _i in range(2000):
		g.planet_buildings["earth"].append("Climate-Controlled Farm")
	g._mark_prod_dirty("earth")
	g._get_total_production()
	_fast(g)
	rt.resources["energy"] = float(g._cached_storage_caps["energy"])
	_step(g, 1.0, 1)
	check(float(g._fuel_factor["earth"].get("Climate-Controlled Farm", -1.0)) == 0.0, "with no CO₂ or NH₃ they stand idle")
	check(_close(g._pool_built("farm", "earth"), f0, 1e-9),
		"and add no arable capacity: %s vs %s" % [g._pool_built("farm", "earth"), f0])
	g._add_stockpile("CO2", 1.0e18, "earth")
	g._add_stockpile("NH3", 1.0e18, "earth")
	_step(g, 1.0, 1)
	check(g._pool_built("farm", "earth") > f0 * 1.1, "fed, they do: %s vs %s" % [g._pool_built("farm", "earth"), f0])

	# The top bar's net energy is what the reserve gains.
	g = await _enter()
	_unlock_all()
	g._on_production_changed([])
	g.production_panel.load_jobs([])
	for _i in range(3000):
		g.planet_buildings["earth"].append("Fusion Reactor")
	g._add_stockpile("He3", 1.0e18, "earth")
	for _i in range(2000):
		g.planet_buildings["earth"].append("Hydroponics Bay")
	g._mark_prod_dirty("earth")
	g._get_total_production()
	rt.resources["energy"] = float(g._cached_storage_caps["energy"]) * 0.25
	_fast(g)
	var e0: float = float(rt.resources["energy"])
	_step(g, 1.0, 10)
	var per_day: float = (float(rt.resources["energy"]) - e0) / 10.0
	check(g._life_support_rate_w > 3.9e11, "the Hydroponics Bays draw on the reserve: %s W" % g._life_support_rate_w)
	check(_close(g.net_energy_w(), per_day, 1e-6),
		"the top bar's net energy is what the reserve gains: %s vs %s W" % [g.net_energy_w(), per_day])

	# The planet page's compute, Earth being the whole civilisation, is the top bar's.
	g = await _enter()
	g._process(ss.seconds_per_day * 9.0)
	check(g._inhabited_worlds() == ["earth"], "Earth is the one inhabited world")
	check(g._policy_compute_mult() != 1.0, "policy moves compute at the start: %s" % g._policy_compute_mult())
	var info: float = float(g.get_planet_data("earth")["compute"])
	check(_close(info, g._get_compute_rate(), 1e-9), "the planet page's compute is the global figure: %s vs %s" % [info, g._get_compute_rate()])

# ── Automation build rules that cannot fire ───────────────────────────────────

func _build_rules() -> void:
	var g: Node = await _enter()
	_unlock_all()
	var ap: Node = g.sidebar.automation_panel
	var rules := [
		{"id": 1, "type": "build", "planet": "earth", "building": "Swarm Collector Array", "target": 5, "enabled": true},
		{"id": 2, "type": "build", "planet": "jupiter", "building": "Thermal Radiator", "target": 5, "enabled": true},
		{"id": 3, "type": "build", "planet": "mars", "building": "Mine", "target": 5, "enabled": true},
		{"id": 4, "type": "build", "planet": "earth", "building": "Mine", "target": 5, "enabled": true},
	]
	ap.load_rules(rules)
	g._automation_rules = rules
	g.refresh_automation_panel()
	check(ap._describe(rules[0]).contains("never fires"), "a swarm array on Earth never fires: %s" % ap._describe(rules[0]))
	check(ap._describe(rules[1]).contains("never fires"), "a Thermal Radiator on Jupiter never fires: %s" % ap._describe(rules[1]))
	check(ap._describe(rules[2]).contains("not firing") and ap._describe(rules[2]).contains("settled"),
		"a Mine on an unsettled Mars is held until it is settled: %s" % ap._describe(rules[2]))
	check(not ap._describe(rules[3]).contains("⚠"), "a Mine on Earth is fine: %s" % ap._describe(rules[3]))
	# The form greys what cannot stand on the chosen world.
	var jup: int = ap.PLANETS.find("Jupiter")
	ap._b_planet.select(jup)
	ap._refresh_build_validity()
	var greyed := false
	var mine_ok := true
	for i in range(ap._b_class.item_count):
		if ap._b_class.is_item_separator(i):
			continue
		var bn: String = str(ap._b_class.get_item_metadata(i))
		if bn == "Thermal Radiator":
			greyed = ap._b_class.is_item_disabled(i)
		if bn == "Mine":
			mine_ok = not ap._b_class.is_item_disabled(i)
	check(greyed, "the build form greys a Thermal Radiator for Jupiter")
	check(not mine_ok, "and a Mine, with no ground to stand on")
	check(not ap._b_class.is_item_disabled(ap._b_class.selected), "the selection is moved onto something that fits")
