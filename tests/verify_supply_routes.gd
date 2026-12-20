extends SceneTree

## A standing Supply Run is a route (Game._run_supply_route).
##
## As flights it launched at most one ship a frame.  At 1× that kept its fleet in the air; at 1B×
## a frame is 180 000 years and it sent one hold while the mines feeding it dug 180 000 years'
## worth, so shipping between worlds fell ten-million-fold per game-year.  A route moves
## keep ÷ flight-days holds a day, priced as flights, and lands each one a flight time after it
## left.  This holds it to the arithmetic: nothing before the first flight time, the fleet's rate
## after it, the same total in day-long frames as in one frame of a million years, every gram
## accounted for between the origin, the road and the target, and the road kept across a save.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol * maxf(absf(a), absf(b)) + 1.0e-6

const STEEL: String = "Steel"
const HOLD: float = 1.0e9
const KEEP: int = 5

func _rule(id: int, target: String = "mars", keep: int = KEEP) -> Dictionary:
	return {"id": id, "type": "launch", "mission": "Supply Run", "origin": "earth", "target": target,
		"fuel": "Propellant", "arrival": "orbit", "keep": keep, "cargo": {STEEL: HOLD}, "enabled": true}

## The route's flight time, as the executor prices it.
func _days(g: Node, target: String = "mars") -> float:
	var mods: Dictionary = g._planet_launch_mods("earth")
	return float(LaunchPlanner.duration_days("Earth", target.capitalize(), "orbit",
		g._fuel_accel("Propellant"), g._build_orbital_state(), 0.0, float(mods.get("duration", 1.0))))

func _held(g: Node, world: String) -> float:
	return float(g._planet_inv(world).get(STEEL, 0.0))

func _on_road(g: Node) -> float:
	var t: float = 0.0
	for key: String in g._supply_routes:
		for seg: Dictionary in g._supply_routes[key]["transit"]:
			t += float((seg["cargo"] as Dictionary).get(STEEL, 0.0))
	return t

## Run `days` of the route in frames of `step` days.
func _drive(g: Node, days: float, step: float) -> void:
	var left: float = days
	while left > 1.0e-9:
		var dd: float = minf(step, left)
		g._process_automation(dd)
		left -= dd

## Enough for a million years of the route, and small enough that a double still counts its grams:
## at 1e22 one step of the store is two million of them.
func _stock(g: Node) -> void:
	var inv: Dictionary = g._planet_inv("earth")
	inv[STEEL] = 1.0e17
	inv["Rocket"] = 1.0e18
	inv["Propellant"] = 1.0e18

func _run() -> void:
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = false
	gs.current_save_path = "user://saves/routes_scratch.json"
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	g.set_process(false)
	g.settings_menu._autosave_option.selected = 0
	_stock(g)
	var D: float = _days(g)
	check(D > 1.0, "Earth to Mars takes days: %s" % D)
	var rate: float = KEEP * HOLD / D           # g/day once the road is full

	# ── Nothing lands before the first flight time; then the fleet's rate ──
	g._automation_rules = [_rule(1)]
	var mars0: float = _held(g, "mars")
	var earth0: float = _held(g, "earth")
	_drive(g, D * 0.9, 1.0)
	check(_held(g, "mars") == mars0, "nothing lands before a flight time: %s" % (_held(g, "mars") - mars0))
	check(g.active_launches.is_empty(), "and no flight is spawned for it: %d" % g.active_launches.size())
	_drive(g, D * 2.1, 1.0)                    # 3 D in all
	var got: float = _held(g, "mars") - mars0
	check(near(got, rate * 2.0 * D, 0.02), "two flight times of the fleet's rate land: %s of %s" % [got, rate * 2.0 * D])
	check(near(_on_road(g), rate * D, 0.02), "and a flight time's worth is on the road: %s of %s" % [_on_road(g), rate * D])
	check(near(earth0 - _held(g, "earth"), got + _on_road(g), 1.0e-6),
		"every gram that left Earth landed or is on the road: %s vs %s" % [earth0 - _held(g, "earth"), got + _on_road(g)])
	var st: Dictionary = g.supply_route_status().get(1, {})
	check(near(float(st.get("rate", 0.0)), rate, 0.02) and str(st.get("held", "?")) == "",
		"the panel is told the rate and that nothing holds it: %s" % str(st))
	check(g._supply_routes.values()[0]["transit"].size() <= 2 * int(g.ROUTE_SEGMENTS),
		"a flight time of road is kept in a bounded number of segments: %d" % g._supply_routes.values()[0]["transit"].size())

	# ── The same span gives the same in any frame ──
	var span: float = D * 7.3
	var totals: Array = []
	for step: float in [0.25, 3.0, D * 0.7, span]:
		g._supply_routes.clear()
		g._automation_rules = [_rule(2)]
		var m0: float = _held(g, "mars")
		_drive(g, span, step)
		totals.append(_held(g, "mars") - m0)
	var want: float = rate * (span - D)
	for i in range(totals.size()):
		check(near(float(totals[i]), want, 0.02), "%s-day frames over %s days land %s of %s" % [
			[0.25, 3.0, D * 0.7, span][i], span, totals[i], want])

	# ── At the top speed the road keeps pace ──
	g._supply_routes.clear()
	var m1: float = _held(g, "mars")
	var aeon: float = 1.0e6 * 365.25
	g._process_automation(aeon)
	var deep: float = _held(g, "mars") - m1
	check(near(deep, rate * (aeon - D), 0.001),
		"one frame of a million years lands a million years of it: %s of %s (a flight carried %s)" % [deep, rate * (aeon - D), HOLD])

	# ── Short of something, it runs as far as that goes and says so ──
	g._supply_routes.clear()
	var inv: Dictionary = g._planet_inv("earth")
	inv["Rocket"] = 0.0
	var m2: float = _held(g, "mars")
	_drive(g, D * 3.0, 1.0)
	check(_held(g, "mars") == m2 and _on_road(g) == 0.0, "with no rockets nothing leaves")
	check(str(g.supply_route_status().get(2, {}).get("held", "")).contains("Rocket"),
		"and the route says it is short of rockets: %s" % str(g.supply_route_status().get(2, {})))
	_stock(g)
	inv[STEEL] = HOLD * 3.0                     # three holds and no more
	var e3: float = _held(g, "earth")
	_drive(g, D * 3.0, 1.0)
	check(_held(g, "earth") >= 0.0 and near(e3 - _held(g, "earth"), HOLD * 3.0, 1.0e-6),
		"a route takes what is there and no more: %s of %s" % [e3 - _held(g, "earth"), HOLD * 3.0])
	check(str(g.supply_route_status().get(2, {}).get("held", "")).contains("Steel"),
		"and says what it is short of: %s" % str(g.supply_route_status().get(2, {})))
	_stock(g)

	# ── Switched off, or taken away, what is on the road still lands ──
	g._supply_routes.clear()
	g._automation_rules = [_rule(3)]
	_drive(g, D * 0.5, 1.0)
	var road: float = _on_road(g)
	check(road > 0.0, "half a flight time out, there is cargo on the road")
	g._automation_rules[0]["enabled"] = false
	var m3: float = _held(g, "mars")
	var e4: float = _held(g, "earth")
	_drive(g, D * 1.05, 1.0)                    # the last of it left half a flight in
	check(_held(g, "earth") == e4, "a rule switched off sends nothing")
	check(near(_held(g, "mars") - m3, road, 1.0e-6) and _on_road(g) == 0.0,
		"and what was on the road lands: %s of %s" % [_held(g, "mars") - m3, road])
	g._automation_rules[0]["enabled"] = true
	_drive(g, D * 0.5, 1.0)
	g._automation_rules = []
	var m4: float = _held(g, "mars")
	road = _on_road(g)
	_drive(g, D * 1.1, 1.0)
	check(near(_held(g, "mars") - m4, road, 1.0e-6), "a rule taken away still lands its road")
	check(g._supply_routes.is_empty(), "and the route is dropped once it is empty: %s" % str(g._supply_routes.keys()))

	# ── Flights from before a rule was a route hold their places ──
	g._automation_rules = [_rule(4, "mars", 1)]
	g.active_launches.append({"id": 99001, "status": "active", "mission": "Supply Run", "origin": "earth",
		"target": "mars", "end_year": g.year + 5, "end_month": 0, "end_day": 0, "cargo": {}})
	var e5: float = _held(g, "earth")
	_drive(g, 10.0, 1.0)
	check(_held(g, "earth") == e5, "a one-ship route with its ship still flying sends nothing")
	g.active_launches.pop_back()

	# ── A target that goes sends its road home ──
	g._supply_routes.clear()
	g._automation_rules = [_rule(5, "mercury")]
	var Dm: float = _days(g, "mercury")
	_drive(g, Dm * 0.5, 1.0)
	road = _on_road(g)
	var e6: float = _held(g, "earth")
	g._disassembled["mercury"] = true
	check(g._world_gone("mercury"), "Mercury is gone")
	_drive(g, Dm, 1.0)
	check(near(_held(g, "earth") - e6, road, 1.0e-6), "what was on its way comes home: %s of %s" % [
		_held(g, "earth") - e6, road])
	var ended: Array = g._pending_event_notifications.filter(func(n): return str(n.get("title", "")) == "Supply route ended")
	check(ended.size() == 1, "and that is said once: %d" % ended.size())
	check(str(g.supply_route_status().get(5, {}).get("held", "")).contains("no longer exists"),
		"the route says why it stopped: %s" % str(g.supply_route_status().get(5, {})))

	# ── The road is kept across a save ──
	g._supply_routes.clear()
	g._automation_rules = [_rule(6)]
	_drive(g, D * 0.5, 1.0)
	road = _on_road(g)
	var path: String = "user://saves/routes_test.json"
	check(g.save_game(path), "a run with cargo on the road saves")
	g._supply_routes.clear()
	check(g.load_game(path), "and loads")
	check(near(_on_road(g), road, 1.0e-9), "with the road as it was: %s of %s" % [_on_road(g), road])
	g._automation_rules[0]["enabled"] = false
	var m6: float = _held(g, "mars")
	_drive(g, D, 1.0)
	check(near(_held(g, "mars") - m6, road, 1.0e-6), "and it lands after the load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# ── The panel says what a route is doing ──
	var ap = g.sidebar.automation_panel
	g._automation_rules = [_rule(7)]
	ap.load_rules(g._automation_rules)
	_drive(g, D * 2.0, 1.0)
	ap.set_route_status(g.supply_route_status())
	var text: String = ap._describe(g._automation_rules[0])
	check(text.begins_with("Route") and text.contains("/day delivered") and text.contains("on the way"),
		"the rule reads as a route with its rate: %s" % text)

	# ── A standing Solar Deployment is a route of whole panels ──
	_check_deployment(g, ap)

	print("FAILS: %d" % fails)
	quit()

func _deploy_rule(id: int, keep: int) -> Dictionary:
	return {"id": id, "type": "launch", "mission": "Solar Deployment", "origin": "earth", "target": "sun",
		"fuel": "Propellant", "arrival": "orbit", "keep": keep, "enabled": true}

## Panels the swarm has had from launches, and the slots reserved for those on their way.
func _swarm(g: Node) -> Array:
	return [int(g.solar_satellites_deployed), int(g._pending_swarm)]

func _check_deployment(g: Node, ap: Node) -> void:
	var U: float = MissionData.PAYLOAD_MASS_PER_UNIT
	var inv: Dictionary = g._planet_inv("earth")
	_stock(g)
	inv["SolarSatellite"] = 10.0 * U
	g._supply_routes.clear()
	g._automation_rules = [_deploy_rule(20, 3)]
	var Ds: float = _days(g, "sun")
	var s0: Array = _swarm(g)
	var room0: int = g.swarm_room()
	check(room0 >= 20, "the swarm has room to fill: %d" % room0)

	# Day-long frames: a load leaves every third of a flight, and lands a flight later.
	_drive(g, Ds * 0.3, 1.0)
	check(_swarm(g) == s0, "nothing leaves before the fleet's first whole load: %s" % str(_swarm(g)))
	_drive(g, Ds * 2.75, 1.0)                    # 3.05 flights in all
	var sw: Array = _swarm(g)
	var sent: float = 10.0 - float(inv["SolarSatellite"]) / U
	check(sent == 9.0, "nine whole arrays have left in three flights' time: %s" % sent)
	check(sw[0] - s0[0] == 6, "the six that left a flight ago are in the swarm: %d" % (sw[0] - s0[0]))
	check(sw[1] - s0[1] == 3, "and the three on the road hold their slots: %d" % (sw[1] - s0[1]))
	check(g.swarm_room() == room0 - 9, "the room is down by every array sent: %d of %d" % [g.swarm_room(), room0])
	check(g.active_launches.is_empty(), "and no flight is spawned for any of them")
	var st: Dictionary = g.supply_route_status().get(20, {})
	check(str(st.get("unit", "")) == "panels" and int(round(float(st.get("transit", 0.0)))) == 3,
		"the panel is told it in panels: %s" % str(st))
	ap.load_rules(g._automation_rules)
	ap.set_route_status(g.supply_route_status())
	var text: String = ap._describe(g._automation_rules[0])
	check(text.begins_with("Route") and text.contains("panels/day"), "and reads it as a route of panels: %s" % text)

	# The road is kept across a save, with the slots it holds.
	var path: String = "user://saves/routes_deploy_test.json"
	check(g.save_game(path), "a run with arrays on the road saves")
	var before: Array = _swarm(g)
	g._supply_routes.clear()
	g._pending_swarm = 0
	check(g.load_game(path), "and loads")
	check(_swarm(g) == before, "with the swarm and its reserved slots as they were: %s of %s" % [
		str(_swarm(g)), str(before)])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	inv = g._planet_inv("earth")                 # the load put new stores in place

	# Out of arrays, it says so and the last of the road still lands.  The tenth left a third of
	# a flight after the ninth.
	_drive(g, Ds * 1.5, 1.0)
	check(int(g._pending_swarm) == 0 and g.solar_satellites_deployed - s0[0] == 10,
		"all ten arrays are in the swarm and no slot is left held: %s" % str(_swarm(g)))
	check(str(g.supply_route_status().get(20, {}).get("held", "")).contains("Solar Satellite"),
		"and the route is short of satellites: %s" % str(g.supply_route_status().get(20, {})))

	# The same span sends the same whole arrays in any frame.
	var span: float = Ds * 7.3
	var got: Array = []
	for step: float in [1.0, Ds * 0.7, span]:
		g._supply_routes.clear()
		g._pending_swarm = 0
		g.solar_satellites_deployed = s0[0]
		inv["SolarSatellite"] = 100.0 * U
		g._automation_rules = [_deploy_rule(21, 3)]
		_drive(g, span, step)
		got.append(_swarm(g))
	check(int(got[0][0]) - int(s0[0]) >= 15, "the span sends a good many: %s" % str(got[0]))
	for i in range(got.size()):
		check(absi(int(got[i][0]) - int(got[0][0])) <= 1 and absi(int(got[i][1]) - int(got[0][1])) <= 1,
			"frames of %s days give the swarm the same, to an array: %s vs %s" % [
				[1.0, Ds * 0.7, span][i], str(got[i]), str(got[0])])

	# At the top speed it fills the swarm in a frame, and never past it.
	g._supply_routes.clear()
	g._pending_swarm = 0
	g.solar_satellites_deployed = 0
	inv["SolarSatellite"] = float(g._swarm_max() + 50) * U
	g._automation_rules = [_deploy_rule(22, 5)]
	g._process_automation(1.0e6 * 365.25)
	g._process_automation(1.0e6 * 365.25)
	check(g.swarm_panels() == g._swarm_max() and g.swarm_room() == 0 and g._pending_swarm == 0,
		"a million years of it fills the swarm exactly: %d of %d, %d held" % [
			g.swarm_panels(), g._swarm_max(), g._pending_swarm])
	check(str(g.supply_route_status().get(22, {}).get("held", "")).contains("no room"),
		"and then says there is no room: %s" % str(g.supply_route_status().get(22, {})))
