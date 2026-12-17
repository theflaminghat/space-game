extends SceneTree
## The Orbital Lasers keep their own charge, recharge from the grid between shots, and are not
## lost to what does not reach orbit.
##
## ── What was asked ──
##
## At 1B× the lasers did not seem to stop anything; perhaps they were destroyed before they could
## defend.  They were, and they could not fire either:
##   - A shot was paid from the energy reserve as it stood.  At the deep-time speeds one frame
##     spans millions of years in which the star lifters, the mixing array and the rest spend
##     whatever the grid made, so the check that found a rock found the reserve empty.
##   - A fast-mode frame resolved a salvo of relativistic projectiles, arriving years apart, as
##     one moment: the array took the first and the rest landed, wiping a third of Earth's
##     buildings each, lasers among them.
##   - A rock that got through, or a nuclear war, razed what was in orbit with the surface.
##
## ── What is checked ──
##
## THE CHARGE. Each frame, after the grid's output is in, the array takes a shot per laser from the
## reserve, before anything after it can spend it; a laser lost takes its charge with it.
## A shot is paid from the charge first, then the reserve.  A standing order with the reserve
## empty and the array charged destroys the rock.
## OVER AN APPROACH the grid recharges the array: with nothing charged and nothing in reserve the
## shot waits for the grid, the button saying how long; with no grid either, there is no shot and
## the warning says the grid cannot charge one.  OVER YEARS (_charge_to_year) the grid's output
## since the charge last stood fills it.
## A SALVO arriving over years in one pass is taken in arrival order, the array recharged between,
## and every one is shot down; two in the same year are one decision, and the other lands.  With
## no standing order the first raises the warning and the later ones wait for the answer.
## ORBIT. A rock that lands leaves what is in orbit, lasers included, and says so; a nuclear war
## leaves it too.
## SAVES fold the charge into the reserve; a load starts the array empty with the reserve whole.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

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

func _btn(g: Node) -> Button:
	var b: Button = g._threat_fire_btn
	return b if b != null and is_instance_valid(b) and not b.is_queued_for_deletion() else null

## A year whose laser shots come out as `want` (true a hit), in order.
func _occasion(g: Node, want: Array) -> int:
	for y in range(g.year + 1, g.year + 20000):
		var ok: bool = true
		for i in range(want.size()):
			if (g._roll("impact_laser", y, i) < g.LASER_HIT_CHANCE) != bool(want[i]):
				ok = false
				break
		if ok:
			return y
	return -1

func _titles(g: Node, from: int, title: String) -> int:
	var n: int = 0
	var notes: Array = g._pending_event_notifications
	for i in range(from, notes.size()):
		if str(notes[i].get("title", "")) == title:
			n += 1
	return n

## The text of the last card titled `title` since index `from`, or "".
func _desc(g: Node, from: int, title: String) -> String:
	var out: String = ""
	var notes: Array = g._pending_event_notifications
	for i in range(from, notes.size()):
		if str(notes[i].get("title", "")) == title:
			out = str(notes[i].get("desc", ""))
	return out

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	g.colonized_planets = []
	g._automation_rules = []
	var cost: float = g.sidebar.star_map.laser_energy(0.0)
	var pop0: float = 1.0e9
	g.world_pop["earth"] = pop0

	# ── The charge ──
	_set_lasers(g, 2)
	g._laser_charge = 0.0
	rt.resources["energy"] = cost * 10.0
	g._charge_lasers()
	check(is_equal_approx(g._laser_charge, cost * 2.0) and is_equal_approx(float(rt.resources["energy"]), cost * 8.0),
		"a shot per laser is taken from the reserve: %s charged, %s left" % [g._laser_charge, rt.resources["energy"]])
	g._charge_lasers()
	check(is_equal_approx(g._laser_charge, cost * 2.0) and is_equal_approx(float(rt.resources["energy"]), cost * 8.0),
		"and no more once it is full")
	_set_lasers(g, 1)
	g._charge_lasers()
	check(is_equal_approx(g._laser_charge, cost), "a laser lost takes its charge with it: %s" % g._laser_charge)
	ss.paused = false
	for _i in range(5): await process_frame
	check(is_equal_approx(g._laser_charge, cost), "frames keep it full: %s" % g._laser_charge)
	ss.paused = true
	var code: String = (load("res://Game.gd") as GDScript).source_code
	# After the frame's generation is credited and the habitats have drawn their power, and before
	# the production lines and the star work can spend it.
	var credited: int = code.find("production[resource] * delta_days")
	var charged: int = code.find("\t\t_charge_lasers()")
	var lines: int = code.find("\t\t_process_production(delta_days)")
	check(credited > 0 and credited < charged and charged < lines,
		"charged once the grid's output goes in, before anything else can spend it")

	# A standing order with the reserve empty and the array charged: the 1B× case.
	g._automation_rules = [{"id": 1, "type": "defend", "planet": "earth",
		"asteroids": true, "weapons": true, "enabled": true}]
	rt.resources["energy"] = 0.0
	g._laser_charge = cost
	g._laser_charged_year = INF
	g.world_pop["earth"] = pop0
	var n0: int = g._pending_event_notifications.size()
	g._raise_asteroid_threat(_occasion(g, [true]))
	check(g._pending_threat.is_empty() and _titles(g, n0, "Impactor destroyed") == 1,
		"with the reserve empty, the charged array still destroys the rock")
	check(is_zero_approx(g._laser_charge) and is_zero_approx(float(rt.resources["energy"])), "paid from the charge")
	check(float(g.world_pop["earth"]) == pop0, "nobody lost")
	g._automation_rules = []

	# ── Over an approach the grid recharges the array ──
	# Found after years the grid ran with the array drained: charged from them as it is found.
	rt.resources["energy"] = 0.0
	g._laser_charge = 0.0
	g._laser_charged_year = float(g.year) - 1000.0
	g._raise_asteroid_threat(_occasion(g, [false, false, false]))
	var t: Dictionary = g._pending_threat
	check(not t.is_empty() and t.has("grid_rate"), "the warning is up, the grid's rate with it")
	check(is_equal_approx(g._laser_charge, cost) and _btn(g) != null and _btn(g).text.begins_with("Fire"),
		"a rock found after years of grid output finds the array charged from them: %s" % g._laser_charge)
	g._laser_charge = 0.0
	t["grid_rate"] = cost / 40.0
	g._show_asteroid_dialog(str(t["target"]), float(t["kill_frac"]))
	check(_btn(g) != null and _btn(g).text.begins_with("Wait 40 days"),
		"nothing charged and nothing in reserve: the shot waits for the grid: '%s'" % (_btn(g).text if _btn(g) else "-"))
	g._on_threat_fire()
	t = g._pending_threat
	check(is_equal_approx(float(t.get("day", 0.0)), 40.0) and int(t.get("shots", 0)) == 1,
		"and is taken on day 40: day %s, %s shots" % [t.get("day"), t.get("shots")])
	check(is_zero_approx(float(rt.resources["energy"])) and is_zero_approx(g._laser_charge)
		and is_equal_approx(float(t.get("charged_day", 0.0)), 40.0),
		"out of the grid's output over the 40 days, not a reserve it does not have: charge %s to day %s" % [g._laser_charge, t.get("charged_day")])
	check(_btn(g) != null and _btn(g).text.begins_with("Wait 60 days"),
		"the next when the laser is cool, the grid having charged it by then: '%s'" % (_btn(g).text if _btn(g) else "-"))
	t["grid_rate"] = 0.0
	g._laser_charge = 0.0
	g._show_asteroid_dialog(str(t["target"]), float(t["kill_frac"]))
	check(_btn(g) == null and g._threat_body.text.contains("The grid cannot charge another shot before it arrives"),
		"with no grid either, no shot, and the warning says why")
	g._on_threat_fire()
	check(int(g._pending_threat.get("shots", 0)) == 1, "and a click takes none")

	# ── A rock that lands leaves what is in orbit ──
	var earth_before: Array = (g.planet_buildings["earth"] as Array).duplicate()
	(g.planet_buildings["earth"] as Array).append_array(["Orbital Battery", "Mine", "Mine"])
	g._mark_prod_dirty("earth")
	n0 = g._pending_event_notifications.size()
	g._on_threat_accept()
	var after: Array = g.planet_buildings["earth"]
	check(g._count_building("earth", "Orbital Laser") == 1 and g._count_building("earth", "Orbital Battery") == 1,
		"the laser and the battery in orbit are untouched: %s" % str(after))
	check(g._count_building("earth", "Mine") == 0 and after.has("Biomass Burner"), "the surface is razed")
	var note: String = ""
	for i in range(n0, g._pending_event_notifications.size()):
		if str(g._pending_event_notifications[i].get("title", "")) == "Asteroid Impact":
			note = str(g._pending_event_notifications[i].get("desc", ""))
	check(note.contains("Orbital structures: 2, untouched."), "and the record says so: %s" % note)
	g.world_pop["earth"] = pop0
	g.planet_buildings["earth"] = earth_before          # the grid back for what follows
	g._mark_prod_dirty("earth")

	# ── Over years the grid's output fills it ──
	var rate: float = float(g._get_total_production().get("energy", 0.0))
	check(rate > 0.0, "the grid makes something: %s" % rate)
	g._laser_charge = 0.0
	g._laser_charged_year = float(g.year) - 0.001
	g._charge_to_year(float(g.year))
	check(is_equal_approx(g._laser_charge, minf(cost, rate * 0.001 * 365.25)),
		"a thousandth of a year charges what the grid made in it: %s" % g._laser_charge)
	g._charge_to_year(float(g.year) - 5.0)
	check(is_equal_approx(g._laser_charge, minf(cost, rate * 0.001 * 365.25)), "and the past charges nothing")

	# ── A salvo arriving over years, in one pass ──
	g._automation_rules = [{"id": 1, "type": "defend", "planet": "earth",
		"asteroids": false, "weapons": true, "enabled": true}]
	rt.resources["energy"] = 0.0
	g._laser_charge = cost
	g._laser_charged_year = float(g.year) - 1000.0
	g.incoming_attacks = []
	for back: int in [300, 900, 600]:
		g.incoming_attacks.append({"source": "Test Source", "target": "earth", "kind": "missile",
			"start_year": g.year - 2000, "end_year": g.year - back})
	n0 = g._pending_event_notifications.size()
	g._check_incoming_attacks()
	check(_titles(g, n0, "Projectile destroyed") == 3 and g.incoming_attacks.is_empty(),
		"three arriving years apart are all shot down, the grid recharging the array between: %d" % _titles(g, n0, "Projectile destroyed"))
	check(float(g.world_pop["earth"]) == pop0 and g._count_building("earth", "Orbital Laser") == 1, "Earth untouched")

	g.colonized_planets = ["mars"]
	g.world_pop["mars"] = 1.0e6
	g._automation_rules = [{"id": 1, "type": "defend", "planet": g.sidebar.automation_panel.DEFEND_ANY,
		"asteroids": false, "weapons": true, "enabled": true}]
	g._laser_charge = cost
	g._laser_charged_year = float(g.year) - 1000.0
	for _i in range(2):
		g.incoming_attacks.append({"source": "Test Source", "target": "mars", "kind": "missile",
			"start_year": g.year - 2000, "end_year": g.year - 50})
	n0 = g._pending_event_notifications.size()
	g._check_incoming_attacks()
	check(_titles(g, n0, "Projectile destroyed") == 1 and not g.colonized_planets.has("mars"),
		"two in the same year are one decision, and the other lands: %d destroyed, colonies %s, pending %d, threat %s" % [
			_titles(g, n0, "Projectile destroyed"), str(g.colonized_planets), g.incoming_attacks.size(), str(g._pending_threat.get("kind", ""))])
	var lost_card: String = _desc(g, n0, "Relativistic impact — colony lost")
	check(lost_card.contains("relativistic impactor from Test Source")
		and lost_card.contains("The array had already fired at another arriving that year"),
		"and its card says what struck and why the array did not stop it: %s" % lost_card)

	# ── A shot per laser ──
	# Each laser holds a shot of its own, so a salvo arriving in one year meets as many shots as
	# there are lasers.  It was one a year whatever the array: three charged lasers let three of
	# a four-missile salvo land.
	_set_lasers(g, 3)
	g._strike_shots = {}
	g.colonized_planets = ["mars"]
	g.world_pop["mars"] = 1.0e6
	rt.resources["energy"] = cost * 10.0
	g.incoming_attacks = []
	for _i in range(4):
		g.incoming_attacks.append({"source": "Test Source", "target": "mars", "kind": "missile",
			"start_year": g.year - 2000, "end_year": g.year - 40})
	n0 = g._pending_event_notifications.size()
	g._check_incoming_attacks()
	check(_titles(g, n0, "Projectile destroyed") == 3 and not g.colonized_planets.has("mars")
		and g.incoming_attacks.is_empty(),
		"four in one year against three lasers: three shot down, one lands: %d destroyed, colonies %s" % [
			_titles(g, n0, "Projectile destroyed"), str(g.colonized_planets)])
	check(_desc(g, n0, "Relativistic impact — colony lost").contains("All 3 lasers had already fired"),
		"and says the lasers were all spent: %s" % _desc(g, n0, "Relativistic impact — colony lost"))

	# Asked rather than ordered: the second of the year waits for the answer to the first, and is
	# offered in turn while a laser is left.
	g._automation_rules = []
	_set_lasers(g, 2)
	g._strike_shots = {}
	g.colonized_planets = ["mars"]
	g.world_pop["mars"] = 1.0e6
	for _i in range(2):
		g.incoming_attacks.append({"source": "Test Source", "target": "mars", "kind": "missile",
			"start_year": g.year - 2000, "end_year": g.year - 30})
	g._check_incoming_attacks()
	check(str(g._pending_threat.get("kind", "")) == "strike" and g.incoming_attacks.size() == 2
		and g.colonized_planets.has("mars"),
		"two in one year, two lasers, no order: the first is offered and the second waits: %d pending" % g.incoming_attacks.size())
	g._on_threat_fire()
	g._check_incoming_attacks()
	check(str(g._pending_threat.get("kind", "")) == "strike" and g.incoming_attacks.size() == 1,
		"and the second is offered once the first is answered: %d pending" % g.incoming_attacks.size())
	g._on_threat_fire()
	check(g.incoming_attacks.is_empty() and g.colonized_planets.has("mars"),
		"both shot down, Mars stands: %s" % str(g.colonized_planets))
	# With one laser, the shot the answer spent is the year's: the second lands.
	_set_lasers(g, 1)
	g._strike_shots = {}
	for _i in range(2):
		g.incoming_attacks.append({"source": "Test Source", "target": "mars", "kind": "missile",
			"start_year": g.year - 2000, "end_year": g.year - 25})
	g._check_incoming_attacks()
	g._on_threat_fire()
	n0 = g._pending_event_notifications.size()
	g._check_incoming_attacks()
	check(g._pending_threat.is_empty() and g.incoming_attacks.is_empty() and not g.colonized_planets.has("mars"),
		"one laser: once it has fired at the first, the second of the year lands: threat %s, colonies %s" % [
			str(g._pending_threat.get("kind", "")), str(g.colonized_planets)])
	g.colonized_planets = ["mars"]
	g.world_pop["mars"] = 1.0e6

	# ── A laser strike says it is one ──
	# Nothing can intercept it, and its card used to call it a relativistic impact, which read as
	# a missile the array had let through.
	g._automation_rules = [{"id": 1, "type": "defend", "planet": g.sidebar.automation_panel.DEFEND_ANY,
		"asteroids": false, "weapons": true, "enabled": true}]
	g.incoming_attacks = [{"source": "Test Source", "target": "mars", "kind": "laser",
		"start_year": g.year - 2000, "end_year": g.year - 20}]
	n0 = g._pending_event_notifications.size()
	g._check_incoming_attacks()
	var laser_card: String = _desc(g, n0, "Laser strike — colony lost")
	check(not g.colonized_planets.has("mars") and laser_card.contains("a laser strike from Test Source")
		and laser_card.contains("nothing can intercept one") and _titles(g, n0, "Projectile destroyed") == 0,
		"a laser strike lands under a standing order and its card says why: %s" % laser_card)
	_set_lasers(g, 1)
	g._automation_rules = [{"id": 1, "type": "defend", "planet": "earth",
		"asteroids": false, "weapons": true, "enabled": true}]
	g.colonized_planets = []

	g._automation_rules = []
	g._laser_charge = cost
	g.incoming_attacks = []
	for back: int in [300, 900, 600]:
		g.incoming_attacks.append({"source": "Test Source", "target": "earth", "kind": "missile",
			"start_year": g.year - 2000, "end_year": g.year - back})
	g._check_incoming_attacks()
	check(str(g._pending_threat.get("kind", "")) == "strike"
		and int((g._pending_threat["attack"] as Dictionary).get("end_year", 0)) == g.year - 900,
		"with no standing order the first to arrive raises the warning: threat %s, pending %d, charge %s, earth %s" % [
			str(g._pending_threat), g.incoming_attacks.size(), g._laser_charge, g.world_pop["earth"]])
	check(g.incoming_attacks.size() == 3 and float(g.world_pop["earth"]) == pop0,
		"and the later ones wait for the answer rather than land: %d pending" % g.incoming_attacks.size())
	g._on_threat_fire()
	check(g.incoming_attacks.size() == 2, "shot down, it goes; the others are still to come")
	g.incoming_attacks = []
	# Behind the one the warning is up for, a laser pulse that cannot be shot down: it arrives
	# later, so it waits for the answer rather than land first.  A fresh year's shots: the one
	# just fired was at a projectile arriving the year this one is set to.
	g._strike_shots = {}
	g._laser_charge = cost
	g.incoming_attacks = [
		{"source": "Test Source", "target": "earth", "kind": "missile", "start_year": g.year - 2000, "end_year": g.year - 900},
		{"source": "Test Source", "target": "earth", "kind": "laser", "start_year": g.year - 2000, "end_year": g.year - 600}]
	g._check_incoming_attacks()
	check(str(g._pending_threat.get("kind", "")) == "strike" and g.incoming_attacks.size() == 2
		and float(g.world_pop["earth"]) == pop0,
		"a later laser pulse waits for the answer to an earlier warning: %d pending, earth %s" % [g.incoming_attacks.size(), g.world_pop["earth"]])
	g._on_threat_fire()
	g.incoming_attacks = []
	ss.paused = true

	# ── A nuclear war leaves what is in orbit ──
	_set_lasers(g, 3)
	var mines0: int = g._count_building("earth", "Mine")
	g._trigger_nuclear_war()
	check(g._count_building("earth", "Orbital Laser") == 3, "a nuclear war leaves the lasers: %d" % g._count_building("earth", "Orbital Laser"))
	check(g._count_building("earth", "Mine") < mines0 * 0.7, "and takes its half of the surface: %d of %d mines" % [g._count_building("earth", "Mine"), mines0])
	g.world_pop["earth"] = pop0

	# ── A relativistic strike on Earth leaves what is in orbit ──
	mines0 = g._count_building("earth", "Mine")
	g._devastate_home()
	check(g._count_building("earth", "Orbital Laser") == 3, "a relativistic strike on Earth leaves the lasers: %d" % g._count_building("earth", "Orbital Laser"))
	check(g._count_building("earth", "Mine") < mines0 * 0.8, "and takes its third of the surface: %d of %d mines" % [g._count_building("earth", "Mine"), mines0])

	# ── Saves ──
	g._laser_charge = cost
	rt.resources["energy"] = cost * 5.0
	var path: String = "user://saves/laser_charge.json"
	g.save_game(path)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(data is Dictionary and is_equal_approx(float(data["resources"]["energy"]), cost * 6.0),
		"a save folds the charge into the reserve: %s" % (str(data["resources"]["energy"]) if data is Dictionary else "-"))
	check(is_equal_approx(float(rt.resources["energy"]), cost * 5.0) and is_equal_approx(g._laser_charge, cost),
		"without touching the live ones")
	g.load_game(path)
	check(is_zero_approx(g._laser_charge) and is_equal_approx(float(rt.resources["energy"]), cost * 6.0),
		"a load starts the array empty and the reserve whole: %s, %s" % [g._laser_charge, rt.resources["energy"]])

	print("FAILS: %d" % fails)
	quit()
