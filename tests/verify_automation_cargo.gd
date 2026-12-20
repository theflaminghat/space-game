extends SceneTree

## Automated launches: what they carry, and when they fire.
##
## Two things were wrong and they looked like one. A standing Supply Run flew with an empty hold
## for ever — the same launch, the same cost, nothing delivered — because the rule had no
## manifest and the executor had nothing to pass. And _process_automation() was called only from
## the day-mode block, so every standing order stopped the moment the game went to fast mode,
## which is also the moment the planets stop being drawn as bodies and become blurs. Flights
## already out went on landing, so it read as the rules having run out of things to do rather
## than having stopped being asked.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _cargo_mission() -> String:
	for m in MissionData.MISSION_TYPES:
		if bool((m as Dictionary).get("cargo", false)):
			return str((m as Dictionary)["name"])
	return ""

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")

	# ── Automation runs on BOTH clocks ──
	# The whole point of a standing order is unattended operation, which is exactly what fast
	# mode is for; a rule that stops when the clock speeds up is a rule that never runs when it
	# is wanted.  It is driven from _process's per-frame game-day block, which runs on the fast
	# clock too, so a real fast frame is what is driven here.  (The year hook used to call it as
	# well, which ran every rule twice on a frame that crossed a year.)
	g._automation_rules = [{
		"id": 1, "type": "launch", "mission": "Research Probe", "origin": "earth",
		"target": "mars", "fuel": str((MissionData.FUELS[0] as Dictionary)["id"]),
		"arrival": "orbit", "keep": 2, "enabled": true,
	}]
	g._add_stockpile("Rocket", 1.0e14, "earth")
	for f in MissionData.FUELS:
		g._add_stockpile(str((f as Dictionary)["id"]), 1.0e14, "earth")
	# Blurred-planet territory, which is the state this was reported in.  Set through the
	# player's multiplier as well: _update_timescale re-derives seconds_per_day from it every
	# year, so a rate poked in by hand alone does not survive the frame.
	ss.paused = false
	ss.ui_paused = false
	g._user_speed_mult = 1000.0
	ss.seconds_per_day = ss.TIMESCALE_BASE / 1000.0
	check(ss.seconds_per_day < g.FAST_THRESHOLD, "this is the fast clock")
	check(not ss.orbits_resolvable(),
		"at this rate the planets are drawn as blurs (x%.0f)" % ss.speed_multiplier())
	var before: int = g.active_launches.size()
	g.time_accum = 0.0
	g._process(ss.seconds_per_day * 365.25 * 1.5)
	check(g.active_launches.size() > before,
		"a fast frame starts what the fleet is short of: %d -> %d" % [
			before, g.active_launches.size()])
	# Counted by id: the next frame crosses another year, and the first probe's flight to Mars
	# is shorter than that, so it lands in the same frame the next one leaves.
	var seen: Dictionary = {}
	for l: Dictionary in g.active_launches:
		seen[int(l.get("id", -1))] = true
	g._automation_rules[0]["keep"] = 6
	# The year just crossed may have raised an event card, which pauses the game.
	ss.paused = false
	ss.ui_paused = false
	paused = false
	g.time_accum = 0.0
	g._process(ss.seconds_per_day * 365.25 * 1.5)
	var started: int = 0
	for l: Dictionary in g.active_launches:
		if not seen.has(int(l.get("id", -1))):
			started += 1
	check(started > 0, "and automation still fires there: %d started" % started)
	g._user_speed_mult = 1.0
	ss.seconds_per_day = ss.TIMESCALE_BASE

	# ── A rule carries what it was told to carry ──
	var cm: String = _cargo_mission()
	check(cm != "", "there is a mission with a hold: %s" % cm)
	g._add_stockpile("Steel", 5.0e12, "earth")
	var held_before: float = float(g._planet_inv("earth").get("Steel", 0.0))
	g._automation_rules = [{
		"id": 2, "type": "launch", "mission": cm, "origin": "earth", "target": "mars",
		"fuel": str((MissionData.FUELS[0] as Dictionary)["id"]), "arrival": "orbit",
		"keep": 1, "cargo": {"Steel": 1.0e9}, "enabled": true,
	}]
	# A standing Supply Run is a route (verify_supply_routes): a thousand days of it moves the
	# hold the rule names, out of the origin's stores, with no flight spawned.
	var n0: int = g.active_launches.size()
	var mars_before: float = float(g._planet_inv("mars").get("Steel", 0.0))
	g._process_automation(1000.0)
	check(g.active_launches.size() == n0, "the cargo rule is a route, not flights")
	check(float(g._planet_inv("mars").get("Steel", 0.0)) > mars_before,
		"and it delivers what the rule said: %s -> %s" % [mars_before, g._planet_inv("mars").get("Steel", 0.0)])
	check(float(g._planet_inv("earth").get("Steel", 0.0)) < held_before,
		"loaded out of the origin's own stores")

	# ── A manifest it cannot fill simply waits ──
	# The same thing a rule that cannot afford its rockets already does — not an error, not a
	# launch that flies empty.
	g._automation_rules = [{
		"id": 3, "type": "launch", "mission": cm, "origin": "earth", "target": "mars",
		"fuel": str((MissionData.FUELS[0] as Dictionary)["id"]), "arrival": "orbit",
		"keep": 9, "cargo": {"Steel": 1.0e30}, "enabled": true,
	}]
	# A route sends what there is: the part of a hold the store can fill, at the same rockets and
	# fuel per gram — which over time is what a flight rule waiting for a full hold sent too.
	var steel1: float = float(g._planet_inv("earth").get("Steel", 0.0))
	g._process_automation(1000.0)
	var steel2: float = float(g._planet_inv("earth").get("Steel", 0.0))
	check(steel2 >= 0.0 and steel2 < steel1,
		"a hold the world cannot fill takes what it holds and no more: %s -> %s" % [steel1, steel2])
	check(str(g.supply_route_status().get(3, {}).get("held", "")).contains("Steel"),
		"and the route says it is short: %s" % str(g.supply_route_status().get(3, {})))

	# ── The rule survives a save ──
	g._automation_rules = [{
		"id": 4, "type": "launch", "mission": cm, "origin": "earth", "target": "mars",
		"fuel": str((MissionData.FUELS[0] as Dictionary)["id"]), "arrival": "orbit",
		"keep": 1, "cargo": {"Steel": 2.5e8}, "enabled": true,
	}]
	g.save_game("user://saves/autocargo.json")
	g._automation_rules = []
	g.load_game("user://saves/autocargo.json")
	var kept: Dictionary = {}
	for r in g._automation_rules:
		if int((r as Dictionary).get("id", 0)) == 4:
			kept = (r as Dictionary).get("cargo", {})
	check(absf(float(kept.get("Steel", 0.0)) - 2.5e8) < 1.0,
		"the manifest comes back: %s" % str(kept))

	print("FAILS: %d" % fails)
	quit()
