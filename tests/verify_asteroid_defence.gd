extends SceneTree
## An impactor's approach is fought over: diverted once early, then shot at by every laser as it
## recharges, until it breaks up or arrives.
##
## ── What was asked ──
##
## The asteroid warning offered one thing, an Orbital Laser shot that always worked.  Now the
## first warning also offers diverting the rock with rockets and propellant, and only that first
## warning does.  A diversion or a laser shot can fail, and after one does the player is given
## further shots until the rock arrives.  Each laser has a cooldown of its own, so more lasers
## are more shots.
##
## ── What is checked ──
##
## THE FIRST WARNING. It counts down from IMPACT_WARNING_DAYS and offers the diversion, with its
## price, beside the laser.  Without rockets it says what is missing, and before rocketry that it
## is not researched; neither offers the button.  It pays in the densest propellant there is
## enough of.
## DIVERTING. It spends the rockets and the propellant either way.  When it works the rock passes
## by: no warning, no deaths, the clock back.  When it fails the warning comes back DIVERT_DAYS on
## with the news and no second diversion.
## THE LASERS. A miss brings the warning back with the news, and no diversion.  One laser fires at
## day 0, 60 and 120, the button saying how long to wait, and then has nothing before arrival:
## Brace is the only answer, and it lands, leaving the laser, which is in orbit.  Three lasers
## fire three times at day 0, then wait.  A hit destroys it with nobody lost.  With no charge, no
## reserve and no grid there is no button, and a click charges nothing (the charge and the grid
## are verify_laser_charge's).  The
## outcome of every attempt is keyed to the rock, so a reload meets the same misses.
## STANDING ORDERS fire every laser as it recharges.  A hit raises nothing; all misses raise the
## warning saying so, with no diversion left and nothing to fire.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _announced(g: Node, from: int, title: String) -> bool:
	var list: Array = g._pending_event_notifications
	for i in range(from, list.size()):
		if str((list[i] as Dictionary).get("title", "")) == title:
			return true
	return false

## The first scheduled year from `from` whose rolls give `want`: [divert works?, shot 0 hits?, ...].
## A null entry is either.
func _occasion(g: Node, want: Array, from: int = 10_000) -> int:
	for y in range(from, from + 20_000):
		var ok: bool = true
		if want[0] != null and (g._roll("impact_divert", y) < g.DIVERT_SUCCESS) != bool(want[0]):
			ok = false
		for i in range(1, want.size()):
			if want[i] != null and (g._roll("impact_laser", y, i - 1) < g.LASER_HIT_CHANCE) != bool(want[i]):
				ok = false
		if ok:
			return y
	return -1

func _set_lasers(g: Node, n: int) -> void:
	var keep: Array = []
	for b in (g.planet_buildings.get("earth", []) as Array):
		if str(b) != "Orbital Laser":
			keep.append(b)
	for _i in range(n):
		keep.append("Orbital Laser")
	g.planet_buildings["earth"] = keep
	g._mark_prod_dirty("earth")
	g._recompute_production_cache()

func _btn(g: Node, which: String) -> Button:
	var b: Button = g._threat_fire_btn if which == "fire" else g._threat_divert_btn
	return b if b != null and is_instance_valid(b) and not b.is_queued_for_deletion() else null

func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	var MD = load("res://missions.gd")
	g.colonized_planets = []
	g._automation_rules = []
	check(g._impact_targets() == ["earth"], "only Earth can be struck: %s" % str(g._impact_targets()))
	var cost: float = g.sidebar.star_map.laser_energy(0.0)
	var rocket_g: float = float(g.DIVERT_ROCKETS) * MD.ROCKET_UNIT_MASS_G
	var push_j: float = rocket_g * MD.LAUNCH_ENERGY_PER_GRAM * g.DIVERT_ENERGY_FACTOR
	var chem_g: float = push_j / MD.fuel_energy_density("Propellant")
	var inv: Dictionary = g.compound_inventory["earth"]
	rt.force_unlock("early_rocketry")
	var pop0: float = 1.0e9

	# ── The first warning, with nothing to divert with ──
	_set_lasers(g, 1)
	inv["Rocket"] = 0.0
	inv["Propellant"] = 0.0
	rt.resources["energy"] = cost * 100.0
	g.world_pop["earth"] = pop0
	g._raise_asteroid_threat(_occasion(g, [null]))
	check(str(g._pending_threat.get("kind", "")) == "asteroid" and ss.ui_paused, "a rock stops the clock")
	var txt: String = g._threat_body.text
	check(txt.contains("Impact in %d days" % int(g.IMPACT_WARNING_DAYS)), "and counts down: %s" % txt.get_slice("\n", 0))
	check(txt.contains("Diverting it takes %d rockets" % g.DIVERT_ROCKETS) and _btn(g, "divert") == null,
		"short of rockets: says what it takes and offers no diversion")
	check(_btn(g, "fire") != null and _btn(g, "fire").text.begins_with("Fire orbital laser"),
		"the laser is offered: '%s'" % (_btn(g, "fire").text if _btn(g, "fire") else "-"))
	g._on_threat_accept()
	g.world_pop["earth"] = pop0
	_set_lasers(g, 1)

	# ── Diverting it: it works ──
	inv["Rocket"] = rocket_g * 2.0
	inv["Propellant"] = chem_g * 2.0
	var y_div: int = _occasion(g, [true])
	g._raise_asteroid_threat(y_div)
	check(_btn(g, "divert") != null, "with the fleet in store the first warning offers the diversion")
	txt = g._threat_body.text
	check(txt.contains("Chemical Propellant") and txt.contains("%d%%" % int(round(g.DIVERT_SUCCESS * 100.0))),
		"priced in chemical propellant with its odds: %s" % txt)
	var n0: int = g._pending_event_notifications.size()
	g._on_threat_divert()
	check(g._pending_threat.is_empty() and not ss.ui_paused, "a push that works ends it and starts the clock")
	check(_announced(g, n0, "Impactor diverted"), "and says so")
	check(float(g.world_pop["earth"]) == pop0, "nobody dies: %s" % str(g.world_pop["earth"]))
	check(is_equal_approx(float(inv["Rocket"]), rocket_g) and is_equal_approx(float(inv["Propellant"]), chem_g),
		"the rockets and the propellant are spent: %s / %s" % [str(inv["Rocket"]), str(inv["Propellant"])])

	# ── Diverting it: it fails, and is not offered again ──
	inv["Rocket"] = rocket_g * 2.0
	inv["Propellant"] = chem_g * 2.0
	var y_fail: int = _occasion(g, [false, false])
	g._raise_asteroid_threat(y_fail)
	g._on_threat_divert()
	check(not g._pending_threat.is_empty() and ss.ui_paused, "a failed push brings the warning back")
	check(is_equal_approx(float(g._pending_threat["day"]), g.DIVERT_DAYS),
		"%d days on: %s" % [int(g.DIVERT_DAYS), str(g._pending_threat["day"])])
	txt = g._threat_body.text
	check(txt.begins_with("The diversion failed"), "with the news first: %s" % txt.get_slice("\n", 0))
	check(txt.contains("Impact in %d days" % int(g.IMPACT_WARNING_DAYS - g.DIVERT_DAYS)), "and less time")
	check(_btn(g, "divert") == null, "no second diversion")
	check(is_equal_approx(float(inv["Rocket"]), rocket_g), "the fleet is spent anyway")
	var y_fail_rocket_left: float = float(inv["Rocket"])
	g._on_threat_divert()
	check(is_equal_approx(float(inv["Rocket"]), y_fail_rocket_left), "and asking again spends nothing")
	# The laser takes over at day 45: shot 0 misses here, so the next waits for the recharge.
	g._on_threat_fire()
	check(str(g._pending_threat.get("news", "")).begins_with("Laser shot 1"), "the laser misses: %s" % g._pending_threat.get("news", ""))
	check(_btn(g, "fire") != null and _btn(g, "fire").text.begins_with("Wait %d days" % int(g.LASER_COOLDOWN_DAYS)),
		"one laser: the next shot waits for it: '%s'" % (_btn(g, "fire").text if _btn(g, "fire") else "-"))
	g._on_threat_accept()
	_set_lasers(g, 1)

	# ── One laser: three shots, then only Brace, and it lands ──
	g.world_pop["earth"] = pop0
	var y_miss3: int = _occasion(g, [null, false, false, false])
	g._raise_asteroid_threat(y_miss3)
	var e0: float = float(rt.resources["energy"])
	var days: Array = []
	for _i in range(4):
		if g._pending_threat.is_empty() or _btn(g, "fire") == null:
			break
		g._on_threat_fire()
		days.append(int(g._pending_threat.get("day", -1)))
	check(days == [0, 60, 120], "one laser fires at day 0, 60 and 120: %s" % str(days))
	check(is_equal_approx(e0 - float(rt.resources["energy"]), cost * 3.0), "each shot paid for")
	check(_btn(g, "fire") == null and _btn(g, "divert") == null, "then nothing is left to fire")
	check(g._threat_body.text.contains("No laser can recharge before it arrives"), "and the warning says why")
	g._on_threat_accept()
	check(float(g.world_pop["earth"]) < pop0, "braced, it lands: %s" % str(g.world_pop["earth"]))
	check(g._orbital_laser_count() == 1, "and leaves the laser, which is in orbit")

	# ── Three lasers: three shots at once, then the wait; a hit ends it ──
	_set_lasers(g, 3)
	g.world_pop["earth"] = pop0
	var y_hit4: int = _occasion(g, [null, false, false, false, true])
	g._raise_asteroid_threat(y_hit4)
	check(_btn(g, "divert") != null, "the diversion is offered first")
	g._on_threat_fire()
	check(_btn(g, "divert") == null, "and not once a laser has fired")
	g._on_threat_fire()
	g._on_threat_fire()
	check(int(g._pending_threat.get("day", -1)) == 0 and int(g._pending_threat.get("shots", 0)) == 3,
		"three lasers fire three times at day 0: day %s, %s shots" % [str(g._pending_threat.get("day")), str(g._pending_threat.get("shots"))])
	check(_btn(g, "fire") != null and _btn(g, "fire").text.begins_with("Wait"), "then all three are cooling")
	n0 = g._pending_event_notifications.size()
	g._on_threat_fire()
	check(g._pending_threat.is_empty() and not ss.ui_paused, "the fourth shot breaks it up")
	check(_announced(g, n0, "Impactor destroyed"), "announced")
	check(float(g.world_pop["earth"]) == pop0, "with nobody lost")

	# ── The same rock meets the same misses ──
	g._raise_asteroid_threat(y_miss3)
	g._on_threat_fire()
	var again: String = str(g._pending_threat.get("news", ""))
	check(again.begins_with("Laser shot 1"), "reloaded, the first shot at the same rock misses again: '%s'" % again)
	g._on_threat_accept()
	g.world_pop["earth"] = pop0

	# ── No charge, no reserve, no grid: no shot ──
	_set_lasers(g, 1)
	rt.resources["energy"] = cost * 0.5
	g._laser_charge = 0.0
	g._raise_asteroid_threat(y_miss3)
	g._pending_threat["grid_rate"] = 0.0
	g._show_asteroid_dialog(str(g._pending_threat["target"]), float(g._pending_threat["kill_frac"]))
	check(_btn(g, "fire") == null and g._threat_body.text.contains("cannot charge another shot"),
		"nothing to pay for a shot with offers none")
	g._on_threat_fire()
	check(float(rt.resources["energy"]) == cost * 0.5 and int(g._pending_threat.get("shots", 0)) == 0,
		"and a click charges nothing")
	g._on_threat_accept()
	g.world_pop["earth"] = pop0
	_set_lasers(g, 1)

	# ── Before rocketry, nothing to divert with ──
	rt.resources["energy"] = cost * 100.0
	var rocketry = rt.nodes["early_rocketry"]
	var was_level: int = int(rocketry.level)
	rocketry.level = 0                              # not yet researched
	check(not rt.is_unlocked("early_rocketry"), "rocketry can be taken back for the check")
	g._raise_asteroid_threat(y_miss3)
	check(g._threat_body.text.contains("rocketry is not yet researched") and _btn(g, "divert") == null,
		"before rocketry it says so")
	g._on_threat_accept()
	rocketry.level = was_level
	g.world_pop["earth"] = pop0

	# ── The densest propellant there is enough of ──
	rt.force_unlock("fusion_engineering")
	var he3_g: float = push_j / MD.fuel_energy_density("He3")
	inv["He3"] = he3_g * 2.0
	var plan: Dictionary = g._divert_plan()
	check(str(plan["fuel"]) == "He3" and is_equal_approx(float(plan["fuel_g"]), he3_g),
		"helium-3 pushes it for %s g where chemical takes %s g: %s" % [str(he3_g), str(chem_g), str(plan)])
	inv["He3"] = 0.0
	plan = g._divert_plan()
	check(str(plan["fuel"]) == "Propellant", "without enough of it, the chemical stock: %s" % str(plan["fuel"]))

	# ── Standing orders ──
	g._automation_rules = [{"id": 1, "type": "defend", "planet": "earth",
		"asteroids": true, "weapons": false, "enabled": true}]
	_set_lasers(g, 2)
	n0 = g._pending_event_notifications.size()
	g._raise_asteroid_threat(_occasion(g, [null, false, false, true]))
	check(g._pending_threat.is_empty() and not ss.ui_paused, "a standing order fights it without asking")
	check(_announced(g, n0, "Impactor destroyed"), "and breaks it up on the third shot")
	check(float(g.world_pop["earth"]) == pop0, "nobody lost")
	_set_lasers(g, 1)
	g._raise_asteroid_threat(y_miss3)
	check(not g._pending_threat.is_empty(), "when every shot misses, the warning goes up")
	check(int(g._pending_threat.get("shots", 0)) == 3 and g._threat_body.text.begins_with("Standing orders held the array on it for 3 shots"),
		"saying what was tried: %s" % g._threat_body.text.get_slice("\n", 0))
	check(_btn(g, "fire") == null and _btn(g, "divert") == null, "with nothing left but to brace")
	g._on_threat_accept()

	print("FAILS: %d" % fails)
	quit()
