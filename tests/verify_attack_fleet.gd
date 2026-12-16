extends SceneTree
## An attack fleet takes a system for a government allied to us, without destroying it.
##
## ── What was asked ──
##
## "add an attack fleet weapon, that aligns the star toward your faction, without destroying the
## entire system."  Every other weapon removes the civilisation it reaches.  A fleet of crafted
## warships fights the system's lasers instead and, if it gets through, the system breaks from its
## government and is given one of its own people, allied to us: on the map it is Allied.
##
## ── What is checked ──
##
## GATED. Before Interstellar Mission Design there is no fleet: the chooser's row says research and
## a launch is refused.  After it the Warship recipe is open.
## THE LAUNCH. A fleet of three spends three warships and three warships' launch energy, and flies
## as three rounds of kind "fleet", drawn on the map as one track of three.  It is refused at an
## ally, at a cluster and at a colony of ours.
## TAKEN. At a peaceful system with no lasers it arrives and takes it: the civilisation is still
## there, under a new government of the same species — peaceful, named so, marked as installed by
## us in place of the old one — allied with us, detected, its alignment confirmed, its
## infrastructure seen as it is, its development set back as a conquered system's is, and shown as
## Allied on the map.  The old government keeps its other system, and nothing is freed for
## colonising.
## DEFENDED. Against L lasers it takes more than 1 + 2L warships: exactly 1 + 2L are lost, the
## system stays with its government and is at war with us; one more takes it.  The dialog says how
## many it takes from what is seen there.
## WITH A STRIKE. A fleet landing the same year as our own missile finds nobody to take.
## STANDS DOWN. A fleet reaching a system that allied with us while it flew changes nothing.
## THE CHOOSER. With research and stock the row opens a counted dialog for warships with its own
## default, and confirming it launches the fleet.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Free stars between 4 and `hi` ly out: no civilisation, colony or cluster.
func _free_stars(g: Node, sm, hi: float, n: int) -> Array:
	var out: Array = []
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g._col_star_set.has(nm) or g.is_cluster(nm) \
				or g.star_polity.has(nm) or bool(s.get("civ", false)):
			continue
		var d: float = g._star_distance_ly(nm)
		if d > 4.0 and d < hi:
			out.append(nm)
		if out.size() >= n:
			break
	return out

func _fleets_at(g: Node, star: String) -> int:
	var n: int = 0
	for a: Dictionary in g.interstellar_attacks:
		if str(a.get("target", "")) == star and str(a.get("kind", "")) == "fleet":
			n += 1
	return n

## Bring every round in flight home: the year moves past the last arrival and they land.
func _land(g: Node) -> void:
	var last: float = float(g.year)
	for a: Dictionary in g.interstellar_attacks:
		last = maxf(last, float(a.get("end_year", last)))
	g.year = int(ceil(last)) + 1
	g._check_interstellar_attacks()

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	var SM = load("res://StarMapPanel.gd")
	var sm = g.sidebar.star_map
	g.sidebar.show_star_map()
	ss.paused = true
	for _i in range(6): await process_frame
	var stars: Array = _free_stars(g, SM, 60.0, 8)
	check(stars.size() >= 8, "there are free stars nearby: %d" % stars.size())
	if stars.size() < 8:
		print("FAILS: %d" % fails); quit(); return
	# P: a peaceful system of government pP, which also holds Q.  U: a guarded system with
	# lasers, of pU.  M: struck the same year.  A: allies with us mid-flight.  F: a free star.
	var P: String = str(stars[0])
	var Q: String = str(stars[1])
	var U: String = str(stars[2])
	var M: String = str(stars[3])
	var A: String = str(stars[4])
	var year0: int = int(g.year)
	var fac := func(id: String, temper: String) -> Dictionary:
		return {"id": id, "name": "The %s Concord" % id, "alignment": temper, "race_id": "race_t_%s" % id,
			"race_name": "Vashi%s" % id}
	g.star_factions = {P: "peaceful", Q: "peaceful", U: "guarded", M: "neutral", A: "peaceful"}
	g.star_polity = {P: "pP", Q: "pP", U: "pU", M: "pM", A: "pA"}
	g._factions = {"pP": fac.call("pP", "peaceful"), "pU": fac.call("pU", "guarded"),
		"pM": fac.call("pM", "neutral"), "pA": fac.call("pA", "peaceful")}
	var lasers_u: int = 3
	for st: String in g.star_factions:
		g._alien_since[st] = float(year0) - 1.0e6
		g._detected_aliens[st] = true
		g._faction_known[str(g.star_polity[st])] = {"since": float(year0), "aligned": false}
	# U's lasers, exactly: a guarded system fields one per ALIEN_LASER_YEARS of age.
	g._alien_since[U] = float(year0) - (float(lasers_u) + 0.5) * float(g.ALIEN_LASER_YEARS)
	check(int(g._alien_infra_at(U, float(year0))["lasers"]) == lasers_u,
		"U fields %d lasers" % int(g._alien_infra_at(U, float(year0))["lasers"]))
	g._diplo_status = {}
	g._known_alignments = {}
	g._infra_probed = {}
	g.interstellar_attacks.clear()
	g.incoming_attacks.clear()
	rt.resources["energy"] = 1.0e40
	var inv: Dictionary = g._planet_inv(g.HOME_WORLD)
	inv["Warship"] = 100.0

	# ── Gated ──
	check(not g._has_attack_fleets(), "no fleets before Interstellar Mission Design")
	g.refresh_star_map()
	check(sm.focus_star(P), "P can be focused")
	check(sm._fleet_btn.disabled and sm._fleet_btn.text.contains("research"),
		"the chooser's row says research: '%s'" % sm._fleet_btn.text)
	g._on_fleet_requested(P, 10.0, 10.0, 3)
	check(_fleets_at(g, P) == 0 and float(inv["Warship"]) == 100.0, "and a launch is refused")
	var recipe: Dictionary = {}
	for r: Dictionary in RecipeData.RECIPES:
		if (r.get("outputs", {}) as Dictionary).has("Warship"):
			recipe = r
	check(str(recipe.get("requires", "")) == "post_relativistic_mission_design",
		"the Warship recipe needs Interstellar Mission Design: %s" % str(recipe.get("requires", "none")))
	check(not RecipeData.available({}).has(recipe) and RecipeData.available({"post_relativistic_mission_design": true}).has(recipe),
		"and is open once it is researched")
	rt.force_unlock("post_relativistic_mission_design")
	check(g._has_attack_fleets(), "research opens them")

	# ── The launch ──
	var e0: float = float(rt.resources["energy"])
	var dist: float = g._star_distance_ly(P)
	var plan: Dictionary = SM.plan_flight(dist, 10.0, 10.0)
	g._on_fleet_requested(P, 10.0, 10.0, 3)
	check(_fleets_at(g, P) == 3, "a fleet of three is three rounds of kind fleet: %d" % _fleets_at(g, P))
	check(float(inv["Warship"]) == 97.0, "spending three warships: %s left" % str(inv["Warship"]))
	var spent: float = e0 - float(rt.resources["energy"])
	var want: float = 3.0 * float(plan["energy"]) * SM.FLEET_MASS_FRAC
	check(absf(spent - want) <= want * 1.0e-6 + e0 * 1.0e-12,
		"and three warships' launch energy: %s against %s" % [str(spent), str(want)])
	check(absf(float(g.interstellar_attacks[0]["end_year"]) - float(g.year) - float(plan["years"])) < 1.0e-6,
		"flying the colony ship's flight plan")
	g.refresh_star_map()
	var track: Dictionary = {}
	for t: Dictionary in sm._attacks:
		if str(t.get("kind", "")) == "fleet":
			track = t
	check(not track.is_empty() and int(track.get("count", 0)) == 3 and str(track["target"]) == P,
		"drawn as one track of three: %s" % str(track))
	g._diplo_status[A] = "allied"
	g._on_fleet_requested(A, 10.0, 10.0, 2)
	check(_fleets_at(g, A) == 0, "refused at an ally")
	g._diplo_status.erase(A)
	var home_star: String = ""
	for cs: String in g._col_star_set:
		home_star = cs
	if home_star != "":
		g._on_fleet_requested(home_star, 10.0, 10.0, 2)
		check(_fleets_at(g, home_star) == 0, "refused at a colony of ours")
	var cluster: String = ""
	for s: Dictionary in SM.all_stars():
		if g.is_cluster(str(s["name"])):
			cluster = str(s["name"])
			break
	if cluster != "":
		g._on_fleet_requested(cluster, 10.0, 10.0, 2)
		check(_fleets_at(g, cluster) == 0, "refused at a cluster")
	check(float(inv["Warship"]) == 97.0, "and nothing spent on a refusal: %s" % str(inv["Warship"]))

	# ── Taken ──
	var since_p: float = float(g._alien_since[P])
	_land(g)
	check(g.star_factions.has(P), "P is still inhabited: nothing was destroyed")
	var cid: String = str(g.star_polity.get(P, ""))
	var client: Dictionary = g._factions.get(cid, {})
	check(cid != "pP" and not client.is_empty(), "under a new government: '%s'" % cid)
	check(bool(client.get("client", false)) and str(client.get("parent_name", "")) == "The pP Concord"
		and str(client.get("parent_id", "")) == "pP",
		"installed by us in place of the old one: %s" % str(client))
	check(str(client.get("race_id", "")) == "race_t_pP" and str(client.get("race_name", "")) == "VashipP",
		"of the same species")
	check(str(client.get("alignment", "")) == "peaceful" and str(g.star_factions[P]) == "peaceful"
		and Polities.name_matches_alignment(client),
		"peaceful, and named so: '%s'" % str(client.get("name", "")))
	check(str(client.get("attitude", "")) == "friendly", "and friendly to us")
	check(str(g._diplo_status.get(P, "")) == "allied", "allied with us")
	check(g._detected_aliens.has(P) and g._known_alignments.has(P) and g._infra_probed.has(P),
		"detected, its alignment confirmed and what is there seen as it is")
	check(g._faction_known.has(cid), "the new government is known")
	check(absf(float(g._alien_since[P]) - minf(float(g.year), since_p + float(g.ALIEN_CONQUEST_SETBACK_YEARS))) < 1.0,
		"its development set back as a conquered system's: %s" % str(g._alien_since[P]))
	var shown: Dictionary = g._displayed_factions()
	check(SM.star_class(false, str(shown.get(P, ""))) == SM.STAR_CLASS_ALLIED,
		"the map's Alignment view shows it Allied: '%s'" % str(shown.get(P, "")))
	check(str(g.star_polity.get(Q, "")) == "pP" and str(g.star_factions.get(Q, "")) == "peaceful",
		"the old government keeps its other system")
	check(not g._vn_freed.has(P), "and P is not freed for colonising")
	check(float(inv["Warship"]) == 97.0, "the fleet stays as its garrison: no warships come back")
	var detail: Variant = g.faction_report(cid, false).get("detail")
	check(detail is Dictionary and bool((detail as Dictionary).get("client", false))
		and str((detail as Dictionary).get("parent", "")) == "The pP Concord",
		"the Factions tab says it was installed by us in place of the old one")

	# ── Defended ──
	var need: int = int(SM.fleet_defence(lasers_u))
	check(need == 1 + 2 * lasers_u, "against %d lasers it takes more than %d" % [lasers_u, need])
	g._on_fleet_requested(U, 10.0, 10.0, need)
	_land(g)
	check(str(g.star_polity.get(U, "")) == "pU" and g.star_factions.has(U),
		"%d warships are beaten off: U stays with its government" % need)
	check(str(g._diplo_status.get(U, "")) == "war", "and is at war with us")
	check(g._known_alignments.has(U), "the battle showed what it is")
	var left: float = float(inv["Warship"])
	g._on_fleet_requested(U, 10.0, 10.0, need + 1)
	check(float(inv["Warship"]) == left - float(need + 1), "a fleet of %d leaves" % (need + 1))
	_land(g)
	var ucid: String = str(g.star_polity.get(U, ""))
	check(ucid != "pU" and bool((g._factions.get(ucid, {}) as Dictionary).get("client", false))
		and str(g._diplo_status.get(U, "")) == "allied",
		"one more takes it, at war or not: '%s', %s" % [ucid, str(g._diplo_status.get(U, ""))])
	# The dialog's word on it, from what is seen there.
	var seen := {"lasers": lasers_u, "probed": true, "detail": 1.0}
	check(SM.fleet_odds_text(seen, need).contains("too small"),
		"the dialog says %d is too small: '%s'" % [need, SM.fleet_odds_text(seen, need)])
	check(SM.fleet_odds_text(seen, need + 1).contains("This fleet is enough"),
		"and that %d does: '%s'" % [need + 1, SM.fleet_odds_text(seen, need + 1)])
	check(SM.fleet_odds_text({"lasers": 0, "probed": false, "detail": 0.0}, 5).contains("not resolved"),
		"and says so when the lasers are not resolved")

	# ── With a strike ──
	inv["Missile"] = 10.0
	rt.force_unlock("relativistic_navigation")
	g._on_fleet_requested(M, 10.0, 10.0, 4)
	g._on_missile_requested(M, 10.0, 10.0, 1)
	# Both land the same year: the fleet's flight is the missile's, the same plan.
	for a: Dictionary in g.interstellar_attacks:
		a["end_year"] = float(g.year) + 5.0
	var clients_before: int = 0
	for fid: String in g._factions:
		if bool((g._factions[fid] as Dictionary).get("client", false)):
			clients_before += 1
	_land(g)
	var clients_after: int = 0
	for fid: String in g._factions:
		if bool((g._factions[fid] as Dictionary).get("client", false)):
			clients_after += 1
	check(not g.star_factions.has(M) and clients_after == clients_before,
		"landing with our own missile, the fleet finds nobody to take")

	# ── Stands down ──
	g._on_fleet_requested(A, 10.0, 10.0, 3)
	check(_fleets_at(g, A) == 3, "a fleet leaves for A")
	g._diplo_status[A] = "allied"
	_land(g)
	check(str(g.star_polity.get(A, "")) == "pA" and str(g._diplo_status.get(A, "")) == "allied",
		"A allied with us while it flew: it stands down, and A stays as it was")

	# ── The chooser ──
	g._diplo_status.erase(A)
	g.set_weapon_default("Warship", 4)
	check(g.weapon_default("Warship") == 4, "the warship default is kept: %d" % g.weapon_default("Warship"))
	g._infra_probed[Q] = true          # what is there is known: none of the peaceful have lasers
	g.refresh_star_map()
	check(sm.focus_star(Q), "Q can be focused")
	sm._fire_btn.pressed.emit()
	check(sm._weapon_picker.visible and not sm._fleet_btn.disabled
		and sm._fleet_btn.text.contains("%d in stock" % int(inv["Warship"])) and sm._fleet_btn.text.contains("4 by default"),
		"the chooser offers the fleet with its stock and default: '%s'" % sm._fleet_btn.text)
	sm._fleet_btn.pressed.emit()
	check(sm._action_dialog.visible and sm._dlg_kind == "fleet" and sm._dlg_count_row.visible
		and sm._dlg_default_row.visible and int(sm._dlg_count.value) == 4,
		"it opens a counted dialog for warships at the default: %s, %d" % [sm._dlg_kind, int(sm._dlg_count.value)])
	check(sm._dlg_title.text.contains("attack fleet") and sm._dlg_info.text.contains("0 lasers there: it takes more than 1 warship. This fleet is enough."),
		"titled for the fleet, and saying what it takes there: '%s' / '%s'" % [sm._dlg_title.text, sm._dlg_info.text])
	var w0: float = float(inv["Warship"])
	sm._on_dialog_confirm()
	check(_fleets_at(g, Q) == 4 and float(inv["Warship"]) == w0 - 4.0,
		"confirming launches the fleet: %d in flight" % _fleets_at(g, Q))
	g._diplo_status[Q] = "allied"
	g.refresh_star_map()
	sm.focus_star(Q)
	check(sm._fleet_btn.disabled and sm._fleet_btn.text.contains("already allied"),
		"at an ally the row is shut and says why: '%s'" % sm._fleet_btn.text)

	print("FAILS: %d" % fails)
	quit()
