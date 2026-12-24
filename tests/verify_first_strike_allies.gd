extends SceneTree

## A first-strike doctrine spares every system of an allied government.
##
## The standing is recorded at the star the alliance was made with, and the doctrine asked only
## that star.  Dark Forest fired on the ally's second system, and set it to war with us.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _targets(g: Node) -> Array:
	var out: Array = []
	for a: Dictionary in g.interstellar_attacks:
		out.append(str(a.get("target", "")))
	return out

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45):
		await process_frame
	var g: Node = current_scene
	g.set_process(false)
	var rt: Node = root.get_node("ResearchTree")
	rt.force_unlock("relativistic_navigation")
	g.sidebar.show_star_map()
	for _i in range(6):
		await process_frame

	var stars: Array = []
	for s: Dictionary in g.sidebar.star_map.all_stars():
		var nm: String = str(s["name"])
		if g._col_star_set.has(nm) or g.is_cluster(nm) or g._star_distance_ly(nm) < 20.0:
			continue
		stars.append(nm)
		if stars.size() == 5:
			break
	check(stars.size() == 5, "five stars to stage it at")
	var ally: String = stars[0]        # where the alliance is recorded
	var ally2: String = stars[1]       # the same government's second system
	var other: String = stars[2]       # another government's
	var loner: String = stars[3]       # no government on record, and not allied
	var loner_ally: String = stars[4]  # no government on record, allied itself

	for doctrine: String in ["dark_forest", "preemption"]:
		# Under Pre-emption only a hostile government is a target, so there both are hostile ones.
		var att: String = "friendly" if doctrine == "dark_forest" else "hostile"
		g.star_factions = {ally: "aggressive", ally2: "aggressive", other: "aggressive",
			loner: "aggressive", loner_ally: "aggressive"}
		g.star_polity = {ally: "pA", ally2: "pA", other: "pB"}
		g._factions = {}
		for pid: String in ["pA", "pB"]:
			g._factions[pid] = {"id": pid, "name": pid, "alignment": "aggressive",
				"attitude": att, "race_id": "r", "race_name": "V"}
		g._detected_aliens = {ally: true, ally2: true, other: true, loner: true, loner_ally: true}
		g._diplo_status = {ally: "allied", loner_ally: "allied"}
		g._grudges = {}
		g.interstellar_attacks = []
		g.contact_doctrine = doctrine
		g.planet_buildings["earth"].append("Missile Silo")
		g._add_stockpile("Missile", 100.0, "earth")
		rt.resources["energy"] = 1.0e40

		g._apply_doctrine()
		var hit: Array = _targets(g)
		check(not hit.has(ally), "%s spares the allied system" % doctrine)
		check(not hit.has(ally2), "%s spares the ally's second system" % doctrine)
		check(not hit.has(loner_ally), "%s spares an ally with no government on record" % doctrine)
		check(str(g._diplo_status.get(ally2, "")) != "war",
			"%s starts no war with the ally's second system" % doctrine)
		check(hit.has(other), "%s still fires on another government" % doctrine)
		check(hit.has(loner), "%s still fires on a system with no government on record" % doctrine)

		# The alliance over, its systems are targets like any other.
		g._diplo_status = {}
		g.interstellar_attacks = []
		g._apply_doctrine()
		hit = _targets(g)
		check(hit.has(ally) and hit.has(ally2), "%s fires on both once the alliance is over" % doctrine)

	print("FAILS: ", fails)
	quit(1 if fails else 0)
