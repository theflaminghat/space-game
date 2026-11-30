extends SceneTree

## The launch, build and trade panels offer only what the simulation then does, and a handful of
## readouts say what is actually true.
##
## ── What was wrong ──
##
## SUMMED BILL. A launch checked its fuel, its vehicles, a carrier's structure, the payload and
## each manifest entry against the origin's stock one at a time.  A Supply Run carrying the
## propellant it burns (or Rocket) passed every check on its own; the deductions then clamped at
## zero while the whole hold was still delivered, and the difference was created.
##
## STRAY HOLD. The launch panel kept its manifest across a change of mission and sent it with
## every launch, and Game charged and flew a hold on any mission: a Survey shipped the Supply
## Run's steel.
##
## PANEL GATE. The panel's affordability gate and vehicle count left out the hold's own rockets,
## so a launch read as affordable and Game refused it; the manifest was then cleared anyway.
## Each add was capped at what the origin held, not at what it held less what was already
## listed.
##
## FOUNDERS. Only the panel multiplied a colony ship's vehicles by the founding group's mass, so a
## standing rule flying a Broad group (4x) paid for a Standard one.
##
## ELEVATOR. The panel's energy line read a mods key that does not exist ("cost_mult"), so a
## Space Elevator's discount never reached it.
##
## RELOADED CARRIER. A structure carrier restored from a save was respawned inside Game._ready,
## before the Sun's first frame had built its orbital lanes, so its berth fell back to the Sun's
## centre and it flew into the star.
##
## MOONS. Flights to or from a moon looked the moon up under WorldRoot/Planets, where none is, and
## got no craft; the launch list called Luna "Earth Moon 0".
##
## PANEL SMALLS. The Solar Deployment payload was sized by deployed panels alone, not by the room
## Game sizes it by.  The automatic mission switch left the founding-population box showing, and
## set_current_planet moved the target without re-checking the mission.
##
## AUTOMATION STOCK. The Automation panel was pushed its stock once, in _ready, before any
## inventory existed; the sidebar's refresh call named a Game method that did not exist.
##
## BUILD PANEL. An open level going from none standing to one never got its Active slider; the
## retrofit buttons were re-gated only when the roster changed, not as stock moved; and the
## catalogue offered a retrofit for a copy a queued retrofit had already claimed.
##
## FREIGHT. The trade panel gated Send on the transmission and offered energy, leaving out the
## freight propose_trade charges per gram, so it offered proposals the send refused.
##
## RESEARCH OVERLAP. Antimatter Handling and Stellar Power were laid out on one spot, and
## Antimatter Handling could never be clicked.
##
## READOUTS. Mine rates read "/s" where they are per game-day; the encyclopedia priced a
## repeatable node at its first pass; a statistics series missing from a save was drawn against
## the oldest years; a fresh install's settings switched V-Sync off and left fullscreen;
## `shkadov 1e400` made the star NaN; a moon's lineage was named "H. sapiens earth_moon_0".
##
## ── What is asserted ──
##
## SUMMED BILL. A Supply Run whose hold is the whole propellant stock, or whose hold and vehicles
## together pass the Rocket stock, is refused with nothing spent; one the stock covers flies and
## leaves exactly the remainder.
##
## STRAY HOLD. Game flies a Survey handed a hold without charging it; the panel sends a Survey no
## hold, and keeps the list for the next Supply Run.
##
## PANEL GATE. With Rocket for the vehicles but not the hold's, the cost line counts the hold's
## vehicles, marks the shortfall and launches nothing.  A launch Game refuses keeps the manifest,
## one it accepts clears it, and two adds never list more than the origin holds.
##
## FOUNDERS. A standing Colony Ship rule spends what the panel prices for the same group, and a
## Broad group costs more than three Standard ones.
##
## ELEVATOR. A launch-cost discount at the origin lowers the panel's energy figure.
##
## RELOADED CARRIER. After a save and a load-on-start, the carrier aims at its lane, at the radius
## it aimed at live, and the Sun has one set of lanes.
##
## MOONS. A Survey to Luna and one from Luna each get a craft, both come back after the reload,
## and the launch list calls Luna by name.
##
## PANEL SMALLS. No room means no payload; Game hands the panel swarm_room(); the switch off a
## Colony Ship hides its box; set_current_planet moves a Sun-only mission off a planet target.
##
## AUTOMATION STOCK. Opening the Automation view gives its hold picker the origin's goods, and the
## UI pass keeps them current while it is open.
##
## BUILD PANEL. The first copy finishing gives an open card its Active slider; the retrofit
## buttons follow the stock without a roster change; a queued retrofit takes its copy out of the
## catalogue's can_upgrade.
##
## FREIGHT. Send is greyed when the grid covers the transmission but not the freight, and the send
## agrees; with the energy in hand it is live.
##
## RESEARCH OVERLAP. No two nodes share a position, and both nodes still cost what they did.
##
## READOUTS. The Inventory tab and the build panel's matter rate say "/day"; the encyclopedia
## shows cost_shown(); every series is as long as the year list after a load and a push; the
## settings controls start at V-Sync on and project.godot's fullscreen; the console refuses
## 1e400; a moon lineage is "H. sapiens selenian", "Luna population".
##
## Left out: that applying the settings again leaves an already-windowed window where it is
## (headless has no window to move), and the trade panel's freight line, which is text.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const SAVE_PATH := "user://saves/audit_panels.json"

func _unpause() -> void:
	var ss: Node = root.get_node("SolarSystem")
	ss.paused = false
	ss.ui_paused = false
	paused = false

func _mission_idx(name: String) -> int:
	for i in range(MissionData.MISSION_TYPES.size()):
		if str(MissionData.MISSION_TYPES[i]["name"]) == name:
			return i
	return -1

func _launch(g: Node, mission: String, origin: String, target: String, cargo: Dictionary,
		fuel_id: String, fuel_amount: float, rockets: int) -> int:
	var n0: int = g.active_launches.size()
	g._on_launch_requested({
		"mission": mission, "origin": origin, "target": target, "cargo": cargo,
		"start_offset": 0, "duration": 300, "rockets": rockets,
		"fuel_id": fuel_id, "fuel_amount": fuel_amount, "arrival": "orbit",
	})
	if g.active_launches.size() == n0:
		return -1
	return int((g.active_launches[g.active_launches.size() - 1] as Dictionary)["id"])

## Point the launch panel at a mission between two bodies, as the player would.
func _aim(lp: Node, mission: String, origin: String, target: String) -> void:
	lp.origin_option.selected = lp._origin_ids.find(origin)
	lp.planet_option.selected = lp._target_ids.find(target)
	lp.mission_option.selected = _mission_idx(mission)
	lp.arrival_option.selected = 0
	lp._refresh_validity()
	lp._refresh_cargo()
	lp._update_cost()

func _run() -> void:
	seed(20261114)
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	for n in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	var fuel_id: String = str(MissionData.FUELS[0]["id"])
	var inv: Dictionary = g._planet_inv("earth")
	var lp: Node = g.launch_panel
	var unit: float = MissionData.ROCKET_UNIT_MASS_G
	g.current_planet = "earth"

	# ── SUMMED BILL ──
	inv["Rocket"] = 1.0e14
	inv[fuel_id] = 1.0e12
	check(_launch(g, "Supply Run", "earth", "mars", {fuel_id: 1.0e12}, fuel_id, 1.0e11, 4) < 0,
		"a hold of the whole propellant stock, plus the fuel to fly it, is refused")
	check(float(inv[fuel_id]) == 1.0e12, "and spends nothing: %s" % str(inv[fuel_id]))
	inv["Rocket"] = 3.0e11
	inv[fuel_id] = 1.0e12
	# 1e11 g of Rocket in the hold is 500 more vehicles: 504 x 5e8 = 2.52e11 to fly, 3.52e11 in all.
	check(_launch(g, "Supply Run", "earth", "mars", {"Rocket": 1.0e11}, fuel_id, 1.0e9, 4) < 0,
		"a hold of Rocket that with the vehicles passes the Rocket stock is refused")
	check(float(inv["Rocket"]) == 3.0e11, "and spends nothing: %s" % str(inv["Rocket"]))
	inv["Rocket"] = 1.0e14
	inv[fuel_id] = 1.2e12
	var ok_id: int = _launch(g, "Supply Run", "earth", "mars", {fuel_id: 1.0e12}, fuel_id, 1.0e11, 4)
	check(ok_id >= 0, "a hold and fuel the stock covers flies")
	check(absf(float(inv[fuel_id]) - 1.0e11) < 1.0,
		"leaving exactly the remainder, nothing made: %s" % str(inv[fuel_id]))

	# ── STRAY HOLD (Game) ──
	inv["Steel"] = 5.0e11
	inv[fuel_id] = 1.0e13
	var sv_id: int = _launch(g, "Survey", "earth", "mars", {"Steel": 5.0e11}, fuel_id, 1.0e6, 1)
	check(sv_id >= 0, "a Survey handed a hold still flies")
	check(float(inv["Steel"]) == 5.0e11, "but the steel is not charged: %s" % str(inv["Steel"]))
	for l: Dictionary in g.active_launches:
		if int(l["id"]) == sv_id:
			check((l.get("cargo", {}) as Dictionary).is_empty(), "nor flown: %s" % str(l.get("cargo")))

	# ── STRAY HOLD (panel) ──
	inv["Rocket"] = 1.0e14
	inv[fuel_id] = 1.0e13
	g.refresh_launch_panel()
	var sent: Array = []
	var capture := func(p: Dictionary) -> void: sent.append(p)
	lp.launch_requested.connect(capture)
	_aim(lp, "Supply Run", "earth", "mars")
	lp._manifest = {"Steel": 4.0e11}
	_aim(lp, "Survey", "earth", "mars")
	lp._on_launch_pressed()
	check(sent.size() == 1, "the panel sends the Survey")
	if sent.size() == 1:
		check((sent[0]["cargo"] as Dictionary).is_empty(),
			"with no hold: %s" % str(sent[0]["cargo"]))
	check(lp._manifest.has("Steel"), "and the list is kept for the next Supply Run")

	# ── PANEL GATE ──
	var si: int = _mission_idx("Supply Run")
	_aim(lp, "Supply Run", "earth", "mars")
	var base_rk: int = lp._mission_rockets(si)
	var extra: int = int(ceil(4.0e11 / MissionData.CARGO_PER_ROCKET_G))
	inv["Rocket"] = float(base_rk + 1) * unit
	g.refresh_launch_panel()
	_aim(lp, "Supply Run", "earth", "mars")
	var txt: String = lp.cost_value.text
	check(txt.contains("%d vehicles" % (base_rk + extra)),
		"the cost line counts the hold's %d vehicles too: %s" % [extra, txt])
	check(txt.contains("✗"), "and marks the shortfall: %s" % txt)
	var before_sent: int = sent.size()
	lp._on_launch_pressed()
	check(sent.size() == before_sent, "and the panel does not ask for the launch")
	# Stock the panel was told about, then taken away behind its back: the panel asks, Game refuses.
	inv["Rocket"] = 1.0e14
	g.refresh_launch_panel()
	_aim(lp, "Supply Run", "earth", "mars")
	inv["Steel"] = 1.0e11
	var n_before: int = g.active_launches.size()
	lp._on_launch_pressed()
	check(sent.size() == before_sent + 1, "with the stock it was shown, the panel asks")
	check(g.active_launches.size() == n_before, "Game refuses: the steel is not there")
	check(float(lp._manifest.get("Steel", 0.0)) == 4.0e11,
		"and the refused hold is still listed: %s" % str(lp._manifest))
	inv["Steel"] = 5.0e11
	lp._on_launch_pressed()
	check(g.active_launches.size() == n_before + 1, "with the steel back it flies")
	check(lp._manifest.is_empty(), "and the flown hold is cleared: %s" % str(lp._manifest))
	# Two adds of more than is held.
	g.refresh_launch_panel()
	_aim(lp, "Supply Run", "earth", "mars")
	var held_steel: float = float(inv["Steel"])
	var pick: OptionButton = lp._cargo_pick
	for i in range(pick.item_count):
		if pick.get_item_text(i) == "Steel":
			pick.selected = i
	check(pick.selected >= 0 and pick.get_item_text(pick.selected) == "Steel", "steel is offered")
	for _k in range(2):
		lp._cargo_amt.text = "1e12"
		lp._on_cargo_add()
	check(float(lp._manifest.get("Steel", 0.0)) <= held_steel * (1.0 + 1e-9),
		"two adds list no more than is held: %s of %s" % [str(lp._manifest.get("Steel")), held_steel])
	lp._manifest.clear()
	lp.launch_requested.disconnect(capture)

	# ── FOUNDERS ──
	var ci: int = _mission_idx("Colony Ship")
	var rule: Dictionary = {"type": "launch", "mission": "Colony Ship", "origin": "earth",
		"target": "mars", "fuel": fuel_id, "arrival": "orbit", "keep": 1, "cargo": {}}
	var spent: Dictionary = {}
	for grp: String in ["broad", "standard"]:
		check(g.set_colony_stock(grp, []) == "", "the %s group can be ordered" % grp)
		g._push_colony_stock()
		_aim(lp, "Colony Ship", "earth", "mars")
		inv["Rocket"] = 1.0e15
		inv[fuel_id] = 1.0e15
		var r0: float = float(inv["Rocket"])
		g._auto_launch(rule, g._build_orbital_state())
		spent[grp] = r0 - float(inv["Rocket"])
		# One Colony Ship to a world at a time, so this group's ship leaves the air before the
		# next group is measured on the same route.
		for l: Dictionary in g.active_launches.duplicate():
			if str(l.get("mission", "")) == "Colony Ship":
				g._free_launch_craft(int(l["id"]))
				g.active_launches.erase(l)
		check(absf(float(spent[grp]) - float(lp._mission_rockets(ci)) * unit) < 1.0,
			"a standing rule with a %s group spends what the panel prices: %s vs %s" % [
				grp, str(spent[grp]), str(float(lp._mission_rockets(ci)) * unit)])
	check(float(spent["broad"]) > 3.0 * float(spent["standard"]),
		"a Broad group costs more than three Standard ones: %s vs %s" % [
			str(spent["broad"]), str(spent["standard"])])
	g.set_colony_stock("standard", [])
	g._push_colony_stock()

	# ── ELEVATOR ──
	_aim(lp, "Supply Run", "earth", "mars")
	var e_full: float = lp._launch_energy(si)
	lp.set_launch_mods({"earth": {"cost": 0.25, "duration": 1.0}})
	var e_cut: float = lp._launch_energy(si)
	check(e_cut < e_full, "a launch-cost discount lowers the energy line: %s vs %s" % [e_cut, e_full])
	lp.set_launch_mods({})

	# ── MOONS ──
	inv["Rocket"] = 1.0e14
	inv[fuel_id] = 1.0e13
	var to_luna: int = _launch(g, "Survey", "earth", "earth_moon_0", {}, fuel_id, 1.0e6, 1)
	var from_luna: int = _launch(g, "Survey", "earth_moon_0", "mars", {}, fuel_id, 1.0e6, 1)
	check(to_luna >= 0 and from_luna >= 0, "Surveys to and from Luna launch")
	check(g._launch_satellites.get(to_luna) is Node, "the flight to Luna has a craft")
	check(g._launch_satellites.get(from_luna) is Node, "and so does the flight from it")
	lp.refresh_launches(g._compute_launch_display_data())
	var luna_row: String = ""
	for row: Button in lp._rows:
		if int(row.get_meta("launch_id", -1)) == to_luna:
			luna_row = (row.get_node("Row/Info") as Label).text
	check(luna_row.contains("Luna") and not luna_row.contains("Moon 0"),
		"the launch list calls it Luna: '%s'" % luna_row)

	# ── PANEL SMALLS ──
	var sdi: int = _mission_idx("Solar Deployment")
	lp.set_swarm_state({"earth": 5.0 * MissionData.PAYLOAD_MASS_PER_UNIT}, 0, 10, 0)
	check(lp._payload_batch(sdi) == 0, "no room left in the swarm means no payload")
	lp.set_swarm_state({"earth": 5.0 * MissionData.PAYLOAD_MASS_PER_UNIT}, 0, 10)
	check(lp._payload_batch(sdi) == 1, "with room, one")
	g._pending_swarm = 3
	g.refresh_launch_panel()
	check(int(lp.get("_sat_room")) == g.swarm_room(),
		"Game hands the panel swarm_room(): %s vs %s" % [str(lp.get("_sat_room")), g.swarm_room()])
	g._pending_swarm = 0
	_aim(lp, "Colony Ship", "earth", "mars")
	lp._refresh_stock_ui()
	check(lp._stock_box.visible, "a Colony Ship shows its founding population")
	lp.planet_option.selected = lp._target_ids.find("sun")
	lp._refresh_validity()
	check(lp.mission_option.selected != ci, "the Sun moves the mission off the Colony Ship")
	check(not lp._stock_box.visible, "and the founding population goes with it")
	_aim(lp, "Solar Deployment", "earth", "sun")
	check(lp.mission_option.selected == sdi, "a Solar Deployment to the Sun")
	lp.set_current_planet("mars")
	check(lp.mission_option.selected != sdi,
		"set_current_planet onto Mars moves the mission off one that only flies to the Sun")

	# ── AUTOMATION STOCK ──
	var ap: Node = g.sidebar.automation_panel
	inv["Steel"] = 5.0e11
	g.sidebar.hide_all()
	check(g.has_method("refresh_automation_panel"), "Game answers the sidebar's refresh")
	g.sidebar._on_automation_pressed()
	check(ap.visible, "the Automation view is open")
	var ap_stock: Dictionary = (ap.get("_stocks") as Dictionary).get("earth", {})
	check(float(ap_stock.get("Steel", 0.0)) == 5.0e11,
		"and its hold picker has Earth's steel: %s" % str(ap_stock.get("Steel")))
	inv["Steel"] = 7.0e11
	# A card raised on any of these frames pauses the clock, and the UI pass is behind the pause.
	g._pending_event_notifications.clear()
	for _i in range(20):
		_unpause()
		g._ui_refresh_accum = 10.0
		await process_frame
		ap_stock = (ap.get("_stocks") as Dictionary).get("earth", {})
		if float(ap_stock.get("Steel", 0.0)) >= 7.0e11:
			break
	# At least: Earth goes on making steel on the frames that run.
	check(float(ap_stock.get("Steel", 0.0)) >= 7.0e11,
		"and the UI pass keeps it current while open: %s" % str(ap_stock.get("Steel")))
	g.sidebar.hide_all()

	# ── BUILD PANEL ──
	var bp: Node = g.build_panel
	var roster: Array = g.planet_buildings.get("earth", [])
	while roster.has("Workshop"):
		roster.erase("Workshop")
	g.planet_buildings["earth"] = roster
	g.build_queue.erase("earth")
	g._mark_prod_dirty("earth")
	bp.set_planet("earth", g._get_catalog_for_display())
	bp._fill_card("Workshop")
	check(bp._rows.has("Workshop"), "the Workshop card is open")
	check(bp._rows.has("Workshop") and bp._rows["Workshop"].get("active_slider") == null,
		"with none standing there is nothing to switch off")
	(g.planet_buildings["earth"] as Array).append("Workshop")
	g._mark_prod_dirty("earth")
	bp.apply_counts(g._get_catalog_for_display())
	var slider: Variant = bp._rows["Workshop"].get("active_slider") if bp._rows.has("Workshop") else null
	check(slider is HSlider and (slider as HSlider).is_inside_tree() and int((slider as HSlider).max_value) == 1,
		"the first one standing brings its Active slider, in place")
	var up_cost: Dictionary = g._upgrade_cost("Workshop", g._next_level_name("Workshop"))
	check(not up_cost.is_empty(), "a Workshop retrofit has a bill")
	for res: String in up_cost:
		if not (res in g.GLOBAL_POOLS):
			inv[res] = 0.0
	bp.apply_counts(g._get_catalog_for_display())
	var ups: Array = bp._rows["Workshop"]["upgrade"]
	check(ups.size() == bp.BATCH_SIZES.size() and (ups[0] as Button).disabled, "with nothing to pay for it, ↑1 is greyed")
	for res: String in up_cost:
		if not (res in g.GLOBAL_POOLS):
			inv[res] = float(up_cost[res]) * 4.0
	bp.refresh_affordability(g._build_cost_stockpiles())
	check(ups.size() == bp.BATCH_SIZES.size() and not (ups[0] as Button).disabled,
		"the materials arriving lights ↑1 without a roster change")
	check(ups.size() == bp.BATCH_SIZES.size() and (ups[1] as Button).disabled, "while ↑10 stays greyed with one standing")
	check(g.try_upgrade("earth", "Workshop"), "one retrofit is queued")
	var ws: Dictionary = {}
	for e: Dictionary in g._get_catalog_for_display():
		if str(e["name"]) == "Workshop":
			ws = e
	check(not bool(ws.get("can_upgrade", true)),
		"with its only copy claimed by a queued retrofit, the catalogue offers no other")
	bp.apply_counts(g._get_catalog_for_display())
	bp.refresh_affordability(g._build_cost_stockpiles())
	check(ups.size() == bp.BATCH_SIZES.size() and (ups[0] as Button).disabled, "and ↑1 is greyed")
	g.build_queue.erase("earth")

	# ── FREIGHT ──
	var star: String = "Alpha Centauri A"
	g.colonized_stars.append(star)
	g._col_star_set[star] = true
	g._colony_year[star] = g.year
	g.world_pop[star] = 1.0e8
	var tp: Node = g._trade_panel
	var ask: Dictionary = {"Fe": 1.0e6}
	var freight: float = g.trade_freight(star, {}, ask)
	rt.resources["energy"] = float(g.MSG_ALLY_ENERGY) * 10.0
	check(freight > float(g.MSG_ALLY_ENERGY) * 10.0,
		"a tonne four light-years costs more than the transmission: %s" % freight)
	tp.open(star)
	tp._request = ask.duplicate()
	tp._refresh()
	check(tp._send.disabled, "Send is greyed when the grid covers the transmission but not the freight")
	check(g.propose_trade(star, "earth", {}, ask) != "", "and the send would refuse it")
	rt.resources["energy"] = 1.0e30
	tp.open(star)
	tp._request = ask.duplicate()
	tp._refresh()
	check(not tp._send.disabled, "with the energy in hand it is live: %s" % tp._send.tooltip_text)
	tp.close()

	# ── RESEARCH OVERLAP ──
	var spots: Dictionary = {}
	var costs: Dictionary = {}
	for n in load("res://ResearchTreeData.gd").build():
		var key: String = str(n.position)
		check(not spots.has(key), "%s and %s share %s" % [str(spots.get(key, "")), n.id, key])
		spots[key] = n.id
		costs[str(n.id)] = float(n.cost.get("science", 0.0))
	# What the two cost before either moved, pinned.
	for pair: Array in [["antimatter_handling", 2.5173407947509837e31],
			["stellar_energy_harvesting", 4.419420979922254e31]]:
		var c: float = float(costs.get(str(pair[0]), 0.0))
		check(absf(c / float(pair[1]) - 1.0) < 1.0e-9,
			"%s still costs what it did: %s vs %s" % [str(pair[0]), str(c), str(pair[1])])

	# ── READOUTS ──
	var ip: Node = g._inventory_page
	ip.set_inventory("earth", g.get_planet_data("earth"))
	var rate_labels: Dictionary = ip.get("_rate_labels")
	check(not rate_labels.is_empty(), "the Inventory tab lists rates")
	for k: String in rate_labels:
		check((rate_labels[k] as Label).text.ends_with("/day"),
			"a mine rate is per day: '%s'" % (rate_labels[k] as Label).text)
		break
	check(Units.format_rate("minerals", 5.0).ends_with("Grams/day"),
		"and so is the build panel's: '%s'" % Units.format_rate("minerals", 5.0))

	var rnode: ResearchNode = rt.get_research_node("radio_astronomy")
	var lvl0: int = rnode.level
	rnode.level = 2
	var wiki: String = load("res://wiki_data.gd")._research_page("radio_astronomy", g)
	var shown: String = Units.format_si(float(rnode.cost_shown()["science"]), "FLOP")
	check(shown != Units.format_si(float(rnode.cost["science"]), "FLOP"), "the next pass costs more")
	check(wiki.contains(shown), "the encyclopedia shows the next pass, %s" % shown)
	rnode.level = lvl0

	var sp: Node = g.statistics_page
	var graph = sp.get_graph()
	var years: Array = []
	var sci: Array = []
	for y in range(2000, 2010):
		years.append(y)
		sci.append(float(y))
	sp.load_save_data({"years": years, "history": {"science": sci, "energy": [1.0, 2.0, 3.0]}})
	check((graph.history_data["energy"] as Array).size() == 10,
		"a short series is filled to the years on load: %d" % (graph.history_data["energy"] as Array).size())
	check(float((graph.history_data["energy"] as Array)[9]) == 3.0, "keeping its last point last")
	var snap: Dictionary = {}
	for m: Dictionary in graph.series_meta:
		snap[str(m["key"])] = 5.0
	sp.push_snapshot(2010, snap)
	for m: Dictionary in graph.series_meta:
		var arr: Array = graph.history_data.get(str(m["key"]), [])
		check(arr.size() == graph.history_years.size(),
			"%s is as long as the years after a push: %d of %d" % [m["key"], arr.size(), graph.history_years.size()])
	sp.clear_history()

	var sm: Node = load("res://settings_menu.gd").new()
	sm._build_ui()   # the controls alone: _ready would read the player's settings file
	check(sm._vsync_btn.button_pressed, "V-Sync starts on")
	check(sm._fullscreen_btn.button_pressed == sm.default_fullscreen(),
		"fullscreen starts at what project.godot opens in")
	check(sm.default_fullscreen(), "which here is fullscreen")
	sm.free()

	var con: Node = null
	for nd in g.find_children("*", "CanvasLayer", true, false):
		if nd.get_script() != null and str(nd.get_script().resource_path).ends_with("DevConsole.gd"):
			con = nd
	var sol: Node = root.get_node("SolarSystem")
	sol.star_thrust_mult = 1.0
	if con != null:
		con._run("shkadov 1e400")
	check(con != null and is_finite(float(sol.star_thrust_mult)) and float(sol.star_thrust_mult) == 1.0,
		"the console refuses 1e400: x%s" % str(sol.star_thrust_mult))
	sol.star_thrust_mult = 1.0

	var etd = load("res://EvolutionTreeData.gd")
	var moon: Dictionary = etd.planet_variant("earth_moon_0", "root", Vector2.ZERO)
	check(str(moon["name"]) == "H. sapiens selenian", "a moon lineage is selenian: %s" % moon["name"])
	check(str(moon["subtitle"]) == "Luna population", "and lives on Luna: %s" % moon["subtitle"])

	# ── RELOADED CARRIER ── last, because it reloads the scene
	var sname: String = ""
	for m: Dictionary in MissionData.MISSION_TYPES:
		if str(m.get("structure", "")) != "":
			sname = str(m["name"])
			var cost: Dictionary = g._find_building_def(str(m["structure"])).get("cost", {})
			for res: String in cost:
				if not (res in g.GLOBAL_POOLS):
					inv[res] = 1.0e20
			break
	inv["Rocket"] = 1.0e20
	inv[fuel_id] = 1.0e20
	var sun: Node3D = g.get_node("WorldRoot/Planets/sun")
	var carrier: int = _launch(g, sname, "earth", "sun", {}, fuel_id, 1.0e6, 20)
	check(carrier >= 0, "a %s carrier is in flight" % sname)
	var live_aim: float = -1.0
	var craft: Variant = g._launch_satellites.get(carrier)
	if craft is Node3D:
		live_aim = ((craft as Node3D).get("swarm_target_pos") - sun.global_position).length()
	check(live_aim > 1.0, "live, it aims at its lane: %s from the centre" % live_aim)
	var lanes_live: int = 0
	for c in sun.get_children():
		if "_infra_" in str(c.name):
			lanes_live += 1
	check(g.save_game(SAVE_PATH), "the run saves")
	gs.current_save_path = SAVE_PATH
	gs.should_load_on_start = true
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(10): await process_frame
	var g2: Node = current_scene
	gs.should_load_on_start = false
	gs.current_save_path = ""
	var sun2: Node3D = g2.get_node("WorldRoot/Planets/sun")
	var back: Variant = g2._launch_satellites.get(carrier)
	var re_aim: float = -1.0
	if back is Node3D:
		re_aim = ((back as Node3D).get("swarm_target_pos") - sun2.global_position).length()
	check(re_aim > 1.0 and absf(re_aim - live_aim) < live_aim * 0.05,
		"restored from the save, it aims at the same lane: %s vs %s" % [re_aim, live_aim])
	var lanes_back: int = 0
	for c in sun2.get_children():
		if "_infra_" in str(c.name):
			lanes_back += 1
	check(lanes_back == lanes_live, "and the Sun has one set of lanes: %d vs %d" % [lanes_back, lanes_live])
	check(g2._launch_satellites.get(to_luna) is Node and g2._launch_satellites.get(from_luna) is Node,
		"the Luna flights come back with the save too")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

	print("FAILS: %d" % fails)
	quit()
