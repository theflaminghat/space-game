extends SceneTree

## The fourth audit's fixes outside the economy and the save file.
##
## THE MAP'S BUTTONS. Every order Game would drop without a word — a second colony ship, a probe
## to a probed system, a message while one awaits its reply, a declaration to a system already at
## war, a laser while a strike is in flight — had its button open.  Game.action_refusals says why,
## and the button and the dialog's Confirm shut on it.  The laser's "Energy output" slider charged
## up to ten times for nothing and is gone; a weapon's dialog no longer quotes a loss risk Game
## never rolls; the colonised star's launch button has a tooltip of its own.
##
## CONSIGNMENTS. Settled where they land, one crossing out, not when the reply is home: the
## colony's loyalty answers then.  Energy, science and minerals cannot be shipped to a colony of
## ours — they are shared pools, and "delivering" them put them back where they came from.  A
## colony that has seceded but whose news is not in is still ours to the trade panel.
##
## COLONIES. The first cluster foothold grows from the day it lands, not from 1945.  A lineage
## request reaching a colony that has since seceded brings nothing back.  A splice ordered at a
## distant colony waits for the order to arrive.  A colony's first news record is what was sent.
## A colony destroyed by a strike leaves nothing of itself behind and frees its star for the
## swarm.  A von Neumann probe founds with its own lineage's sequences.
##
## OTHER CIVILISATIONS. A conquest takes every standing and contact with the old government;
## the alliance never strikes an ally; a projectile's grudge is owed by the government that fired
## it; nobody is told of a breakaway nobody has seen; the "inbound" card counts what left; and
## deterrence goes with the stockpile, not with the last hostile.
##
## DEEP TIME. Kardashev is not granted to a run that settled another star; the AI page's settled
## figure follows the ratchets; the probes and Sun pages render true.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _announced(g: Node, from: int, title: String) -> bool:
	var list: Array = g._pending_event_notifications
	for i in range(from, list.size()):
		if str((list[i] as Dictionary).get("title", "")) == title:
			return true
	return false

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

func _run() -> void:
	seed(20261216)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	g.set_process(false)
	var rt: Node = root.get_node("ResearchTree")
	var sm = g.sidebar.star_map
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	g.sidebar._on_starmap_pressed()
	var stars: Array = _free_stars(g, sm, 3.0, 30)
	check(stars.size() >= 20, "free stars to work with: %d" % stars.size())


	# ── The map's buttons shut on what Game would refuse ──
	var t: String = str(stars[0])
	check(sm.focus_star(t), "the map selects %s" % t)
	g.refresh_star_map()
	check(not sm._launch_btn.disabled, "a colony ship can go to an empty star")
	g._on_colonize_requested(t, 2.0, 9.81)
	g.refresh_star_map()
	check(g.action_refusals(t).has("colonize"), "Game says a second ship would be refused")
	check(sm._launch_btn.disabled and sm._launch_btn.tooltip_text != "",
		"and the launch button is shut with the reason: '%s'" % sm._launch_btn.tooltip_text)
	sm._open_action_dialog("colonize")
	sm._update_dialog_info()
	check(sm._dlg_confirm.disabled and sm._dlg_info.text.find("✗") >= 0,
		"a dialog opened on it cannot be confirmed, and says why")
	sm._close_action_dialog()
	g.interstellar_missions.clear()
	g._on_probe_requested(t, 2.0, 9.81)
	g.refresh_star_map()
	check(sm._probe_btn.disabled and sm._probe_btn.text.find("en route") >= 0,
		"a probe already on its way shuts the probe button: '%s'" % sm._probe_btn.text)
	g.probe_missions.clear()
	g._infra_probed[t] = true
	g.refresh_star_map()
	check(sm._probe_btn.disabled and sm._probe_btn.text.find("probed") >= 0,
		"so does a probe that has already reported: '%s'" % sm._probe_btn.text)
	g._infra_probed.erase(t)

	# Diplomacy at a detected system.
	var a: String = str(stars[1])
	g.star_factions[a] = "peaceful"
	g._detected_aliens[a] = true
	g._alien_since[a] = float(g.year) - 1.0e5
	check(sm.focus_star(a), "the map selects the neighbour %s" % a)
	g.refresh_star_map()
	check(not sm._contact_btn.disabled, "contact is open")
	g._on_message_requested(a, "contact")
	g.refresh_star_map()
	check(sm._contact_btn.disabled and sm._war_btn.disabled and sm._ally_btn.disabled,
		"one transmission at a time: contact, alliance and war shut while it awaits its reply")
	g.outgoing_messages.clear()
	g._diplo_status[a] = "war"
	g.refresh_star_map()
	check(sm._war_btn.disabled, "war cannot be declared on a system already at war")
	g._diplo_status.erase(a)
	rt.resources["energy"] = 1.0
	g.refresh_star_map()
	check(sm._contact_btn.disabled and not sm._war_btn.disabled,
		"a reserve below a transmission shuts contact, and a declaration, which is free, stays open")
	rt.resources["energy"] = 1.0e30

	# The laser: flat, and refused while a strike is in flight.
	check(g.has_method("_on_laser_requested") and
		(g.get_method_list().filter(func(m): return m["name"] == "_on_laser_requested")[0]["args"] as Array).size() == 1,
		"the laser takes no power setting")
	g.planet_buildings["earth"] = (g.planet_buildings.get("earth", []) as Array) + ["Orbital Laser"]
	g._mark_prod_dirty()
	# A reserve the price is not lost in: at 1e30 J a launch's cost is below a double's precision.
	var price: float = sm.laser_energy(g._star_distance_ly(a))
	rt.resources["energy"] = price * 4.0
	var e0: float = float(rt.resources["energy"])
	g._on_laser_requested(a)
	check(g.interstellar_attacks.size() == 1, "the laser fires")
	check(is_equal_approx(e0 - float(rt.resources["energy"]), price),
		"for the flat price: %s of %s" % [str(e0 - float(rt.resources["energy"])), str(price)])
	rt.resources["energy"] = 1.0e30
	g.refresh_star_map()
	check(sm._laser_btn.disabled, "and the laser row shuts while its pulse is in flight")
	g.interstellar_attacks.clear()

	# A weapon's dialog quotes no loss risk; a colony ship's does.
	sm.set_arsenal(10, 0, 0)
	sm._open_action_dialog("missile", a)
	sm._update_dialog_info()
	check(sm._dlg_info.text.find("loss risk") < 0, "a missile salvo is quoted no loss risk")
	sm._close_action_dialog()
	sm._open_action_dialog("colonize", str(stars[2]))
	sm._update_dialog_info()
	check(sm._dlg_info.text.find("loss risk") >= 0, "a colony ship is")
	sm._close_action_dialog()


	# ── Consignments ──
	var c: String = str(stars[3])
	g._colonize_star(c)
	g.world_pop[c] = 1.0e6
	g._world_stock[c] = load("res://stock_data.gd").normalise({})
	g.colony_loyalty[c] = 0.3
	check(g.propose_trade(c, "earth", {"energy": 1.0e6}, {}) != "",
		"energy cannot be shipped to a colony of ours")
	g._add_stockpile("Steel", 1000.0, "earth")
	check(g.propose_trade(c, "earth", {"Steel": 1000.0}, {}) == "", "steel can")
	var d: float = g._star_distance_ly(c)
	g.year += int(ceil(d)) + 1
	g._check_message_arrivals()
	check(float(g.colony_loyalty.get(c, 0.0)) > 0.3,
		"the colony's loyalty answers when the consignment lands, a crossing out: %s"
			% str(g.colony_loyalty.get(c)))
	check(float(g._planet_inv(c).get("Steel", 0.0)) >= 999.0, "and the steel is in its stores")
	g.year += int(ceil(d)) + 1
	g._check_message_arrivals()
	check(g.outgoing_messages.is_empty(), "the reply comes home")
	# A seceded colony whose news is not in is still ours to the trade panel.
	var s2: String = str(stars[4])
	g._colonize_star(s2)
	g.world_pop[s2] = 1.0e6
	g._tick_colony_news(s2, g._star_distance_ly(s2), 1.0, false)
	var rec0: Dictionary = g._colony_news.get(s2, {})
	check(is_equal_approx(float(rec0.get("loyalty", 0.0)), 1.0),
		"a colony's first news record is the loyal colony that was sent")
	g._secede_colony(s2)
	check(g._believed_colony(s2) and not g.is_own_colony(s2), "a secession not yet heard of")
	check(bool(g.trade_context(s2)["own_colony"]), "is still ours to the trade panel")


	# ── Colonies ──
	# The cluster clock runs while nothing is settled.
	g.cluster_colonized.clear()
	g._cluster_last_year = float(g.year)
	g.year += 100000
	g._update_regions()
	check(is_equal_approx(g._cluster_last_year, float(g.year)),
		"the cluster clock moves while no cluster is held")

	# A lineage request that reaches a colony after it seceded brings nothing back.
	var l: String = str(stars[5])
	g._colonize_star(l)
	g.world_pop[l] = 1.0e6
	var dl: float = g._star_distance_ly(l)
	g.lineage_transfers.append({"world": l, "traits": ["longevity"],
		"start_year": float(g.year), "end_year": float(g.year) + 2.0 * dl})
	g._secede_colony(l)
	g.lineage_archive.erase("longevity")
	var ln0: int = g._pending_event_notifications.size()
	g.year += int(ceil(2.0 * dl)) + 1
	g._check_lineage_transfers()
	check(not g.lineage_archive.has("longevity"), "a seceded colony's lineage does not come home")
	check(_announced(g, ln0, "No answer from %s" % l), "and the request is reported unanswered")

	# A splice at a distant colony waits for its order.
	var r: String = str(stars[6])
	g._colonize_star(r)
	g.world_pop[r] = 1.0e6
	g._world_stock[r] = load("res://stock_data.gd").normalise({})
	var trait_id: String = str(load("res://stock_data.gd").trait_ids()[0])
	check(g.splice_trait(r, trait_id) == "", "a splice is ordered at %s" % r)
	check(float((g._world_stock[r] as Dictionary)["splice_done"]) < 0.0,
		"and its clock starts the light-crossing behind")

	# A colony destroyed by a strike leaves nothing behind and frees its star.
	var v: String = str(stars[7])
	g._colonize_star(v)
	g.world_pop[v] = 1.0e6
	g._world_stock[v] = load("res://stock_data.gd").normalise({})
	g._add_stockpile("Steel", 5.0, v)
	g.colony_loyalty[v] = 0.5
	g._lose_colony_star(v)
	check(not g.compound_inventory.has(v) and not g._world_stock.has(v)
		and not g.colony_loyalty.has(v) and not g.world_pop.has(v),
		"a struck colony's stores, stock, loyalty and people go with it")
	check(g._vn_freed.has(v), "and its star is offered back to the swarm")

	# A von Neumann probe founds with its lineage's own sequences.
	var o: String = str(stars[8])
	g._colonize_star(o)
	g.world_pop[o] = 1.0e6
	var SD = load("res://stock_data.gd")
	var ost: Dictionary = SD.normalise({})
	SD.set_traits(ost, [trait_id])
	g._world_stock[o] = ost
	g.colony_stock = SD.normalise({})
	var child: Dictionary = g._vn_founding_stock(o)
	check((child["traits"] as Array).has(trait_id),
		"a probe's colony carries its launching lineage's sequence: %s" % str(child["traits"]))

	# Founder mass prices a colony ship.
	var big: Dictionary = {"founders": "broad", "traits": []}
	check(SD.is_founders("broad"), "the broad founder group exists")
	if SD.is_founders("broad"):
		g.colony_stock = SD.normalise(big)
		var fs: String = str(stars[9])
		var plan: Dictionary = sm.plan_flight(g._star_distance_ly(fs), 2.0, 9.81)
		var want: float = float(plan["energy"]) * SD.mass_mult_of(g.colony_stock)
		rt.resources["energy"] = want * 4.0
		var e1: float = float(rt.resources["energy"])
		g._on_colonize_requested(fs, 2.0, 9.81)
		var paid: float = e1 - float(rt.resources["energy"])
		check(SD.mass_mult_of(g.colony_stock) > 1.0 and is_equal_approx(paid, want),
			"a broad founder group costs its mass to launch: %s of %s (x%s)"
				% [str(paid), str(want), str(SD.mass_mult_of(g.colony_stock))])
		rt.resources["energy"] = 1.0e30
		g.colony_stock = SD.normalise({})
		g.interstellar_missions.clear()


	# ── Other civilisations ──
	var S1: String = str(stars[10])
	var S2: String = str(stars[11])
	var S3: String = str(stars[12])
	g.star_polity = {S1: "A", S2: "B", S3: "C"}
	g.star_factions = {S1: "aggressive", S2: "peaceful", S3: "peaceful"}
	g._alien_since = {S1: float(g.year) - 1.0e8, S2: float(g.year), S3: float(g.year)}
	g._detected_aliens = {S1: true, S2: true, S3: true}
	g._known_alignments = {S2: true}
	g._faction_known = {"B": {"since": 2000.0, "aligned": true}}
	g._factions = {
		"A": {"id": "A", "name": "The Raiders", "alignment": "aggressive", "attitude": "friendly", "race_name": "Raiders"},
		"B": {"id": "B", "name": "The Farmers", "alignment": "peaceful", "attitude": "neutral", "race_name": "Farmers"},
		"C": {"id": "C", "name": "The Third", "alignment": "peaceful", "attitude": "friendly", "race_name": "Third"},
	}
	g._diplo_status = {S2: "war"}
	g._conquer_system(S2, S1, "A")
	check(not g._diplo_status.has(S2), "a conquered system is not at war with us under its new holder")
	check(not g._known_alignments.has(S2), "and its new holder's traits are not known without contact")
	check(not g._hostile_systems().has(S2), "a friendly conqueror's new system is not hostile")

	# The alliance does not strike an ally.
	g._diplo_status = {S1: "allied", S3: "allied"}
	g._punish_owed.clear()
	g._record_aggression(S1, "took something", false)
	check(not g._punish_owed.has(S1), "an ally's act is not the alliance's to punish")
	g._diplo_status = {S3: "allied"}
	g._record_aggression(S1, "took something", false)
	check(g._punish_owed.has(S1), "a stranger's is")
	g._diplo_status[S1] = "allied"
	g._apply_alliance_punishment()
	check(not g._punish_owed.has(S1), "and the account closes when the offender joins us")

	# A projectile's grudge belongs to the government that fired it.
	g._diplo_status = {}
	g.contact_doctrine = "tit_for_tat"
	g._grudges.clear()
	g.incoming_attacks = [{"source": S2, "target": "mercury", "kind": "missile",
		"source_pid": "B", "start_year": float(g.year) - 10.0, "end_year": float(g.year) - 1.0}]
	g._check_incoming_attacks()
	check(not g._grudges.has(S2), "a shot from S2's old holder is not owed by its conqueror")

	# Nobody hears of a breakaway nobody has seen.
	var n0: int = g._pending_event_notifications.size()
	g.star_polity.clear()
	g.star_factions.clear()
	g._factions.clear()
	g._faction_known.clear()
	g._detected_aliens.clear()
	g._spread_aliens(1.0e6)
	check(not _announced(g, n0, "A state breaks away"), "no card for an unseen breakaway")

	# Deterrence goes with the stockpile.
	g._add_stockpile("Berserker", 5.0, "earth")
	g._mark_prod_dirty()
	g._deterrent_active = true
	var dn0: int = g._pending_event_notifications.size()
	g.star_factions.clear()
	g._launch_alien_attacks(1.0)
	check(not _announced(g, dn0, "Deterrence lapsed"),
		"deterrence does not lapse when the last hostile goes, the stockpile standing")


	# ── Deep time ──
	g.achievements_earned.erase("kardashev")
	g.achievements_earned["foothold"] = true
	g.achievements_earned.erase("small_step")
	g.trigger_game_over("Population collapse", "test")
	check(not g.achievements_earned.has("kardashev"),
		"Kardashev is not the title of a run that settled another star")

	var PD = load("res://politics_data.gd")
	var cut: Dictionary = {"ai_investment": 0.0, "ai_alignment": 0.0}
	check(is_equal_approx(PD.settled_risk(cut, 0.78, 0.0), 0.78),
		"cutting investment does not undo capability already built")
	var aligned: Dictionary = {"ai_investment": 100.0, "ai_alignment": 10.0}
	check(PD.settled_risk(aligned, 0.78, 0.0) == 0.0, "and any alignment work closes the gap")

	var W = load("res://wiki_data.gd")
	var index: Array = W.build_index(g)
	for entry: Dictionary in index:
		if str(entry.get("id", "")) == "Mechanics|probes":
			var probes: String = str(W.page(entry, g, index))
			check(probes.find("no limit") >= 0,
				"the probes page renders, and has no in-flight cap: %d chars" % probes.length())

	print("FAILS: %d" % fails)
	quit()
