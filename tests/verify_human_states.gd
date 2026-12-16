extends SceneTree
## A human settlement is shown for how it stands with us as soon as word of it reaches Sol.
##
## ── What was wrong ──
##
## A colony that declared independence was drawn as ours until the report crossed the gap, which
## is right, but once it landed the system dropped off the map or came back as Unknown, like an
## alien signature nobody had ever met.  It is made of our own people: the report that it has gone
## says in our languages what it has become.  The states it settles afterwards were the same.
##
## ── What is checked ──
##
## SECESSION. Before the word lands the colony is still believed ours and shown as no faction at
## all; once it lands, it is detected and shown friendly — a colony parts friendly, one with a
## peaceful government and one with an aggressive one alike — and the map carries that through
## set_star_factions.  Once at war with us it is shown hostile.  A seceded state destroyed before
## the word lands is not shown.
## OFFSHOOTS. A system a human state settles is shown with its attitude the moment it is
## detected, where an alien system detected the same way stays unknown.
## OLDER SAVES. _sync_human_intel puts back the alignment of a secession already heard and of a
## human system already detected.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Stars nobody holds, out to `hi` light-years.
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

## Found a colony at `star`, then have it declare for itself with temperament `align`.
func _secede_as(g: Node, star: String, align: String) -> String:
	g._colonize_star(star)
	g.world_pop[star] = 1.0e6
	g._secede_colony(star)
	var pid: String = str(g.star_polity.get(star, ""))
	if g._factions.has(pid):
		(g._factions[pid] as Dictionary)["alignment"] = align
	g.star_factions[star] = align
	return pid

func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var SM = load("res://StarMapPanel.gd")
	var sm = g.sidebar.star_map
	ss.paused = true
	var stars: Array = _free_stars(g, SM, 60.0, 6)
	check(stars.size() >= 6, "there are free stars nearby: %d" % stars.size())
	if stars.size() < 6:
		print("FAILS: %d" % fails); quit(); return

	# ── A secession is shown for what it is once the word lands ──
	var calm: String = str(stars[0])
	var angry: String = str(stars[1])
	var lost: String = str(stars[2])
	var pid_calm: String = _secede_as(g, calm, "peaceful")
	_secede_as(g, angry, "aggressive")
	_secede_as(g, lost, "aggressive")
	check(g._human_settlement(calm) and g._human_settlement(angry), "the seceders are human states")
	check(g.believed_colonies().has(calm) and g.believed_colonies().has(angry),
		"before the word lands they are still believed ours")
	var shown: Dictionary = g._displayed_factions()
	check(not shown.has(calm) and not shown.has(angry),
		"and shown as no faction: %s / %s" % [shown.get(calm, "-"), shown.get(angry, "-")])
	# The state at `lost` is destroyed before anyone at Sol hears it left.
	g.star_factions.erase(lost)
	var far: float = maxf(maxf(g._star_distance_ly(calm), g._star_distance_ly(angry)), g._star_distance_ly(lost))
	g.year += int(ceil(far)) + 2
	g._land_secession_news()
	check(not g.believed_colonies().has(calm) and not g.believed_colonies().has(angry),
		"once it lands they are not ours")
	shown = g._displayed_factions()
	check(str(shown.get(calm, "")) == "friendly", "the peaceful one is shown friendly: '%s'" % shown.get(calm, ""))
	check(str(shown.get(angry, "")) == "friendly",
		"and so is the aggressive one, which parted friendly all the same: '%s'" % shown.get(angry, ""))
	check(not g._hostile_systems().has(angry), "and does not fire on us")
	check(not shown.has(lost) and not g._detected_aliens.has(lost),
		"one destroyed before the word landed is not shown")
	check(bool((g._faction_known.get(pid_calm, {}) as Dictionary).get("aligned", false)),
		"its government's temperament is known too")
	# At war with us, it is shown hostile like anyone.
	g._diplo_status[angry] = "war"
	g.sidebar.show_star_map()
	g.refresh_star_map()
	check(str(sm._factions.get(calm, "")) == "friendly" and str(sm._factions.get(angry, "")) == "hostile",
		"and the map draws them so, the one at war hostile: '%s' / '%s'" % [
			sm._factions.get(calm, ""), sm._factions.get(angry, "")])

	# ── A human state's offshoot is shown with its temperament on detection; an alien is not ──
	var offshoot: String = str(stars[3])
	g._alien_since[offshoot] = float(g.year)
	g._attach_star_to_polity(offshoot, pid_calm)
	g._note_detected(offshoot, "test signature")
	check(str(g._displayed_factions().get(offshoot, "")) == "friendly",
		"a system the human state settled shows its attitude on detection: '%s'" % g._displayed_factions().get(offshoot, ""))
	var alien: String = str(stars[4])
	var alien_pid: String = ""
	var human: String = load("res://allegiance.gd").HUMAN_RACE
	for pid: String in g._factions:
		if str((g._factions[pid] as Dictionary).get("race_name", "")) != human:
			alien_pid = pid
			break
	check(alien_pid != "", "there is an alien government to compare with")
	if alien_pid != "":
		g._attach_star_to_polity(alien, alien_pid)
		g._note_detected(alien, "test signature")
		check(not g._human_settlement(alien), "the alien system is not human")
		check(str(g._displayed_factions().get(alien, "")) == "unknown",
			"and stays unknown on detection: '%s'" % g._displayed_factions().get(alien, ""))

	# ── An older save: heard, detected, but never aligned ──
	g._known_alignments.erase(calm)
	g._detected_aliens.erase(calm)
	g._known_alignments.erase(offshoot)
	check(not g._displayed_factions().has(calm), "the old save had lost the seceder")
	g._sync_human_intel()
	check(str(g._displayed_factions().get(calm, "")) == "friendly",
		"the sync puts the heard secession back: '%s'" % g._displayed_factions().get(calm, ""))
	check(str(g._displayed_factions().get(offshoot, "")) == "friendly",
		"and the detected offshoot's alignment: '%s'" % g._displayed_factions().get(offshoot, ""))
	if alien_pid != "":
		check(str(g._displayed_factions().get(alien, "")) == "unknown", "but not the alien's")

	print("FAILS: %d" % fails)
	quit()
