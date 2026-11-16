extends SceneTree

## The launch board offers what Game will fly, and a flight does what was paid for when it left.
##
## ── What was wrong ──
##
## FOUNDERS. A Colony Ship's founder group was read from the standing order when it LANDED, not
## when it left: a ship paid for as a Minimal group landed ten million people, with rations for
## them, if the order was switched to Broad while it was in the air.
##
## SETTLED WORLDS. A Colony Ship to a world already settled, or to one another ship was already on
## its way to, was charged, flew and landed with no effect and no word.  A standing rule doing it
## repeated for ever after the first landing.  The panel offered Colony Ship to Earth, the default
## target, and Game refused the press without saying so.
##
## CARRIERS. The panel offered a structure carrier (Vault Delivery, Construction Station) before
## its structure was researched, showed the bill covered, and Game refused the press silently.  A
## researched carrier could fly a vault to the Sun before solar orbit opened as a build site.
##
## PAUSED. A launch made while paused left the panel's stock and swarm room as they were before
## it, since the UI pass that refreshes them does not run while paused.
##
## BOOKED DATE. The panel sent an offset counted from the date it was last pushed, and Game added
## it to its own date, so at fast day-mode rungs a flight departed up to a UI pass of game-days
## after the date picked.
##
## NAMES. A flight to a moon that has since gone was listed as "Mars Moon 0".
##
## ── What is asserted ──
##
## FOUNDERS. A Colony Ship launched under a Minimal order and landed under a Broad one founds a
## Minimal colony of a hundred thousand.  A flight saved without the order founds under the order
## standing at arrival.
##
## SETTLED WORLDS. A second Colony Ship to a world one is already flying to is refused, from
## another origin too; after the landing one more is refused and spends nothing, and a standing
## rule for it spends nothing.  The automation panel says why the rule is not firing, and does not
## say so of a rule whose own ship is in the air.  The launch panel greys Colony Ship for Earth,
## for a settled world and for one being settled, says why, sends nothing, and greys those targets
## in the picker while others stay open.
##
## CARRIERS. With the structure unresearched, the carrier is greyed and its Cost names the research,
## and the panel sends nothing.  Researched but with solar orbit closed, Game refuses it and spends
## nothing, and the panel names the research that opens solar orbit; with that, it flies.
##
## PAUSED. After a paused Supply Run the panel holds the stock less the hold, and after a paused
## Solar Deployment its swarm room is Game's.
##
## BOOKED DATE. With Game a hundred days ahead of the panel's last push, a date picked in the future
## departs on that date, and one already past departs today.
##
## NAMES. The flight to Phobos is listed as Phobos after Phobos is taken apart.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _mission_idx(name: String) -> int:
	for i in range(MissionData.MISSION_TYPES.size()):
		if str(MissionData.MISSION_TYPES[i]["name"]) == name:
			return i
	return -1

## Request a launch straight from Game; the new launch's id, or -1 when refused.
func _launch(g: Node, mission: String, origin: String, target: String, cargo: Dictionary = {}) -> int:
	var n0: int = g.active_launches.size()
	g._on_launch_requested({
		"mission": mission, "origin": origin, "target": target, "cargo": cargo,
		"start_offset": 0, "duration": 300, "rockets": 4,
		"fuel_id": str(MissionData.FUELS[0]["id"]), "fuel_amount": 50.0, "arrival": "orbit",
	})
	if g.active_launches.size() == n0:
		return -1
	return int((g.active_launches[g.active_launches.size() - 1] as Dictionary)["id"])

func _record(g: Node, id: int) -> Dictionary:
	for l: Dictionary in g.active_launches:
		if int(l["id"]) == id:
			return l
	return {}

## Make a flight due today.
func _due(g: Node, l: Dictionary) -> void:
	l["end_year"] = g.year
	l["end_month"] = g.month
	l["end_day"] = g.day

## Point the launch panel at a mission between two bodies, as the player would.
func _aim(lp: Node, mission: String, origin: String, target: String) -> void:
	lp.origin_option.selected = lp._origin_ids.find(origin)
	lp.planet_option.selected = lp._target_ids.find(target)
	lp.mission_option.selected = _mission_idx(mission)
	lp.arrival_option.selected = 0
	lp._refresh_validity()
	lp._refresh_cargo()
	lp._update_duration()
	lp._update_cost()

func _run() -> void:
	seed(20261116)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	ss.paused = true
	rt.force_unlock("early_rocketry")
	rt.resources["energy"] = 1.0e30
	var inv: Dictionary = g._planet_inv("earth")
	for res in ["Steel", "Al", "Microchip", "Superconductor", "Rocket", "Propellant"]:
		inv[res] = 1.0e20
	var lp: Node = g.launch_panel
	var ap: Node = g.sidebar.automation_panel
	lp.show()
	g.current_planet = "earth"
	g.refresh_launch_panel()
	var sent: Array = []
	lp.launch_requested.connect(func(p: Dictionary) -> void: sent.append(p))


	# ── CARRIERS: not yet researched ──
	var vi: int = _mission_idx("Vault Delivery")
	check(not rt.is_unlocked("automated_logistics"), "the vault starts unresearched")
	_aim(lp, "Vault Delivery", "earth", "sun")
	check(lp.mission_option.is_item_disabled(vi), "the carrier is greyed for the Sun")
	check(lp.mission_option.get_item_tooltip(vi).contains("Automated Logistics"),
		"and its tooltip names the research: '%s'" % lp.mission_option.get_item_tooltip(vi))
	check(lp.cost_value.text.contains("needs Automated Logistics"),
		"the Cost block names it too: %s" % lp.cost_value.text)
	var n_sent: int = sent.size()
	lp._on_launch_pressed()
	check(sent.size() == n_sent, "and the panel asks for nothing")
	check(_launch(g, "Vault Delivery", "earth", "sun") < 0, "Game refuses it as before")

	# ── CARRIERS: researched, solar orbit not open ──
	rt.force_unlock("automated_logistics")
	check(not g._is_body_buildable("sun"), "solar orbit is not yet a build site")
	g.refresh_launch_panel()
	_aim(lp, "Vault Delivery", "earth", "sun")
	check(lp.mission_option.is_item_disabled(vi), "the researched carrier is still greyed")
	check(lp.cost_value.text.contains("Space Power Grid"),
		"with the research that opens solar orbit named: %s" % lp.cost_value.text)
	var steel0: float = float(inv["Steel"])
	check(_launch(g, "Vault Delivery", "earth", "sun") < 0, "Game refuses the vault for the Sun")
	check(float(inv["Steel"]) == steel0, "and spends nothing: %s" % str(inv["Steel"]))
	check(not (g.planet_buildings.get("sun", []) as Array).has("Orbital Vault"),
		"no vault stands at the Sun")
	rt.force_unlock("space_power_infrastructure")
	check(g._is_body_buildable("sun"), "solar orbit opens")
	check(_launch(g, "Vault Delivery", "earth", "sun") >= 0, "and the vault flies")
	g.refresh_launch_panel()
	_aim(lp, "Vault Delivery", "earth", "sun")
	check(not lp.mission_option.is_item_disabled(vi), "and the carrier is offered")


	# ── SETTLED WORLDS: home ──
	var ci: int = _mission_idx("Colony Ship")
	g.refresh_launch_panel()
	_aim(lp, "Colony Ship", "earth", "earth")
	check(lp.mission_option.is_item_disabled(ci), "Colony Ship is greyed for Earth")
	check(lp.cost_value.text.contains("home world"), "and says why: %s" % lp.cost_value.text)
	n_sent = sent.size()
	lp._on_launch_pressed()
	check(sent.size() == n_sent, "and the panel asks for nothing")


	# ── FOUNDERS, and one ship at a time ──
	check(g.set_colony_stock("minimal", []) == "", "a Minimal group can be ordered")
	var mars_id: int = _launch(g, "Colony Ship", "earth", "mars")
	check(mars_id >= 0, "a Colony Ship to Mars flies")
	var mars_rec: Dictionary = _record(g, mars_id)
	check(str((mars_rec.get("colony_stock", {}) as Dictionary).get("founders", "")) == "minimal",
		"carrying the order it left under: %s" % str(mars_rec.get("colony_stock")))
	check(_launch(g, "Colony Ship", "earth", "mars") < 0,
		"a second Colony Ship to Mars is refused while the first is in the air")
	check(_launch(g, "Colony Ship", "earth_moon_0", "mars") < 0, "from Luna as well")
	_aim(lp, "Colony Ship", "earth", "mars")
	check(lp.mission_option.is_item_disabled(ci), "the panel greys it for Mars")
	check(lp.cost_value.text.contains("already on its way to Mars"),
		"and says why: %s" % lp.cost_value.text)
	var rule: Dictionary = {"type": "launch", "mission": "Colony Ship", "origin": "earth",
		"target": "mars", "fuel": str(MissionData.FUELS[0]["id"]), "arrival": "orbit", "keep": 1,
		"cargo": {}, "enabled": true}
	g.refresh_automation_panel()
	check(not ap._describe(rule).contains("not firing"),
		"a rule whose own ship is in the air is not said to be held: %s" % ap._describe(rule))

	check(g.set_colony_stock("broad", []) == "", "the order changes to Broad while it flies")
	_due(g, mars_rec)
	g._process_launch_arrivals()
	check(g.colonized_planets.has("mars"), "Mars is founded")
	check(str(g.stock_of("mars")["founders"]) == "minimal",
		"by the Minimal group that left: %s" % str(g.stock_of("mars")["founders"]))
	check(absf(float(g.world_pop.get("mars", 0.0)) - 1.0e5) < 1.0,
		"a hundred thousand people: %s" % str(g.world_pop.get("mars")))

	# A flight saved before launches carried their order founds under the one standing now.
	g.active_launches.append({"id": 9101, "status": "active", "mission": "Colony Ship",
		"origin": "earth", "target": "mercury", "arrival": "orbit", "cargo": {},
		"start_year": g.year, "start_month": g.month, "start_day": g.day,
		"end_year": g.year, "end_month": g.month, "end_day": g.day})
	g._process_launch_arrivals()
	check(str(g.stock_of("mercury")["founders"]) == "broad",
		"an old flight founds under the order standing at arrival: %s" % str(g.stock_of("mercury")["founders"]))
	g.set_colony_stock("standard", [])


	# ── SETTLED WORLDS: after the landing ──
	var rocket0: float = float(inv["Rocket"])
	var n_flights: int = g.active_launches.size()
	check(_launch(g, "Colony Ship", "earth", "mars") < 0, "a Colony Ship to settled Mars is refused")
	check(float(inv["Rocket"]) == rocket0, "and spends nothing: %s" % str(inv["Rocket"]))
	g._run_launch_rule(rule, g._build_orbital_state())
	check(g.active_launches.size() == n_flights, "a standing rule for it launches nothing")
	check(float(inv["Rocket"]) == rocket0, "and spends nothing")
	g.refresh_automation_panel()
	var line: String = ap._describe(rule)
	check(line.contains("not firing") and line.contains("Mars is already settled"),
		"the automation panel says why: %s" % line)
	g.refresh_launch_panel()
	_aim(lp, "Colony Ship", "earth", "mars")
	check(lp.mission_option.is_item_disabled(ci), "the launch panel greys it for Mars")
	check(lp.cost_value.text.contains("Mars is already settled"), "and says why: %s" % lp.cost_value.text)
	n_sent = sent.size()
	lp._on_launch_pressed()
	check(sent.size() == n_sent, "and asks for nothing")
	var picker_ok: Array = lp._target_picker._valid_ids
	check(not picker_ok.has("mars") and not picker_ok.has("earth") and picker_ok.has("venus"),
		"the target picker greys Mars and Earth and leaves Venus open: %s" % str(picker_ok))


	# ── PAUSED ──
	check(ss.paused, "the game is paused")
	inv["Steel"] = 5.0e9
	g.refresh_launch_panel()
	check(float(lp._launch_stock["earth"]["Steel"]) == 5.0e9, "the panel holds 5e9 g of steel")
	check(_launch(g, "Supply Run", "earth", "mars", {"Steel": 1.0e9}) >= 0, "a 1e9 g hold flies")
	check(float(lp._launch_stock["earth"]["Steel"]) == 4.0e9,
		"and the panel holds what is left: %s" % str(lp._launch_stock["earth"]["Steel"]))
	inv["SolarSatellite"] = 5.0 * MissionData.PAYLOAD_MASS_PER_UNIT
	g.refresh_launch_panel()
	var room0: int = int(lp._sat_room)
	check(room0 > 0, "the swarm has room: %d" % room0)
	check(_launch(g, "Solar Deployment", "earth", "sun") >= 0, "a Solar Deployment flies")
	check(int(lp._sat_room) == g.swarm_room() and int(lp._sat_room) == room0 - 1,
		"and the panel's swarm room is Game's: %s vs %s" % [str(lp._sat_room), str(g.swarm_room())])


	# ── BOOKED DATE ──
	var d0: Array = [g.year, g.month, g.day]
	g.refresh_launch_panel()
	var ahead: Array = g._date_add_days(d0[0], d0[1], d0[2], 150)
	var later: Array = g._date_add_days(d0[0], d0[1], d0[2], 100)
	var past: Array = g._date_add_days(d0[0], d0[1], d0[2], 30)
	# Game runs a hundred days on; the panel is not told.
	g.year = int(later[0]); g.month = int(later[1]); g.day = int(later[2])
	for pick: Array in [ahead, past]:
		_aim(lp, "Survey", "earth", "mars")
		lp._calendar._sel_year = int(pick[0])
		lp._calendar._sel_month = int(pick[1]) + 1
		lp._calendar._sel_day = int(pick[2]) + 1
		var n0: int = g.active_launches.size()
		lp._on_launch_pressed()
		check(g.active_launches.size() == n0 + 1, "the booked Survey flies")
		if g.active_launches.size() == n0 + 1:
			var l: Dictionary = g.active_launches[n0]
			var got: Array = [int(l["start_year"]), int(l["start_month"]), int(l["start_day"])]
			var want: Array = ahead if pick == ahead else later
			check(got == want, "%s departs %s: %s" % [
				"a date ahead" if pick == ahead else "a date gone by", str(want), str(got)])


	# ── NAMES ──
	var to_phobos: int = _launch(g, "Survey", "earth", "mars_moon_0")
	check(to_phobos >= 0, "a Survey to Phobos flies")
	g._finish_disassembly("mars_moon_0")
	check(not lp._target_ids.has("mars_moon_0"), "Phobos is gone from the panel's lists")
	lp.refresh_launches(g._compute_launch_display_data())
	var row_text: String = ""
	for row: Button in lp._rows:
		if int(row.get_meta("launch_id", -1)) == to_phobos:
			row_text = (row.get_node("Row/Info") as Label).text
	check(row_text.contains("Phobos") and not row_text.contains("Moon 0"),
		"the flight is listed as Phobos: '%s'" % row_text)

	print("FAILS: ", fails)
	quit()
