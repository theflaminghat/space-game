extends SceneTree

## Worlds that have gone stay gone, and what was aimed at them stops.
##
## ── What was wrong ──
##
## DEAD WORLDS. An engulfed planet lost its people and its colony status but kept its roster,
## so it went on producing.  Its moons were not engulfed at all, so a Luna colony outlived the
## Earth it orbits, people and buildings and all.  A disassembled
## world kept its build queue, which then raised a roster on nothing.  A dead world was still
## buildable, could still be flown to, and a Colony Ship or Supply Run already in the air landed
## there anyway: the first refounded the colony, the second left its cargo in a store nobody can
## reach.
##
## NEWS. A seceded colony leaves colonized_stars, which is all the allegiance tick walks, so the
## report of its secession never landed and the map listed it as ours for ever.
##
## DEFENCE RULE. _raise_strike_threat erased an auto-destroyed projectile from incoming_attacks
## while _check_incoming_attacks was walking that list and had already kept it: the next
## projectile was skipped and lost, and the destroyed one was put back to be shot and paid for
## again every tick.
##
## EARTH STRUCK. The run ended on a strike at Earth when people lived in solar orbit, because
## only colonized_planets was counted as somewhere else.  A struck in-system colony kept its
## roster and went on producing.
##
## DOCTRINE. An unforgiving doctrine went on firing at a system that no longer existed, and fired
## again while its last salvo was still in flight.  Tit for Tat settled a debt even when the
## launch was refused for want of energy.
##
## DEAD CIVILISATIONS. A system destroyed by our weapons kept its polity entry and could be
## "conquered" by a neighbour, which brought it back with the dead civilisation's arsenal.  A
## peaceful civilisation at war with us still accepted an alliance.
##
## LINEAGES. A VN colony that was destroyed or seceded kept sending probes.  Recon and relay
## lineages excluded only colonised and en-route stars, so they bounced between the stars they
## had already covered.
##
## CONSIGNMENTS. A shipment to one of our colonies that was lost meanwhile came back as "no
## civilisation remains", or for a seceded colony was negotiated as an alien trade.
##
## NAMES. Threat dialogs named a moon "Jupiter Moon 1".  ACHIEVEMENTS. pulling_up_ladder and
## deterrence were never granted.
##
## ── What is asserted ──
##
## DEAD WORLDS. Disassembly clears the build queue and construction raises nothing there; the
## world is not buildable, not offered, and a launch to it is refused.  A Colony Ship arriving
## founds nothing, and a Supply Run's hold comes back to its origin.  Engulfment clears the roster
## and the production record.  Engulfing Earth, through the yearly extinction check, takes Luna's
## colony, roster and people with it, and Luna is then neither buildable nor offered.
##
## NEWS. With no colony left on the roster, the allegiance tick lands the secession report.
##
## DEFENCE RULE. Two projectiles due together under a defend rule: the first is destroyed and
## charged once, the second lands, and nothing comes back on the next pass.
##
## EARTH STRUCK. A strike on Earth with half a billion people in solar orbit does not end the run.
## A struck in-system colony loses its roster and build queue.
##
## DOCTRINE. Grim Trigger spends nothing on a destroyed system and drops the grudge; against a live
## one it sends one salvo, not one per pass; the strike landing clears the grudge.  Tit for Tat
## keeps its grudge when the launch is refused.
##
## DEAD CIVILISATIONS. A destroyed system is never taken by a neighbour, and the strike clears what
## was known about it.  A peaceful system at war refuses an alliance.
##
## LINEAGES. A destroyed or seceded VN colony is no longer a seed and launches nothing from the
## queue.  A recon lineage does not target the stars already surveyed.
##
## CONSIGNMENTS. A consignment to a destroyed colony and to a seceded one each come back with the
## "Nothing left" report, and the goods returned.
##
## NAMES. The strike and impact dialogs name moons by their proper names.  ACHIEVEMENTS. Both are
## granted at their moments.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Any announcement queued since `from` with this title.
func _announced(g: Node, from: int, title: String) -> bool:
	var list: Array = g._pending_event_notifications
	for i in range(from, list.size()):
		if str((list[i] as Dictionary).get("title", "")) == title:
			return true
	return false

## Catalogued stars more than `min_ly` out, nearest first, that nobody lives at.
func _free_stars(g: Node, sm: Node, min_ly: float, n: int) -> Array:
	var out: Array = []
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g._col_star_set.has(nm) or g.is_cluster(nm):
			continue
		if g._star_distance_ly(nm) > min_ly:
			out.append(nm)
		if out.size() >= n:
			break
	return out

func _colonise_planet(g: Node, body: String) -> void:
	if not g.colonized_planets.has(body):
		g.colonized_planets.append(body)
	g.world_pop[body] = 1.0e6
	g.planet_buildings[body] = ["Mine", "Mine", "Colony Dome", "Nuclear Plant"]
	g.active_buildings[body] = {}
	g.build_queue[body] = [{"building": "Mine", "work": 0.001, "progress": 0.0}]
	g._mark_prod_dirty()

func _run() -> void:
	seed(20261114)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	var sm = g.sidebar.star_map
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	var inv: Dictionary = g._planet_inv("earth")
	for res in ["Steel", "Al", "Microchip", "Superconductor", "Rocket", "Propellant"]:
		inv[res] = 1.0e20
	var stars: Array = _free_stars(g, sm, 2.0, 40)
	check(stars.size() >= 12, "there are free stars to work with: %d" % stars.size())


	# ── Dead worlds: disassembly ──
	_colonise_planet(g, "mercury")
	g._finish_disassembly("mercury")
	check(not g.build_queue.has("mercury"), "a disassembled world's build queue goes with it")
	g._process_construction(1000.0)
	check(not g.planet_buildings.has("mercury"),
		"and construction raises nothing there: %s" % str(g.planet_buildings.get("mercury")))
	check(not g._is_body_buildable("mercury"), "it cannot be built on")
	var offered: bool = false
	for e: Array in g.launch_endpoints():
		if str(e[1]) == "mercury":
			offered = true
	check(not offered, "it is not offered as a launch endpoint")
	var in_catalogue: bool = false
	for e: Array in g.launch_endpoints(true):
		if str(e[1]) == "mercury":
			in_catalogue = true
	check(in_catalogue, "though the achievements' catalogue still holds it")
	var lbase := {"origin": "earth", "cargo": {}, "start_offset": 0, "duration": 300,
		"rockets": 4, "fuel_id": "Propellant", "fuel_amount": 50.0,
		"mission": "Survey", "arrival": "land"}
	var lp: Dictionary = lbase.duplicate()
	lp["target"] = "mercury"
	var n_launch: int = g.active_launches.size()
	g._on_launch_requested(lp)
	check(g.active_launches.size() == n_launch, "a launch to it is refused")
	var lp_ok: Dictionary = lbase.duplicate()
	lp_ok["target"] = "mars"
	g._on_launch_requested(lp_ok)
	check(g.active_launches.size() == n_launch + 1, "while the same launch to Mars goes")
	g.active_launches.clear()

	# Flights already in the air when it went.  A small stock, so a thousand grams shows.
	inv["Steel"] = 5000.0
	var steel_before: float = 5000.0
	g.active_launches = [
		{"id": 9001, "status": "active", "mission": "Colony Ship", "target": "mercury",
			"origin": "earth", "end_year": g.year, "end_month": g.month, "end_day": g.day},
		{"id": 9002, "status": "active", "mission": "Supply Run", "target": "mercury",
			"origin": "earth", "cargo": {"Steel": 1000.0},
			"end_year": g.year, "end_month": g.month, "end_day": g.day},
	]
	var notes0: int = g._pending_event_notifications.size()
	g._process_launch_arrivals()
	check(not g.colonized_planets.has("mercury"), "a Colony Ship arriving founds no colony")
	check(not g.planet_buildings.has("mercury"), "and brings no buildings to stand there")
	check(float(g.world_pop.get("mercury", 0.0)) == 0.0, "nor people")
	check(_announced(g, notes0, "No colony founded"), "and says so")
	check(absf(float(inv.get("Steel", 0.0)) - (steel_before + 1000.0)) < 1.0e-6,
		"a Supply Run's hold comes back to its origin: %s vs %s" % [
			str(inv.get("Steel", 0.0)), str(steel_before + 1000.0)])
	check(float(g._planet_inv("mercury").get("Steel", 0.0)) == 0.0,
		"not into the store of the world that is gone")
	check(_announced(g, notes0, "Supply run returned"), "and says where it went")


	# ── Dead worlds: engulfment ──
	_colonise_planet(g, "venus")
	g._recompute_production_cache()
	check(g._cached_planet_stats.has("venus"), "a Venus colony has a production record")
	g._destroy_engulfed_planets(0.75)
	check(not g.planet_buildings.has("venus"), "an engulfed world loses its roster")
	check(not g.active_buildings.has("venus") and not g.build_queue.has("venus"),
		"and what was switched on and queued there")
	g._recompute_production_cache()
	check(not g._cached_planet_stats.has("venus"),
		"so it produces nothing: %s" % str(g._cached_planet_stats.get("venus")))
	g._process_construction(1000.0)
	check(not g.planet_buildings.has("venus"), "and nothing is built there afterwards")


	# ── A seceded colony's news lands with nothing left on the roster ──
	var sec_star: String = str(stars[0])
	check(g.colonized_stars.is_empty(), "no colony stars to start with: %d" % g.colonized_stars.size())
	g._colonize_star(sec_star)
	g.world_pop[sec_star] = 1.0e6
	g.colony_loyalty[sec_star] = 0.0
	g._advance_allegiance(1.0)
	check(g._seceded.has(sec_star), "the colony declares for itself")
	check(g.colonized_stars.is_empty(), "leaving no colony on the roster")
	check(g.believed_colonies().has(sec_star), "while the map still believes it ours")
	g.year += int(ceil(g._star_distance_ly(sec_star))) + 1
	g._advance_allegiance(1.0)
	check(bool(g.colony_report(sec_star).get("gone", false)),
		"once the light has crossed, the report says it is gone: %s" % str(g.colony_report(sec_star)))
	check(not g.believed_colonies().has(sec_star), "and the map stops listing it")
	check(g.achievements_earned.has("harsh_mistress"), "harsh_mistress can be earned")


	# ── A defence rule shoots one projectile once, and the next one still lands ──
	if not g.planet_buildings.has("earth"):
		g.planet_buildings["earth"] = []
	var earth: Node = g.get_node("WorldRoot/Planets/earth")
	var laser_name: String = ""
	for spec: Dictionary in earth.INFRA_LANES:
		if str(spec["type"]).find("Laser") >= 0:
			laser_name = str(spec["type"])
	(g.planet_buildings["earth"] as Array).append(laser_name)
	g._mark_prod_dirty("earth")
	g._recompute_production_cache()
	check(g._has_orbital_laser(), "the array is standing")
	g._automation_rules = [{"id": 1, "type": "defend", "planet": "earth",
		"asteroids": true, "weapons": true, "enabled": true}]
	_colonise_planet(g, "mars")
	var shot: float = sm.laser_energy(0.0)
	rt.resources["energy"] = shot * 10.0
	var atk_a: Dictionary = {"source": "", "target": "earth", "kind": "missile",
		"start_year": float(g.year) - 1.0, "end_year": float(g.year)}
	var atk_b: Dictionary = {"source": "", "target": "mars", "kind": "missile",
		"start_year": float(g.year) - 1.0, "end_year": float(g.year)}
	g.incoming_attacks = [atk_a, atk_b]
	var earth_pop: float = float(g.world_pop.get("earth", 0.0))
	g._check_incoming_attacks()
	check(g._pending_threat.is_empty(), "the rule answers without raising a warning")
	check(not g.incoming_attacks.has(atk_a), "the destroyed projectile is not put back")
	check(not g.incoming_attacks.has(atk_b), "and the second is not lost in the walk")
	check(not g.colonized_planets.has("mars"), "it lands, on Mars")
	check(absf(float(rt.resources["energy"]) - shot * 9.0) < shot * 1.0e-6,
		"one shot is paid for: %s vs %s" % [str(rt.resources["energy"]), str(shot * 9.0)])
	g._check_incoming_attacks()
	check(absf(float(rt.resources["energy"]) - shot * 9.0) < shot * 1.0e-6,
		"and nothing is fired on the next pass: %s" % str(rt.resources["energy"]))
	check(float(g.world_pop.get("earth", 0.0)) >= earth_pop * 0.999, "Earth is untouched")
	# A struck in-system colony takes its roster with it.
	check(not g.planet_buildings.has("mars"), "the struck colony's roster is gone")
	check(not g.build_queue.has("mars"), "and its build queue")
	g._recompute_production_cache()
	check(not g._cached_planet_stats.has("mars"), "and it produces nothing")
	g._automation_rules = []
	rt.resources["energy"] = 1.0e30


	# ── A VN colony that is destroyed or secedes stops being a lineage ──
	var vn_dead: String = str(stars[1])
	var vn_gone: String = str(stars[2])
	for vs: String in [vn_dead, vn_gone]:
		g._colonize_star(vs)
		g.world_pop[vs] = 1.0e6
		g._vn_seeds[vs] = true
		g._vn_orders[vs] = {"mission": "colonize", "doctrine": "tit_for_tat"}
	g.incoming_attacks = [{"source": "", "target": vn_dead, "kind": "missile",
		"start_year": float(g.year) - 1.0, "end_year": float(g.year), "no_intercept": true}]
	g._check_incoming_attacks()
	check(not g._col_star_set.has(vn_dead), "the struck colony is gone")
	check(not g._vn_seeds.has(vn_dead) and not g._vn_orders.has(vn_dead),
		"and so is its lineage")
	g._secede_colony(vn_gone)
	check(not g._vn_seeds.has(vn_gone) and not g._vn_orders.has(vn_gone),
		"a seceded colony's lineage goes with it")
	g.interstellar_missions.clear()
	g._vn_pending.clear()
	g._vn_head = 0
	g._vn_pending.append(vn_dead)
	g._vn_pending.append(vn_gone)
	g._vn_work_queue()
	var from_dead: int = 0
	for m: Dictionary in g.interstellar_missions:
		if str(m.get("origin", "")) in [vn_dead, vn_gone]:
			from_dead += 1
	check(from_dead == 0, "a queued entry for either launches nothing: %d" % from_dead)


	# ── A recon lineage does not go back over surveyed stars ──
	var rstar: String = str(stars[3])
	var near: Array = g._nearest_uncolonised(g._star_pos(rstar), g.VN_REPLICATE_COUNT,
		g.vn_hop_limit_ly, true)
	var surveyed: Dictionary = {}
	for t in near:
		if not g.is_cluster(str(t)):
			g._infra_probed[str(t)] = true
			surveyed[str(t)] = true
	check(not surveyed.is_empty(), "the lineage has stars within reach to survey")
	g.interstellar_missions.clear()
	g._vn_replicate(rstar, {"mission": "recon", "doctrine": "tit_for_tat"}, {})
	var again: int = 0
	for m: Dictionary in g.interstellar_missions:
		if surveyed.has(str(m.get("target", ""))):
			again += 1
	check(again == 0, "no probe goes back to a surveyed star: %d of %d" % [
		again, g.interstellar_missions.size()])
	g.interstellar_missions.clear()


	# ── Doctrine against systems that are gone ──
	if not g.compound_inventory.has("earth"):
		g.compound_inventory["earth"] = {}
	g.compound_inventory["earth"]["Missile"] = 100.0
	g.interstellar_attacks.clear()
	g.contact_doctrine = "grim_trigger"
	g.set_weapon_default("Missile", 3)        # the salvo every doctrine strike sends
	var ghost: String = str(stars[4])        # nobody lives here
	g._grudges = {ghost: 1}
	for _p in range(3):
		g._apply_doctrine()
	check(float(g.compound_inventory["earth"]["Missile"]) == 100.0,
		"Grim Trigger spends nothing on a system that is gone: %s left" % str(g.compound_inventory["earth"]["Missile"]))
	check(not g._attack_in_flight(ghost), "and fires nothing at it")
	check(not g._grudges.has(ghost), "and drops the grudge")
	var live: String = str(stars[5])
	g.star_factions[live] = "aggressive"
	g._grudges = {live: 1}
	g._apply_doctrine()
	g._apply_doctrine()
	check(float(g.compound_inventory["earth"]["Missile"]) == 97.0,
		"against a live one it sends one default salvo of 3 while it is in flight, not one a pass: %s left" % str(g.compound_inventory["earth"]["Missile"]))
	for a: Dictionary in g.interstellar_attacks:
		a["end_year"] = float(g.year)
	g._check_interstellar_attacks()
	check(not g.star_factions.has(live), "the salvo destroys it")
	check(not g._grudges.has(live), "and the grudge goes with it")
	# Tit for Tat, refused for want of energy.
	g.contact_doctrine = "tit_for_tat"
	var owed_at: String = str(stars[6])
	g.star_factions[owed_at] = "aggressive"
	g._grudges = {owed_at: 1}
	rt.resources["energy"] = 0.0
	g._apply_doctrine()
	check(not g._attack_in_flight(owed_at), "with no energy nothing leaves")
	check(int(g._grudges.get(owed_at, 0)) == 1, "so the debt still stands: %s" % str(g._grudges))
	rt.resources["energy"] = 1.0e30
	g._grudges = {}
	g.star_factions.erase(owed_at)
	g.set_weapon_default("Missile", 1)


	# ── A destroyed civilisation stays dead ──
	var war_a: String = str(stars[7])
	var war_b: String = ""
	for i in range(8, stars.size()):
		if g._star_pos(war_a).distance_to(g._star_pos(str(stars[i]))) < g.ALIEN_WAR_REACH_LY * 0.5:
			war_b = str(stars[i])
			break
	check(war_b != "", "two systems within raiding range of each other")
	g._factions["verify_a"] = {"id": "verify_a", "name": "Verify Hegemony",
		"race_name": "Verifiers", "alignment": "aggressive"}
	g._factions["verify_b"] = {"id": "verify_b", "name": "Verify Compact",
		"race_name": "Checkers", "alignment": "peaceful"}
	var saved_polity: Dictionary = g.star_polity
	var saved_factions: Dictionary = g.star_factions
	g.star_polity = {war_a: "verify_a", war_b: "verify_b"}
	g.star_factions = {war_a: "aggressive", war_b: "peaceful"}
	g._alien_since[war_a] = float(g.year) - 1.0e6
	g._alien_since[war_b] = float(g.year) - 1.0e6
	g._alien_fired[war_b] = {"missiles": 3, "berserkers": 0}
	g._detected_aliens[war_b] = true
	g._known_alignments[war_b] = true
	g.interstellar_attacks = [{"target": war_b, "kind": "missile",
		"start_year": float(g.year) - 1.0, "end_year": float(g.year)}]
	g._check_interstellar_attacks()
	check(not g.star_factions.has(war_b), "the strike destroys the system")
	check(g.star_polity.has(war_b), "its polity record stays, so it is not regenerated")
	check(not g._alien_fired.has(war_b) and not g._detected_aliens.has(war_b) \
			and not g._known_alignments.has(war_b),
		"and what was known about who lived there is cleared")
	for _w in range(20):
		g._alien_wars(50000.0)
	check(not g.star_factions.has(war_b),
		"no neighbour takes the dead system: %s" % str(g.star_factions.get(war_b, "")))
	check(str(g.star_polity.get(war_b, "")) == "verify_b",
		"it still answers to nobody new: %s" % str(g.star_polity.get(war_b, "")))
	g.star_polity = saved_polity
	g.star_factions = saved_factions

	# A peaceful civilisation at war with us refuses an alliance.
	var peace: String = str(stars[8])
	g.star_factions[peace] = "peaceful"
	g._diplo_status[peace] = "war"
	g._resolve_message(peace, "ally")
	check(str(g._diplo_status.get(peace, "")) == "war",
		"a peaceful system at war will not ally: %s" % str(g._diplo_status.get(peace, "")))
	g.star_factions.erase(peace)
	g._diplo_status.erase(peace)


	# ── A consignment to a colony lost meanwhile comes back as one ──
	for variant: String in ["destroyed", "seceded"]:
		var cstar: String = str(stars[9] if variant == "destroyed" else stars[10])
		g._colonize_star(cstar)
		g.world_pop[cstar] = 1.0e6
		# Goods, not science: the shared pools cannot be shipped to a colony of ours.
		rt.resources["energy"] = 1.0e20
		g._add_stockpile("Steel", 1000.0, "earth")
		var why: String = g.propose_trade(cstar, "earth", {"Steel": 1000.0}, {})
		check(why == "", "a consignment to our colony at %s is sent: '%s'" % [cstar, why])
		if variant == "destroyed":
			g._uncolonize_star(cstar)
			g.world_pop.erase(cstar)
		else:
			g._secede_colony(cstar)
		var held_before: float = float(g._planet_inv("earth").get("Steel", 0.0))
		var cn0: int = g._pending_event_notifications.size()
		g.year += int(ceil(2.0 * g._star_distance_ly(cstar))) + 1
		g._check_message_arrivals()
		var told: String = "Nothing left at %s" if variant == "destroyed" else "Consignment refused at %s"
		check(_announced(g, cn0, told % cstar),
			"a consignment to a %s colony reports it: %s" % [variant, told % cstar])
		check(float(g._planet_inv("earth").get("Steel", 0.0)) >= held_before + 999.0,
			"and the goods come back: %s vs %s" % [
				str(g._planet_inv("earth").get("Steel", 0.0)), str(held_before)])


	# ── Moons are named by their names ──
	g._show_strike_dialog({"source": "", "target": "jupiter_moon_1", "kind": "missile"})
	var strike_text: String = g._threat_body.text
	check(strike_text.find("Europa") >= 0 and strike_text.find("Moon 1") < 0,
		"the strike warning names Europa: %s" % strike_text.get_slice("\n", 0))
	g._threat_dialog.hide()
	g._show_asteroid_dialog("earth_moon_0", 0.5)
	var rock_text: String = g._threat_body.text
	check(rock_text.find("Luna") >= 0 and rock_text.find("Moon 0") < 0,
		"the impact warning names Luna: %s" % rock_text.get_slice("\n", 0))
	g._threat_dialog.hide()


	# ── The two achievements nobody granted ──
	_colonise_planet(g, "uranus")
	(g.planet_buildings["uranus"] as Array).append("Planetary Disassembler")
	g._mark_prod_dirty()
	g._recompute_production_cache()
	check(float((g._cached_planet_stats.get("uranus", {}) as Dictionary).get("disasm", 0.0)) > 0.0,
		"the disassembler is working on Uranus")
	g._run_disassembly(1.0)
	check(g.achievements_earned.has("pulling_up_ladder"),
		"taking apart a world with people on it earns pulling_up_ladder")
	g.compound_inventory["earth"]["Berserker"] = 2.0
	g._deterrent_active = false
	var hostile: String = str(stars[11])
	g.star_factions[hostile] = "aggressive"
	g._launch_alien_attacks(1.0)
	check(g._deterrent_active, "the arsenal deters a hostile")
	check(g.achievements_earned.has("deterrence"), "which earns deterrence")
	g.star_factions.erase(hostile)
	g.incoming_attacks.clear()
	g.colonized_planets.erase("uranus")
	g.world_pop.erase("uranus")
	g.planet_buildings.erase("uranus")


	# ── Earth struck, with people living in solar orbit ──
	for cs in g.colonized_stars.duplicate():
		g._uncolonize_star(str(cs))
	g.colonized_planets.clear()
	g.cluster_colonized.clear()
	g._regions.clear()
	check(g._holdings_beyond_sol() == 0, "nothing is held beyond Sol: %d" % g._holdings_beyond_sol())
	g.world_pop["sun"] = 5.0e8
	g.incoming_attacks = [{"source": "", "target": "earth", "kind": "missile",
		"start_year": float(g.year) - 1.0, "end_year": float(g.year), "no_intercept": true}]
	g._check_incoming_attacks()
	check(not g.game_over, "a strike on Earth does not end the run with people at the Sun")
	g.world_pop.erase("sun")
	ss.paused = false


	# ── Engulfing Earth takes Luna ──
	# Straight to the envelope's ejection, which reaches Earth — and, through the real yearly
	# check, everything else in the system with it.
	_colonise_planet(g, "earth_moon_0")
	g.cluster_colonized["Verify Cluster"] = 0.0     # somewhere beyond Sol, so the run goes on
	g.year = g.sun_nebula_year()
	check(ss.sun_radius_au(float(g.year)) >= 1.0, "the Sun reaches Earth in year %d" % g.year)
	g.has_left_solar_system = false
	g._check_extinction_events()
	check(not g.colonized_planets.has("earth_moon_0"), "Luna's colony goes with Earth")
	check(not g.planet_buildings.has("earth_moon_0") and not g.world_pop.has("earth_moon_0"),
		"and its roster and its people")
	check(not g._inhabited_worlds().has("earth_moon_0"), "so nobody lives there afterwards")
	check(g._world_gone("earth_moon_0") and not g._is_body_buildable("earth_moon_0"),
		"Luna is gone and cannot be built on")
	var luna_offered: bool = false
	for e: Array in g.launch_endpoints():
		if str(e[1]) == "earth_moon_0" or str(e[1]) == "earth":
			luna_offered = true
	check(not luna_offered, "neither Earth nor Luna is offered for a launch")
	check(g.has_left_solar_system and not g.game_over,
		"and a run holding something beyond Sol goes on, with Sol reported lost")

	print("FAILS: ", fails)
	quit()
