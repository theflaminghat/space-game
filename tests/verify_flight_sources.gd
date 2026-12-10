extends SceneTree
## Nothing leaves the Sun that the player did not send, and what the doctrine sends says so.
##
## ── What was reported ──
##
## "In the endgame a lot of vn probes and weapons coming from the sun that I didn't authorize."
## Two things, neither of them a launch from Sol:
##
## THE PROBES were the swarm, replicating at colonies on the frontier.  Each flight knew which
## colony it left, but the map can place only the stars it resolves around Sol and the clusters
## in its patch — a colony hundreds of light-years out is neither — so the track fell back to
## Sol's position, and every probe sent from out there to the clusters beyond it was drawn
## coming out of the Sun.
## THE WEAPONS were the contact doctrine.  Tit for Tat, the default, answers every strike with a
## salvo of its own, and Pre-emption and Dark Forest open fire on what they find.  Those salvos
## were announced exactly as one the player fired.
##
## ── What is checked ──
##
## THE SOURCE. A probe launched at a colony records where that colony is, a probe launched from
## home records nothing, and the map draws each from there: Sol for home, the colony's own star
## where the map resolves it, the recorded position where it does not, and nowhere — not Sol —
## for a flight with neither.  A flight from a save before the position was recorded has it
## looked up once and kept.  It survives a save, and a real draw pass with such a flight runs.
## THE ORDER. A salvo the player fires is announced as before; one the doctrine fires is
## announced as the doctrine's, naming it, the system and why, under both kinds of doctrine
## shot.  Appeasement fires nothing, and a refused launch announces nothing.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Announcements posted since `from`, as [title, desc].
func _cards_since(g: Node, from: int) -> Array:
	var out: Array = []
	var notes: Array = g._pending_event_notifications
	for i in range(from, notes.size()):
		out.append([str(notes[i].get("title", "")), str(notes[i].get("desc", ""))])
	return out

func _free_stars(g: Node, sm, hi: float, n: int) -> Array:
	var out: Array = []
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g._col_star_set.has(nm) or g.is_cluster(nm) \
				or g.star_polity.has(nm) or bool(s.get("civ", false)):
			continue
		var d: float = g._star_distance_ly(nm)
		if d > 3.0 and d < hi:
			out.append(nm)
		if out.size() >= n:
			break
	return out

func _run() -> void:
	seed(20261210)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var SM = load("res://StarMapPanel.gd")
	var SC = load("res://star_chunks.gd")
	var sm = g.sidebar.star_map
	g.sidebar.hide_all()
	sm.show()
	for _i in range(4): await process_frame
	rt.force_unlock("relativistic_navigation")
	rt.force_unlock("self_replicating_industry")
	rt.resources["energy"] = 1.0e30
	g.interstellar_missions.clear()
	g.interstellar_attacks.clear()

	# A colony far out on the frontier: a generated star the map does not resolve from home.
	var far: String = ""
	var far_pos := Vector3.ZERO
	for s: Dictionary in SC.stars_near(Vector3(900, 0, 0), 150.0, g.galaxy_seed, float(g.year)):
		var p: Vector3 = s["pos"]
		if not SM.in_sol_cell(p, p.length()):
			far = str(s["name"])
			far_pos = p
			break
	var probe: Array = []
	check(far != "" and not sm._target_pos(far, probe),
		"a frontier star the map cannot place: '%s'" % far)
	check(g._star_pos(far).distance_to(far_pos) < 0.01, "though the game can")
	# A cluster the map can place, which is where such a colony's probes go.
	var clu: String = ""
	for c: Dictionary in SM.star_clusters():
		if str(c["name"]) != "Sol Cluster" and (c["pos"] as Vector3).length() > 300.0:
			clu = str(c["name"])
			break
	check(clu != "" and sm._target_pos(clu, probe), "a cluster the map can place: '%s'" % clu)
	var home: Array = _free_stars(g, sm, 40.0, 3)
	check(home.size() == 3, "three free stars near home: %s" % str(home))

	# ── The source recorded at launch ──
	check(g._vn_launch(clu, far_pos, {"mission": "colonize"}, far, {}), "a probe leaves the frontier colony")
	var fm: Dictionary = g.interstellar_missions.back()
	var op: Array = fm.get("origin_pos", [])
	check(str(fm.get("origin", "")) == far and op.size() == 3
			and Vector3(op[0], op[1], op[2]).distance_to(far_pos) < 0.01,
		"it records the colony and where it is: %s %s" % [str(fm.get("origin")), str(op)])
	check(g._vn_launch(str(home[0]), Vector3.ZERO, {"mission": "colonize"}, "", {}), "a probe leaves home")
	var hm: Dictionary = g.interstellar_missions.back()
	check(str(hm.get("origin", "x")) == "" and (hm.get("origin_pos", [0]) as Array).is_empty(),
		"and records neither: %s" % str(hm.get("origin_pos")))
	# The swarm's own replication goes through the same door.
	var before: int = g.interstellar_missions.size()
	g._vn_replicate(far, {"mission": "colonize"}, {})
	var reps: int = 0
	var reps_right: int = 0
	for i in range(before, g.interstellar_missions.size()):
		var m: Dictionary = g.interstellar_missions[i]
		reps += 1
		var rp: Array = m.get("origin_pos", [])
		if str(m.get("origin", "")) == far and rp.size() == 3 \
				and Vector3(rp[0], rp[1], rp[2]).distance_to(far_pos) < 0.01:
			reps_right += 1
	check(reps > 0 and reps_right == reps, "replicated probes record it too: %d of %d" % [reps_right, reps])

	# ── Where the map draws each from ──
	g.refresh_star_map()
	var by_target: Dictionary = {}
	for m: Dictionary in sm._missions:
		by_target[str(m.get("target", ""))] = m
	check(by_target.has(clu) and by_target.has(str(home[0])), "both reach the map")
	var src: Dictionary = sm._mission_source(by_target.get(clu, {}))
	check(not src.has("sol") and src.has("pos") and (src["pos"] as Vector3).distance_to(far_pos) < 0.01,
		"the frontier probe is drawn from its colony, not the Sun: %s" % str(src))
	check(not bool(src.get("resolved", true)), "an endpoint the map does not resolve: no ship glyph from it")
	check(sm._mission_source(by_target.get(str(home[0]), {})).has("sol"), "the home probe from the Sun")
	# A colony the map DOES resolve is placed as the map places it.
	var near: String = str(home[1])
	var np: Array = []
	sm._target_pos(near, np)
	var ns: Dictionary = sm._mission_source({"origin": near, "origin_pos": [9e9, 9e9, 9e9]})
	check(ns.has("pos") and (ns["pos"] as Vector3).distance_to(np[0]) < 0.01,
		"a resolved colony is drawn where the map draws it: %s" % str(ns))
	check(sm._mission_source({"origin": "Nowhere At All"}).is_empty(),
		"a colony nothing can place is not drawn rather than drawn from the Sun")

	# ── A flight from before the position was recorded ──
	fm.erase("origin_pos")
	g.refresh_star_map()
	op = fm.get("origin_pos", [])
	check(op.size() == 3 and Vector3(op[0], op[1], op[2]).distance_to(far_pos) < 0.01,
		"an older flight has its colony looked up and kept: %s" % str(op))
	for m: Dictionary in sm._missions:
		if str(m.get("target", "")) == clu:
			src = sm._mission_source(m)
	check(not src.has("sol") and (src.get("pos", Vector3.ZERO) as Vector3).distance_to(far_pos) < 0.01,
		"and is drawn from there: %s" % str(src))
	var lost: Dictionary = {"target": str(home[2]), "vn": true, "origin": "Nowhere At All",
		"mission": "colonize", "start_year": float(g.year), "end_year": float(g.year) + 100.0}
	g.interstellar_missions.append(lost)
	g.refresh_star_map()
	check((lost.get("origin_pos", [0]) as Array).is_empty(), "one nothing can place keeps no position")

	# ── Saved with the run, and drawn ──
	var path := "user://saves/verify_flight_sources.json"
	check(g.save_game(path), "the run saves")
	check(g.load_game(path), "and loads")
	var kept: bool = false
	for m: Dictionary in g.interstellar_missions:
		if str(m.get("target", "")) == clu:
			var kp: Array = m.get("origin_pos", [])
			kept = kp.size() == 3 and Vector3(kp[0], kp[1], kp[2]).distance_to(far_pos) < 0.01
	check(kept, "the position survives the save")
	g.sidebar.hide_all()
	sm.show()
	sm._zoom = sm.FLIGHT_MIN_ZOOM * 2.0
	g.refresh_star_map()
	for m: Dictionary in sm._missions:
		if str(m.get("target", "")) == clu:
			src = sm._mission_source(m)
	check(not src.has("sol") and (src.get("pos", Vector3.ZERO) as Vector3).distance_to(far_pos) < 0.01,
		"and the map draws from it after loading: %s" % str(src))
	sm.queue_redraw()
	for _i in range(4): await process_frame
	check(true, "a draw pass with frontier and unplaceable origins runs")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	g.interstellar_missions.clear()

	# ── Whose order a salvo was ──
	g.interstellar_attacks.clear()
	if not g.compound_inventory.has("earth"):
		g.compound_inventory["earth"] = {}
	g.compound_inventory["earth"]["Missile"] = 20.0
	g.set_weapon_default("Missile", 2)
	var foe: String = str(home[0])
	var seen: String = str(home[1])
	var calm: String = str(home[2])
	g.star_factions[foe] = "aggressive"
	g.star_factions[seen] = "aggressive"
	g.star_factions[calm] = "peaceful"
	g._detected_aliens = {}
	# The player's own.
	var n0: int = g._pending_event_notifications.size()
	g._on_missile_requested(calm, g.VN_GAMMA, g.VN_ACCEL, 1)
	var cards: Array = _cards_since(g, n0)
	check(cards.size() == 1 and cards[0][0] == "Relativistic missiles launched"
			and not cards[0][1].contains("Standing orders"),
		"a salvo the player fires is announced as theirs: %s" % str(cards))
	g.interstellar_attacks.clear()
	# Tit for Tat answering.
	var tft: String = str(DoctrineData.get_doctrine("tit_for_tat")["name"])
	g.contact_doctrine = "tit_for_tat"
	g._grudges = {foe: 1}
	n0 = g._pending_event_notifications.size()
	g._apply_doctrine()
	cards = _cards_since(g, n0)
	check(g._attack_in_flight(foe), "Tit for Tat answers the strike")
	check(cards.size() == 1 and cards[0][0] == "Doctrine: missiles launched",
		"announced as the doctrine's: %s" % str(cards))
	if cards.size() == 1:
		var d: String = cards[0][1]
		check(d.contains(tft) and d.contains(foe) and d.contains("answers")
				and d.contains("Standing orders") and d.contains("Contact Doctrine")
				and d.contains("2 relativistic kinetic missiles"),
			"naming the doctrine, the system, why, where to change it and the salvo: %s" % d)
	g.interstellar_attacks.clear()
	g._grudges = {}
	# Pre-emption striking first.
	var pre: String = str(DoctrineData.get_doctrine("preemption")["name"])
	g.contact_doctrine = "preemption"
	g._detected_aliens = {seen: true}
	n0 = g._pending_event_notifications.size()
	g._apply_doctrine()
	cards = _cards_since(g, n0)
	check(g._attack_in_flight(seen), "Pre-emption fires on what it finds")
	check(cards.size() == 1 and cards[0][0] == "Doctrine: missiles launched"
			and cards[0][1].contains(pre) and cards[0][1].contains("fires first"),
		"announced as the doctrine's first strike: %s" % str(cards))
	g.interstellar_attacks.clear()
	# Appeasement: nothing at all.
	g.contact_doctrine = "appeasement"
	g._grudges = {foe: 1}
	n0 = g._pending_event_notifications.size()
	g._apply_doctrine()
	check(g.interstellar_attacks.is_empty() and _cards_since(g, n0).is_empty(),
		"Appeasement fires nothing and says nothing")
	# An empty magazine: the doctrine wants to, cannot, and claims nothing.
	g.contact_doctrine = "tit_for_tat"
	g._grudges = {foe: 1}
	g.compound_inventory["earth"]["Missile"] = 0.0
	n0 = g._pending_event_notifications.size()
	g._apply_doctrine()
	check(g.interstellar_attacks.is_empty() and _cards_since(g, n0).is_empty(),
		"a refused launch announces nothing")
	g._grudges = {}

	print("FAILS: %d" % fails)
	quit()
