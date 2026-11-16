extends SceneTree

## A run begins from nothing of the last one, and a load comes back as the run that was saved —
## its sky, its orbits, its queues, its terms — and not as a mix of that and whatever the session
## still held.  As in verify_audit_saves.gd, every load here is a real scene change, because only
## the autoloads (SolarSystem, ResearchTree, GameSession) and StarMapPanel's statics carry state
## from one run into the next, and an in-process load hides what depends on their order.
##
## ── What was wrong ──
##
## NEIGHBOURS' CLOCKS. start_new_game seeded the neighbours before it reset the star, so each one's
## signal epoch was measured from the last run's drifted Sun.  After a 3 000 ly drift every
## neighbour's light was thousands of years from Sol instead of 0 to 800.
##
## DEAD HOLDINGS. Engulfment once left a world's roster, build queue and switched-on counts, and
## nothing at load cleared them: an old save's engulfed Mercury went on producing for ever.
##
## RETROFIT NAMES. _rename_saved_buildings renamed what a queued retrofit builds but not what it
## consumes, so completing an AI Research Hub II job left the renamed core standing beside its II.
##
## ORBITS. A planet's phase began at the 1945 epoch on every scene load and moved only by frames,
## so a reload put the planets at their 1 January 1945 angles whatever the date, and after fast
## mode they resumed from where they froze.  The launch-window cost reads those angles.
##
## DEAD EARTH. load_game's soft-lock guard and Earth population floor put a Biomass Burner and a
## hundred thousand people on an Earth that had been taken apart.
##
## VN QUEUES. _vn_pending and _vn_freed were not saved, so lineages waiting to launch and systems
## waiting for a colony were dropped by every load.
##
## CARRIERS. load_game respawned craft before setting SolarSystem.current_year, so after a
## deep-time run a reloaded carrier aimed at a Sun, and swarm lanes, sixteen times the size.
##
## NEWBORN STARS. set_galaxy_seed forgets which stars have formed and the load never re-admitted
## them: a colony at a newborn star had no position, and the first year tick reported every star
## formed before the save as new, waking the swarm at all of them.  The telescopes' reach was put
## back only when the star map was opened.
##
## TERMS. A load never put the run's setup choices back in GameSession, so a restart after it used
## whatever the setup screen last chose in this session.
##
## SANDBOX SLOT. The save dialog listed and accepted the sandbox slot, which the start menu
## rewrites every time it opens.
##
## DOCTRINE. A new run's Automation panel showed the first doctrine, not the one in force.
##
## MOON ANCHOR. With a moon selected, the pause snap looked the moon up as a planet, found
## nothing, and snapped to the bare year, moving the body the camera was on.
##
## ── What is asserted ──
##
## NEIGHBOURS' CLOCKS. A run begun after a 3 000 ly drift has every neighbour's epoch 0 to 800
## years before its light-time, measured from a Sol back at the origin.
##
## DEAD HOLDINGS. An old save's engulfed Mercury, with farms, data centres, a queued data centre
## and switched-on counts, loads with none of them.
##
## RETROFIT NAMES. The same save's AI Research Hub retrofit, completed after the load, consumes
## the Orbital Compute Core it grew out of.
##
## ORBITS. A save from 10 March 1990 loads with Earth where a 1945 Earth carried forward by its own
## mean motion would be.  After a spell in fast mode with the calendar moved on, slowing down puts
## Earth where the calendar says.
##
## DEAD EARTH. The old save's taken-apart Earth loads with no roster and no people.
##
## VN QUEUES. The unconsumed tail of _vn_pending and all of _vn_freed survive a load; an old save
## loads them empty.
##
## CARRIERS. A swarm carrier and a habitat carrier reloaded after a red-giant ending aim exactly
## where they do when the session's last year was the save's own.
##
## NEWBORN STARS. A year-5e8 save loads with a colony's newborn star in the catalogue; the next
## formation step adds nothing to _vn_freed; the observation range reaches past a colony at Deneb.
##
## TERMS. An Alone/Wary run loaded in a session whose setup last chose Crowded/Relentless restarts
## as Alone/Wary.  An old save restarts on the defaults.
##
## SANDBOX SLOT. The dialog does not list it, and saving there writes nothing and names nothing.
##
## DOCTRINE. A new run's dropdown shows the doctrine in force.
##
## MOON ANCHOR. Pausing above the blur speed with Luna selected anchors on Earth's frozen phase.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const NOW   := "user://saves/audit2_saves_now.json"
const OLD   := "user://saves/audit2_saves_old.json"
const DEEP  := "user://saves/audit2_saves_deep.json"
const TERMS := "user://saves/audit2_saves_terms.json"

## A fresh game scene, the way the start menu (with a path) or the setup screen (without) opens one.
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

func _read(path: String) -> Dictionary:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}

func _write(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()

func _strings(a: Array) -> Array:
	var out: Array = []
	for s in a:
		out.append(str(s))
	return out

## Distance from the Sun of where each restored craft is aimed, by launch id.
func _aims(g: Node) -> Dictionary:
	var sun: Node3D = g.get_node("WorldRoot/Planets/sun")
	var out: Dictionary = {}
	for id in (g._launch_satellites as Dictionary):
		var sat: Node = g._launch_satellites[id]
		if sat != null and is_instance_valid(sat):
			out[int(id)] = ((sat.swarm_target_pos as Vector3) - sun.global_position).length()
	return out

func _run() -> void:
	seed(20261116)
	var gs: Node = root.get_node("GameSession")
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	var SMP = load("res://StarMapPanel.gd")
	var Doc = load("res://doctrine.gd")
	gs.setup = {}
	gs.current_save_path = ""

	# ── NEIGHBOURS' CLOCKS: the last run left Sol 3 000 ly out ──
	ss.star_drift_ly = Vector3(3000.0, 0.0, 0.0)
	ss.star_drift_dist_ly = 3000.0
	var g1: Node = await _enter()
	check(ss.sol_position() == Vector3.ZERO, "a new run's Sol is at the origin: %s" % str(ss.sol_position()))
	check((g1.star_factions as Dictionary).size() > 0, "the run has neighbours")
	var bad: Array = []
	for nm: String in (g1.star_factions as Dictionary):
		var off: float = float(g1.year) - float(g1._alien_since[nm]) - g1._star_distance_ly(nm)
		if off < -1.0e-6 or off > 800.0 + 1.0e-6:
			bad.append("%s %.0f" % [nm, off])
	check(bad.is_empty(), "every neighbour's epoch is 0 to 800 years before its light-time: %s" % str(bad))

	# ── DOCTRINE: the dropdown shows the doctrine in force ──
	var dopt: OptionButton = g1.sidebar.automation_panel._doctrine_opt
	check(dopt != null and dopt.selected >= 0
		and str((Doc.DOCTRINES[dopt.selected] as Dictionary)["id"]) == str(g1.contact_doctrine),
		"a new run's doctrine dropdown shows %s: index %d" % [str(g1.contact_doctrine), dopt.selected])

	# ── The 1990 save: a date inside the year, craft in the air, the swarm's queues ──
	var earth1: Node3D = g1.get_node("WorldRoot/Planets/earth")
	g1.year = 1990
	g1.month = 2
	g1.day = 9                         # 10 March
	var y_now: float = g1.year_continuous()
	# Where a 1945 Earth is after that many days of its own mean motion — Planet.position_in_days,
	# which is the law the per-frame advance follows, not the snap.
	var want_local: Vector3 = (earth1.get_parent() as Node3D).to_local(
		earth1.position_in_days((y_now - 1945.0) * 365.25))
	g1.active_launches = [
		{"id": 901, "status": "active", "origin": "earth", "target": "sun", "payload": 1,
			"start_year": 1990, "start_month": 0, "start_day": 0,
			"end_year": 1990, "end_month": 8, "end_day": 0},
		{"id": 902, "status": "active", "origin": "earth", "target": "sun", "payload": 0,
			"structure": "Orbital Habitat",
			"start_year": 1990, "start_month": 0, "start_day": 0,
			"end_year": 1990, "end_month": 8, "end_day": 0},
	]
	g1._vn_pending.clear()
	for s: String in ["Sirius", "Vega", "Altair"]:
		g1._vn_pending.append(s)
	g1._vn_head = 1
	g1._vn_freed.clear()
	for s: String in ["Procyon", "Deneb"]:
		g1._vn_freed.append(s)
	check(g1.save_game(NOW), "the 1990 run saves")

	# ── The OLD save: written before dead worlds were cleared, renamed buildings, setup choices ──
	var od: Dictionary = _read(NOW)
	for k: String in ["vn_pending", "vn_freed", "setup_choices"]:
		od.erase(k)
	od["active_launches"] = []
	od["engulfed_planets"] = {"mercury": true}
	od["disassembled"] = {"earth": true}
	var pb: Dictionary = od["planet_buildings"]
	pb.erase("earth")
	pb["mercury"] = {"Solar Farm": 500, "Data Center": 50}
	pb["mars"] = {"AI Research Hub": 1, "Biomass Burner": 1}
	od["build_queue"] = {
		"mercury": [{"building": "Data Center", "work": 1.0e9, "progress": 0.0}],
		"mars": [{"building": "AI Research Hub II", "upgrade_from": "AI Research Hub",
			"work": 1.0e9, "progress": 0.0}],
	}
	od["active_buildings"] = {"mercury": {"Solar Farm": 500, "Data Center": 50}}
	od["colonized_planets"] = ["mars"]
	od["world_pop"] = {"mars": 1.0e9}
	_write(OLD, od)

	# ── The DEEP save: year 5e8, a colony at a newborn star and one at Deneb ──
	SMP.advance_star_formation(5.0e8)
	var newborn: String = ""
	var nb_d: float = INF
	for s: Dictionary in SMP.all_stars():
		if s.has("born") and float(s["born"]) <= 5.0e8:
			var d: float = (s["pos"] as Vector3).length()
			if d < nb_d:
				nb_d = d
				newborn = str(s["name"])
	check(newborn != "", "a star has formed by year 5e8")
	g1.year = 500_000_000
	g1.month = 0
	g1.day = 0
	g1.active_launches = []
	g1._vn_pending.clear()
	g1._vn_head = 0
	g1._vn_freed.clear()
	g1.colonized_stars = [newborn, "Deneb"]
	g1._resync_colonized_stars()
	g1._colony_year[newborn] = 400_000_000
	g1._colony_year["Deneb"] = 400_000_000
	check(g1.save_game(DEEP), "the year-5e8 run saves")

	# ── Load the 1990 save, the last run having been an ordinary one ──
	ss.current_year = 1990
	var gA: Node = await _enter(NOW)
	check(gA.year == 1990 and gA.month == 2 and gA.day == 9, "the 1990 save loaded")
	var earthA: Node3D = gA.get_node("WorldRoot/Planets/earth")
	check(earthA.position.distance_to(want_local) < 1.0e-3 * want_local.length(),
		"a load puts Earth at its 10 March 1990 place: %s, want %s" % [str(earthA.position), str(want_local)])
	var aims_a: Dictionary = _aims(gA)
	check(aims_a.has(901) and aims_a.has(902), "both carriers are back in the air: %s" % str(aims_a.keys()))
	# VN QUEUES
	check(_strings(gA._vn_pending) == ["Vega", "Altair"],
		"the unconsumed queue survives: %s" % str(_strings(gA._vn_pending)))
	check(_strings(gA._vn_freed) == ["Procyon", "Deneb"],
		"the freed systems survive: %s" % str(_strings(gA._vn_freed)))
	# MOON ANCHOR: above the blur speed, Luna selected, the pause snap holds Earth's phase.
	var lunar: String = ""
	for c: Node in earthA.get_children():
		if str(c.name).begins_with("earth_moon_"):
			lunar = str(c.name)
			break
	check(lunar != "", "Earth has a moon node")
	ss.seconds_per_day = ss.TIMESCALE_BASE / 1.0e4
	check(not ss.solar_system_active, "a 10k× clock blurs the orbits")
	gA.current_planet = lunar
	gA._prepare_snap_year()
	var anchor: float = earthA.compute_anchor_year()
	check(absf(anchor - float(gA.year)) > 0.05, "Earth's frozen phase is not the bare year's: %s" % str(anchor))
	check(is_equal_approx(float(ss.snap_year), anchor),
		"with %s selected the pause snaps to Earth's phase: %s, want %s" % [lunar, str(ss.snap_year), str(anchor)])
	# ORBITS, the way back: the calendar moves on while the orbits are blurred, then the run slows.
	var y_was: float = gA.year_continuous()
	gA.year = 1995
	gA.month = 6
	gA.day = 14
	var y_then: float = gA.year_continuous()
	var want_then: Vector3 = (earthA.get_parent() as Node3D).to_local(
		earthA.position_in_days((y_then - y_was) * 365.25))
	gA.set_speed_tier(0)
	check(ss.solar_system_active, "1× draws the orbits again")
	check(earthA.position.distance_to(want_then) < 1.0e-3 * want_then.length(),
		"slowing down puts Earth at the calendar's date: %s, want %s" % [str(earthA.position), str(want_then)])

	# ── CARRIERS: the same save after a red-giant ending ──
	ss.current_year = 7_589_000_000
	var gB: Node = await _enter(NOW)
	var aims_b: Dictionary = _aims(gB)
	for id: int in [901, 902]:
		var a: float = float(aims_a.get(id, -1.0))
		var b: float = float(aims_b.get(id, -2.0))
		check(a > 0.0 and absf(a - b) < 1.0e-4 * a,
			"carrier %d aims where it did after an ordinary run: %s vs %s" % [id, str(b), str(a)])
	gB.active_launches = []
	gB._clear_launch_craft()

	# ── The OLD save ──
	gs.setup = {"neighbours": 3}
	var gC: Node = await _enter(OLD)
	check(gC.year == 1990, "the old save loaded")
	check(not gC.game_over, "and the run goes on")
	# DEAD HOLDINGS
	check(not (gC.planet_buildings as Dictionary).has("mercury")
		and not (gC.build_queue as Dictionary).has("mercury")
		and not (gC.active_buildings as Dictionary).has("mercury"),
		"engulfed Mercury holds nothing: roster %s, queue %s, on %s" % [
			str((gC.planet_buildings as Dictionary).get("mercury", []).size()),
			str(gC.build_queue.get("mercury", [])), str(gC.active_buildings.get("mercury", {}))])
	# DEAD EARTH
	check(not (gC.planet_buildings as Dictionary).has("earth")
		or not (gC.planet_buildings["earth"] as Array).has("Biomass Burner"),
		"a taken-apart Earth gets no Biomass Burner: %s" % str(gC.planet_buildings.get("earth", [])))
	check(not (gC.world_pop as Dictionary).has("earth"),
		"and no people: %s" % str(gC.world_pop.get("earth", 0.0)))
	# RETROFIT NAMES
	var mq: Array = gC.build_queue.get("mars", [])
	check(mq.size() == 1, "Mars has its retrofit queued: %d" % mq.size())
	if mq.size() == 1:
		gC._complete_build("mars", mq[0])
		var roster: Array = gC.planet_buildings.get("mars", [])
		check(roster.count("Orbital Compute Core") == 0 and roster.count("Orbital Compute Core II") == 1,
			"the retrofit consumed what it grew out of: %d core, %d core II" % [
				roster.count("Orbital Compute Core"), roster.count("Orbital Compute Core II")])
	# VN QUEUES, and TERMS from an old save
	check(gC._vn_pending.is_empty() and gC._vn_freed.is_empty(), "an old save's queues load empty")
	check((gs.setup as Dictionary).is_empty(), "an old save restarts on the defaults: %s" % str(gs.setup))

	# ── NEWBORN STARS ──
	var gD: Node = await _enter(DEEP)
	check(gD.year == 500_000_000, "the year-5e8 save loaded")
	check(gD._star_distance_ly(newborn) > 0.0 and gD._star_pos(newborn) != Vector3.ZERO,
		"the colony's newborn star is in the catalogue: %s ly" % str(gD._star_distance_ly(newborn)))
	var deneb: float = gD._star_distance_ly("Deneb")
	check(deneb > 1000.0 and float(SMP.observation_range()) >= 2.0 * deneb - 1.0,
		"the telescopes' reach is back without opening the map: %s, Deneb %s" % [
			str(SMP.observation_range()), str(deneb)])
	rt.force_unlock("relativistic_navigation")
	rt.force_unlock("self_replicating_industry")
	var freed0: int = gD._vn_freed.size()
	gD._advance_star_formation()
	check(gD._vn_freed.size() == freed0,
		"the next formation step frees nothing that had already formed: %d -> %d" % [freed0, gD._vn_freed.size()])

	# ── SANDBOX SLOT ──
	var SB = load("res://sandbox_save.gd")
	var SD = load("res://save_dialog.gd")
	SB.write()
	var sb_text: String = FileAccess.get_file_as_string(SB.SAVE_PATH)
	check(not SD.existing_slots().has(SB.SLOT_NAME),
		"the dialog does not offer the sandbox: %s" % str(SD.existing_slots()))
	gs.current_save_path = ""
	gD._on_save_requested(SB.SLOT_NAME)
	gD._on_save_requested("Sandbox_1945")
	check(FileAccess.get_file_as_string(SB.SAVE_PATH) == sb_text, "saving to the sandbox slot writes nothing")
	check(not FileAccess.file_exists("user://saves/Sandbox_1945.json"), "nor under its name in other case")
	check(str(gs.current_save_path) == "", "and names nothing: '%s'" % str(gs.current_save_path))

	# ── TERMS: an Alone/Wary run, loaded where the setup last chose Crowded/Relentless ──
	gs.setup = {"neighbours": 0, "hostility": 0}
	var gE: Node = await _enter()
	check(gE.save_game(TERMS), "the Alone/Wary run saves")
	gs.setup = {"neighbours": 3, "hostility": 2}
	var gF: Node = await _enter(TERMS)
	check(int(gF.setup_neighbours_total) == 0, "the Alone run loaded")
	gF.year = 1950                     # played on a little, then ended
	gF._on_restart_requested()
	for _i in range(30):
		await process_frame
	var gG: Node = current_scene
	check(gG.year == 1945, "the restart is a new run: %d" % gG.year)
	check(int(gG.setup_neighbours_total) == 0 and is_equal_approx(float(gG.setup_hostility), 0.35),
		"and it is Alone and Wary: %d neighbours, hostility %s" % [
			int(gG.setup_neighbours_total), str(gG.setup_hostility)])

	gs.setup = {}
	gs.current_save_path = ""
	ss.reset_star()
	for p: String in [NOW, OLD, DEEP, TERMS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("FAILS: %d" % fails)
	quit()
