extends SceneTree

## A run starts clean and a save loads as what was saved, whatever the session did before it.
##
## A real load always runs on a fresh node_3d.tscn: the start menu changes scene and Game._ready
## calls load_game.  So what leaks from one run into the next comes through the autoloads —
## GameSession, SolarSystem, ResearchTree — and an in-process load that reuses the scene hides
## every ordering bug that leans on state already in memory.  Most of this test therefore drives
## the real order, one scene per step.
##
## ── What was wrong ──
##
## SLOT. GameSession.current_save_path outlived its run.  A new game begun after loading "Alpha"
## autosaved over Alpha and offered "Alpha" as its name; a run loaded from the sandbox slot saved
## into a file the start menu rewrites every time it opens.
##
## FAILED LOAD. load_game returned silently on a missing, truncated or non-Dictionary file, and
## _ready did not fall back, so the run was the scene's defaults: year 2026, no rosters.  The path
## still pointed at the bad file, so the autosave wrote over it.
##
## STAR. load_game merged the saved lifted total into whatever SolarSystem held with maxf, and
## never reset the star, so the last run's lifting and the console's thrust multiplier carried
## into the loaded game.  The next sliver lifted snapped the Sun to the previous run's mass.
##
## NEIGHBOURS. The setup screen's "Neighbours" choice was read live from GameSession and never
## saved, so an "Alone" run reloaded after the app restarted had the Standard sky.
##
## RESEARCH. load_state took LOCKED and AVAILABLE straight from the file.  The 1945 sandbox fixture
## predates planetary_disassembly and adiabatic_logic, which stayed LOCKED with every prerequisite
## known; a save from before megastructure_materials gained stellar_energy_harvesting kept it
## AVAILABLE, or running, without it.
##
## LEFT SOL. has_left_solar_system was not saved, so every load of a run that had outlived Sol
## announced the loss again.
##
## SPEED. _ready counted the speed rungs at the scene's default year, and load_game's timescale
## update then announced the loaded year's top rung as newly earned.  The load also claimed to
## resume at "the correct (fast) speed" and resumed at 1×.
##
## FRONT. _seed_front ran before the clock was set, so the rival front was dated from 2026 and its
## signature reached Sol 81 years late.
##
## DISASSEMBLY. load_game pushed the disassembly look before restoring the removal ledger, which on
## a fresh scene is empty at that point, and never hid a world taken apart entirely.
##
## TILES. The settled-tile cache was keyed on the year and survived a load at the same year.
##
## SCHEDULE. The catastrophe checks rolled with the year they ran in and scheduled the next one
## from it, while the forecast rolls with the scheduled year.  A check runs late whenever a fast
## frame, the real-time cooldown or a warning holds it, so the forecast was wrong and a reload
## could re-roll the rock by landing the check on another frame.
##
## AUTOSAVE. An autosave taken while an impact warning was up saved the schedule already advanced
## past the rock, and the warning is not saved, so reloading it dodged the rock.
##
## LANES. Planet._ready drew the Sun at SolarSystem.current_year, which on a fresh scene is still
## the last run's year, and the solar-orbit lanes were laid out from that on the first frame: after
## a red-giant ending every structure in solar orbit was drawn a sixteenth of its size.
##
## ── What is asserted ──
##
## SLOT. A run begun through the setup screen after a named save is unnamed and offers its year; a
## run loaded from a slot is that slot, and one loaded from the sandbox is not.
##
## FAILED LOAD. A truncated save opens a new 1945 run with Earth's starting roster, an unnamed slot
## and a timeline entry saying the file was not loaded.
##
## STAR. A pristine save loaded over a lifted Sun with a thrust multiplier comes back pristine, at
## multiplier 1, and a sliver lifted afterwards leaves it within a sliver of 1 M☉.
##
## NEIGHBOURS. An "Alone" run has no density and no hostile share, and keeps both through a load
## with the setup choices gone.
##
## RESEARCH. After a real load of the fixture, no node is LOCKED with every prerequisite known and
## none is AVAILABLE without one; the two new nodes are AVAILABLE.  Through load_state: a stale
## AVAILABLE node locks, a first pass running without its prerequisite is stopped and dropped, and
## one whose prerequisite is queued waits behind it while the prerequisite begins.
##
## LEFT SOL. The latch survives a real load.
##
## SPEED. A year-250 000 save loads without announcing any speed rung, with every rung it has
## reached counted, and with "fastest unlocked" in the settings it resumes on the top one.
##
## FRONT. A new run's front is dated 1945 minus its head start.
##
## DISASSEMBLY. After a real load, a world taken apart is hidden and one partly taken apart is
## drawn smaller.
##
## TILES. A load at the same year shows the loaded run's settled cluster.
##
## SCHEDULE. Checked late by 1 to 20 000 years, the asteroid check strikes the forecast's world
## with the forecast's toll and schedules the forecast's next rock.  The plague and war checks
## decide and kill exactly as they do on time; late by less than a gap they schedule the same next
## year, and outrun by several gaps they rejoin the on-time chain at its first entry ahead of the
## clock, leaving no overdue checks behind.
##
## AUTOSAVE. Nothing is written while a warning is up, and the save is taken once it is answered.
##
## LANES. A run begun after a red-giant ending lays out the Orbital Habitat lane exactly as a fresh
## launch does.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const ALPHA  := "user://saves/audit_saves_alpha.json"
const BETA   := "user://saves/audit_saves_beta.json"
const BROKEN := "user://saves/audit_saves_broken.json"
const OLD    := "user://saves/audit_saves_old.json"
const TILES  := "user://saves/audit_saves_tiles.json"
const AUTO   := "user://saves/audit_saves_auto.json"

## A fresh game scene, the way the start menu or the setup screen opens one.  With a path it is a
## load (StartMenu._on_load_confirm_pressed); without, a new run (game_setup._on_begin), leaving
## whatever slot GameSession already holds alone.
func _enter(load_path: String = "") -> Node:
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = load_path != ""
	if load_path != "":
		gs.current_save_path = load_path
	paused = false
	root.get_node("SolarSystem").ui_paused = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30):
		await process_frame
	paused = false
	return current_scene

func _habitat_lane(g: Node) -> Dictionary:
	var sun: Node = g.get_node("WorldRoot/Planets/sun")
	for lane: Dictionary in (sun.get("_infra") as Array):
		if str(lane.get("type", "")) == "Orbital Habitat":
			return lane
	return {}

func _live_ids(g: Node) -> Array:
	return (g.timeline_panel.get("_canvas").get("_live_ids") as Dictionary).keys()

func _speed_notes(g: Node) -> Array:
	return _live_ids(g).filter(func(id: Variant) -> bool: return str(id).begins_with("speed_tier_"))

## Nodes whose state disagrees with their prerequisites: LOCKED with all of them known, or
## AVAILABLE without one.
func _misderived(rt: Node) -> Array:
	var out: Array = []
	for n: ResearchNode in rt.nodes.values():
		if n.is_known() or n.state == ResearchNode.State.RESEARCHING:
			continue
		var met: bool = true
		for p in n.prerequisites:
			if not rt.is_unlocked(str(p)):
				met = false
		if met and n.state == ResearchNode.State.LOCKED:
			out.append("%s locked" % n.id)
		elif not met and n.state == ResearchNode.State.AVAILABLE:
			out.append("%s available" % n.id)
	return out

func _unpause(g: Node) -> void:
	root.get_node("SolarSystem").ui_paused = false
	g.get_tree().paused = false

func _run() -> void:
	seed(20261114)
	var gs: Node = root.get_node("GameSession")
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	gs.setup = {}
	gs.current_save_path = ""

	# ── A fresh launch: the baseline, and the front ──
	var g0: Node = await _enter()
	var base_lane: Dictionary = _habitat_lane(g0)
	check(not base_lane.is_empty(), "the Sun has an Orbital Habitat lane")
	var head: float = float(gs.choice("front").get("head_years", 0.0))
	check(bool(g0.front_on) and head > 0.0, "the default run has a front with a head start")
	check(is_equal_approx(float(g0.front_year), 1945.0 - head),
		"the front is dated from 1945: %s, want %s" % [str(g0.front_year), str(1945.0 - head)])
	# The player saves under a name: the run is now that slot.
	g0._on_save_requested("audit_saves_alpha")
	check(str(gs.current_save_path) == ALPHA, "a named save names the run")

	# ── The previous run ended at the red-giant tip; the next is begun as "Alone" ──
	ss.current_year = 7_589_000_000
	gs.setup = {"neighbours": 0}
	var g1: Node = await _enter()
	check(str(gs.current_save_path) == "",
		"a new run is not the slot the last one was saved to: '%s'" % str(gs.current_save_path))
	check(str(g1._default_save_name()) == "Humanity 1945",
		"and offers its year as a name: '%s'" % str(g1._default_save_name()))
	var lane1: Dictionary = _habitat_lane(g1)
	check(not lane1.is_empty()
		and absf(float(lane1.get("radius", 0.0)) - float(base_lane["radius"])) < 1.0e-6
		and absf(float(lane1.get("mscale", 0.0)) - float(base_lane["mscale"])) < 1.0e-9,
		"after a red-giant ending the habitat lane is a fresh launch's: radius %s / scale %s vs %s / %s" % [
			str(lane1.get("radius", 0.0)), str(lane1.get("mscale", 0.0)),
			str(base_lane["radius"]), str(base_lane["mscale"])])
	check(is_equal_approx(g1.alien_density_scale(), 0.0) and is_equal_approx(g1._hostile_share(), 0.0),
		"an Alone run has no neighbours: density %s, hostile share %s" % [
			str(g1.alien_density_scale()), str(g1._hostile_share())])
	# What the next load has to bring back.
	g1.has_left_solar_system = true
	g1.year = 250_000
	g1._disassembled["mars"] = true
	var vcomp: Dictionary = g1._body_composition("venus")
	for layer: String in ["atmosphere", "crust"]:
		for compound: String in (vcomp[layer] as Dictionary):
			g1._record_removed("venus", layer, compound, float((vcomp[layer] as Dictionary)[compound]))
	for compound: String in (vcomp["mantle"] as Dictionary):
		g1._record_removed("venus", "mantle", compound, float((vcomp["mantle"] as Dictionary)[compound]) * 0.8)
	check(g1.save_game(BETA), "the run saves")

	# ── The app restarts (no setup choices); the star is left lifted and boosted; Beta loads ──
	gs.setup = {}
	ss.lift_star_mass(0.1)
	ss.star_thrust_mult = 1000.0
	check(ss.star_mass_msun < 0.95, "the star the next load starts from is lifted: %s" % str(ss.star_mass_msun))
	var g2: Node = await _enter(BETA)
	check(g2.year == 250_000, "the save loaded: year %d" % g2.year)
	check(str(gs.current_save_path) == BETA, "a loaded run is its slot")
	check(absf(float(ss.star_lifted_msun)) < 1.0e-12 and is_equal_approx(float(ss.star_mass_msun), 1.0),
		"a pristine save loads a pristine Sun: lifted %s, mass %s" % [
			str(ss.star_lifted_msun), str(ss.star_mass_msun)])
	check(is_equal_approx(float(ss.star_thrust_mult), 1.0),
		"and the console's thrust multiplier is not carried in: %s" % str(ss.star_thrust_mult))
	ss.lift_star_mass(1.0e-9)
	check(float(ss.star_mass_msun) > 0.999,
		"a sliver lifted after the load takes a sliver: %s" % str(ss.star_mass_msun))
	check(int(g2.setup_neighbours_total) == 0 and is_equal_approx(g2.alien_density_scale(), 0.0)
		and is_equal_approx(g2._hostile_share(), 0.0),
		"the Alone run is still alone with the setup choices gone: total %d, density %s, share %s" % [
			int(g2.setup_neighbours_total), str(g2.alien_density_scale()), str(g2._hostile_share())])
	check(bool(g2.has_left_solar_system), "a run that outlived Sol still has")
	check(_speed_notes(g2).is_empty(), "loading announces no speed rung: %s" % str(_speed_notes(g2)))
	check(int(g2._speed_tiers_unlocked) == g2.unlocked_speed_tiers(),
		"and counts every rung the year has reached: %d of %d" % [
			int(g2._speed_tiers_unlocked), g2.unlocked_speed_tiers()])
	var planets2: Node = g2.get_node("WorldRoot/Planets")
	var mars2: Node3D = planets2.get_node("mars")
	check(bool(mars2.get("_engulfed")) and not mars2.visible, "a world taken apart is gone after a load")
	var venus2: Node3D = planets2.get_node("venus")
	check(float(venus2.get("_strip_remaining")) < 0.99,
		"and one partly taken apart is drawn smaller: %s of its mass" % str(venus2.get("_strip_remaining")))
	ss.reset_star()

	# ── A truncated save ──
	var text: String = FileAccess.get_file_as_string(BETA)
	var bf := FileAccess.open(BROKEN, FileAccess.WRITE)
	bf.store_string(text.substr(0, text.length() / 2))
	bf.close()
	var g3: Node = await _enter(BROKEN)
	check(g3.year == 1945, "a save that does not parse starts a new run: year %d" % g3.year)
	check((g3.planet_buildings.get("earth", []) as Array).size() > 1000,
		"with Earth's 1945 roster: %d" % (g3.planet_buildings.get("earth", []) as Array).size())
	check(str(gs.current_save_path) == "",
		"and no slot, so nothing autosaves over the bad file: '%s'" % str(gs.current_save_path))
	check(_live_ids(g3).has("load_failed"), "and says the file was not loaded")

	# ── The 1945 sandbox fixture, through a real load ──
	DirAccess.copy_absolute(ProjectSettings.globalize_path("res://tests/fixtures/old_sandbox_1945.json"),
		ProjectSettings.globalize_path(OLD))
	var g4: Node = await _enter(OLD)
	check(rt.nodes.size() > 0 and _misderived(rt).is_empty(),
		"every node's availability follows its prerequisites: %s" % str(_misderived(rt)))
	for id: String in ["planetary_disassembly", "adiabatic_logic"]:
		var n: ResearchNode = rt.get_research_node(id)
		check(n != null and n.state == ResearchNode.State.AVAILABLE,
			"%s can be started: %s" % [id, str(n)])

	# ── The sandbox slot is not adopted ──
	var SB = load("res://sandbox_save.gd")
	SB.write()
	gs.current_save_path = SB.SAVE_PATH
	check(g4.load_game(SB.SAVE_PATH), "the sandbox loads")
	check(str(gs.current_save_path) == "",
		"and a run played from it is not the slot the menu rewrites: '%s'" % str(gs.current_save_path))
	_unpause(g4)

	# ── The schedule: a late check does what the forecast said ──
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	_unpause(g4)
	g4._pending_event_notifications.clear()
	var y0: int = g4.year
	for t: String in g4.FORECAST_TRACKS:
		g4.foresight_frontier[t] = float(y0) + 1.0e6
	check(g4._impact_targets().size() >= 4, "several worlds an impact could strike: %d" % g4._impact_targets().size())
	g4._next_impact_year = y0 + 300
	var rocks: Array = g4.forecast_events().filter(func(e: Dictionary) -> bool:
		return str(e["kind"]) == "asteroid")
	check(rocks.size() >= 2, "two rocks are forecast: %d" % rocks.size())
	if rocks.size() >= 2:
		var first: Dictionary = rocks[0]
		var second: Dictionary = rocks[1]
		for lag: int in [1, 7, 50, 999, 20_000]:
			g4.year = int(first["year"]) + lag
			g4._next_impact_year = int(first["year"])
			g4._impact_cooldown_ms = 0
			g4._pending_threat = {}
			g4._check_asteroid_impact()
			var got: Dictionary = g4._pending_threat
			check(str(got.get("target", "")) == str(first["target"])
				and is_equal_approx(float(got.get("kill_frac", -1.0)), float(first["kill_frac"])),
				"%d years late, the rock is the forecast's: %s %s vs %s %s" % [lag,
					str(got.get("target", "")), str(got.get("kill_frac", -1.0)),
					str(first["target"]), str(first["kill_frac"])])
			check(g4._next_impact_year == int(second["year"]),
				"%d years late, the next rock is the forecast's: %d vs %d" % [
					lag, g4._next_impact_year, int(second["year"])])
			g4._pending_threat = {}
			_unpause(g4)
	g4.year = y0

	# Plague and war: one scheduled year where each fires, decided on time and then late.
	var colonies: Array = g4.colonized_planets.duplicate()
	g4.colonized_planets = []           # one world, so the war has something to fight over
	g4.policies["military_spending"] = 50.0
	g4._mark_prod_dirty()
	for spec: Array in [["pandemic", "pandemic_fires", "_next_pandemic_year", "_pandemic_cooldown_ms",
				"_check_pandemic", g4.pandemic_probability(), "pandemic_schedule",
				g4.PANDEMIC_GAP_MIN, g4.PANDEMIC_GAP_MAX],
			["nuclear", "nuclear_fires", "_next_nuclear_year", "_nuclear_cooldown_ms",
				"_check_nuclear_war", g4.nuclear_probability(), "nuclear_schedule",
				g4.NUCLEAR_GAP_MIN, g4.NUCLEAR_GAP_MAX]]:
		var kind: String = str(spec[0])
		var p: float = float(spec[5])
		var gap_min: int = int(spec[7])
		var gap_max: int = int(spec[8])
		check(p > 0.0, "a %s can happen in this state: %s" % [kind, str(p)])
		if p <= 0.0:
			continue
		var due: int = -1
		for y in range(y0 + 10, y0 + 20_000):
			if g4._roll(str(spec[1]), y) < p:
				due = y
				break
		check(due > 0, "a scheduled %s year that fires exists" % kind)
		if due < 0:
			continue
		var pop0: Dictionary = (g4.world_pop as Dictionary).duplicate()
		var strain0: float = g4._arms_strain
		var roster0: Dictionary = (g4.planet_buildings as Dictionary).duplicate(true)
		# Late by less than one gap, and then by several: the clock has outrun the next entries.
		var lags: Array = [0, 3, gap_min - 1, gap_max * 3]
		var outcomes: Array = []
		for lag: int in lags:
			g4.world_pop = pop0.duplicate()
			g4._invalidate_pop_parts()
			g4._arms_strain = strain0
			g4.planet_buildings = roster0.duplicate(true)
			g4._mark_prod_dirty()
			g4.game_over = false
			g4.year = due + lag
			g4.set(str(spec[2]), due)
			g4.set(str(spec[3]), 0)
			g4.call(str(spec[4]))
			outcomes.append([float(g4.world_pop.get("earth", 0.0)), int(g4.get(str(spec[2])))])
		var on_time: Array = outcomes[0]
		check(float(on_time[0]) < float(pop0.get("earth", 0.0)), "on time, the %s happens" % kind)
		for i in range(1, outcomes.size()):
			check(is_equal_approx(float(outcomes[i][0]), float(on_time[0])),
				"%d years late, a %s check kills what an on-time one does: %s vs %s" % [
					int(lags[i]), kind, str(outcomes[i][0]), str(on_time[0])])
		for i in range(1, outcomes.size() - 1):
			check(int(outcomes[i][1]) == int(on_time[1]),
				"%d years late, the next %s is the on-time one's: %d vs %d" % [
					int(lags[i]), kind, int(outcomes[i][1]), int(on_time[1])])
		# Outrun: the schedule rejoins the chain the on-time checks walk, ahead of the clock, rather
		# than starting a new one or leaving a bank of overdue checks behind it.
		var late_next: int = int(outcomes[outcomes.size() - 1][1])
		var late_year: int = due + int(lags[lags.size() - 1])
		var chain: Array = []
		var e: int = due
		while e <= late_year + gap_max:
			g4.year = e
			e = g4._next_on_schedule(e, str(spec[6]), gap_min, gap_max)
			chain.append(e)
		var first_ahead: int = -1
		for c: int in chain:
			if c >= late_year and (first_ahead < 0 or c < first_ahead):
				first_ahead = c
		check(late_next == first_ahead,
			"outrun by %d years, the next %s is the chain's first ahead of the clock: %d vs %d (year %d)" % [
				int(lags[lags.size() - 1]), kind, late_next, first_ahead, late_year])
		g4.world_pop = pop0.duplicate()
		g4._invalidate_pop_parts()
		g4._arms_strain = strain0
		g4.planet_buildings = roster0.duplicate(true)
		g4._mark_prod_dirty()
	g4.colonized_planets = colonies
	g4.game_over = false
	g4.year = y0
	g4._pending_event_notifications.clear()
	_unpause(g4)

	# ── Autosave waits for the warning to be answered ──
	var sm: Node = g4.settings_menu
	var opt: OptionButton = sm.get("_autosave_option")
	var autosave_was: int = opt.selected
	opt.selected = 1
	gs.current_save_path = AUTO
	DirAccess.remove_absolute(ProjectSettings.globalize_path(AUTO))
	ss.paused = true
	g4._autosave_accum = 1.0e9
	g4._pending_threat = {"kind": "asteroid", "target": "earth", "kill_frac": 0.5}
	g4._process(0.016)
	check(not FileAccess.file_exists(AUTO), "no autosave while a warning is up")
	g4._pending_threat = {}
	g4._process(0.016)
	check(FileAccess.file_exists(AUTO), "and one as soon as it is answered")
	opt.selected = autosave_was
	gs.current_save_path = ""

	# ── Tiles: a load at the same year shows the loaded run ──
	g4._tile_presence_year = -1
	g4._refresh_tile_presence()
	var cname: String = ""
	var cid: String = ""
	for c: Dictionary in load("res://StarMapPanel.gd").star_clusters():
		if bool(c.get("is_home", false)):
			continue
		var id: String = g4._region_id(c["pos"] as Vector3)
		if not (g4._tile_presence as Dictionary).has(id):
			cname = str(c["name"])
			cid = id
			break
	check(cname != "", "there is an unsettled cluster in a tile of its own")
	if cname != "":
		g4.cluster_colonized[cname] = 1.0
		g4.save_game(TILES)
		g4.cluster_colonized.erase(cname)
		g4._tile_presence_year = -1
		g4._refresh_tile_presence()
		check(not (g4._tile_presence as Dictionary).has(cid), "before the load its tile is empty")
		g4.load_game(TILES)
		_unpause(g4)
		g4._refresh_tile_presence()
		check(float((g4._tile_presence as Dictionary).get(cid, 0.0)) > 0.0,
			"after a load at the same year its tile is settled")

	# ── Speed: "fastest unlocked" resumes a deep-time save at its fastest ──
	var sopt: OptionButton = sm.get("_speed_option")
	var speed_was: int = sopt.selected
	sopt.selected = 2
	g4.load_game(BETA)
	_unpause(g4)
	check(g4._speed_tier == g4.unlocked_speed_tiers() - 1 and g4._speed_tier > 1,
		"with the fastest unlocked chosen, a year-250 000 load runs on rung %d of %d" % [
			g4._speed_tier, g4.unlocked_speed_tiers()])
	sopt.selected = speed_was
	ss.reset_star()

	# ── Research: a tree that changed under the save ──
	var built: Array = load("res://ResearchTreeData.gd").build()
	rt.load_tree(built)
	var behind: Dictionary = {"stellar_energy_harvesting": true}
	var frontier: Array = ["stellar_energy_harvesting"]
	while not frontier.is_empty():
		var cur: ResearchNode = rt.get_research_node(str(frontier.pop_back()))
		for child in cur.unlocks:
			if not behind.has(str(child)):
				behind[str(child)] = true
				frontier.append(str(child))
	check(behind.has("megastructure_materials"), "megastructure_materials needs stellar_energy_harvesting")
	var base_nodes: Dictionary = {}
	for n: ResearchNode in built:
		var known: bool = not behind.has(n.id)
		base_nodes[n.id] = {"state": ResearchNode.State.UNLOCKED if known else ResearchNode.State.LOCKED,
			"progress": 1.0 if known else 0.0, "level": 1 if known else 0}
	var mm_id := "megastructure_materials"
	var seh_id := "stellar_energy_harvesting"
	# A stale AVAILABLE.
	var a_nodes: Dictionary = base_nodes.duplicate(true)
	a_nodes[mm_id]["state"] = ResearchNode.State.AVAILABLE
	rt.load_tree(load("res://ResearchTreeData.gd").build())
	rt.load_state({"nodes": a_nodes, "research_queue": [], "active_research": "", "resources": {}})
	check(rt.get_research_node(mm_id).state == ResearchNode.State.LOCKED,
		"a node AVAILABLE in the file without its prerequisite loads LOCKED")
	check(rt.get_research_node(seh_id).state == ResearchNode.State.AVAILABLE,
		"and the prerequisite it waits on is AVAILABLE")
	check(_misderived(rt).is_empty(), "nothing else disagrees: %s" % str(_misderived(rt)))
	# Running without it, nothing planned.
	var b_nodes: Dictionary = base_nodes.duplicate(true)
	b_nodes[mm_id]["state"] = ResearchNode.State.RESEARCHING
	b_nodes[mm_id]["progress"] = 0.6
	rt.load_tree(load("res://ResearchTreeData.gd").build())
	rt.load_state({"nodes": b_nodes, "research_queue": [], "active_research": mm_id, "resources": {}})
	check(rt.active_research == null, "a first pass running without its prerequisite is stopped")
	check(rt.get_research_node(mm_id).state == ResearchNode.State.LOCKED
		and not rt.research_queue.has(mm_id),
		"and, with nothing it needs planned, dropped: %s, queue %s" % [
			str(rt.get_research_node(mm_id)), str(rt.research_queue)])
	# Running without it, with it queued.
	rt.load_tree(load("res://ResearchTreeData.gd").build())
	rt.load_state({"nodes": b_nodes, "research_queue": [seh_id], "active_research": mm_id, "resources": {}})
	check(rt.active_research != null and rt.active_research.id == seh_id,
		"with the prerequisite queued, the prerequisite begins: %s" % str(rt.active_research))
	check(rt.research_queue == [mm_id], "and the stopped job waits behind it: %s" % str(rt.research_queue))

	for p: String in [ALPHA, BETA, BROKEN, OLD, TILES, AUTO]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("FAILS: %d" % fails)
	quit()
