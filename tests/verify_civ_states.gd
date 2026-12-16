extends SceneTree

## Other civilisations come in more states than hostile and friendly, and in two traits that are
## rolled apart.
##
## A polity's TEMPERAMENT is what it is among the stars — aggressive, guarded, neutral, peaceful:
## the aggressive build an offensive arsenal and conquer, the guarded ring their worlds with lasers
## and nothing else, the neutral and peaceful are unarmed — and its name says which.  Its ATTITUDE
## is how it regards us — hostile, unfriendly, neutral, friendly: the hostile fire on us (and arm
## to, whatever their temperament), a friendly system allies with us, a neutral one only once
## trading, an unfriendly one never, a hostile one goes to war over the overture; neutral and
## unfriendly ones drive a harder bargain.  Neither decides the other: an aggressive dominion can be
## our friend, and leaves us alone, and a peaceful compact can hate us.  "Allied" is the STANDING
## an accepted alliance gives, and the map shows it as a state of its own; otherwise the map paints
## the attitude.
##
## The star map can be read three ways: Stars (as it always was), Alignment (every inhabited system
## painted by where it stands with us) and Species (painted by species, humanity green), with a
## legend of the species seen.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.002 and absf(a.g - b.g) < 0.002 and absf(a.b - b.b) < 0.002 \
		and absf(a.a - b.a) < 0.002

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var sm = g.sidebar.star_map
	# Loaded, not named: faction_intel.gd reaches the UISound autoload, and naming its class here
	# compiled it before autoloads existed — broken for the whole run, timeline and all.
	var FI: GDScript = load("res://faction_intel.gd")
	var P = load("res://polities.gd")
	var seed_a := 4242

	# ── Generation: two traits, each in its shares, the temperament named for what it is ──
	var counts: Dictionary = {}
	var att_counts: Dictionary = {}
	var hostile_by_temper: Dictionary = {}     # temperament → [hostile, total]
	var n: int = 0
	var misnamed: int = 0
	for x in range(0, 16):
		for z in range(0, 16):
			for k in range(3):
				var pos := Vector3(x * P.RACE_CELL_LY + k * P.FACTION_CELL_LY, 0, z * P.RACE_CELL_LY)
				var f: Dictionary = P.faction_at(pos, seed_a)
				var a: String = str(f["alignment"])
				var at: String = str(f["attitude"])
				counts[a] = int(counts.get(a, 0)) + 1
				att_counts[at] = int(att_counts.get(at, 0)) + 1
				var ht: Array = hostile_by_temper.get(a, [0, 0])
				ht[0] = int(ht[0]) + (1 if at == "hostile" else 0)
				ht[1] = int(ht[1]) + 1
				hostile_by_temper[a] = ht
				n += 1
				if not P.name_matches_alignment(f):
					misnamed += 1
	print("temperaments over %d polities: %s; attitudes: %s" % [n, counts, att_counts])
	for t: String in P.TEMPERAMENTS:
		check(int(counts.get(t, 0)) > 0, "some polities are %s" % t)
	check(counts.size() == 4, "and nothing else: %s" % counts)
	for t1: String in P.ATTITUDES:
		check(int(att_counts.get(t1, 0)) > 0, "some polities are %s to us" % t1)
	check(att_counts.size() == 4, "and nothing else: %s" % att_counts)
	check(misnamed == 0, "every polity's name says which it is: %d misnamed" % misnamed)
	var calm: float = float(n - int(counts.get("aggressive", 0)))
	check(absf(float(counts.get("aggressive", 0)) / float(n) - P.AGGRESSIVE_SHARE) < 0.1,
		"the aggressive share is the fixed one: %.2f" % (float(counts.get("aggressive", 0)) / float(n)))
	for t2: String in ["guarded", "neutral", "peaceful"]:
		var share: float = float(counts.get(t2, 0)) / calm
		check(absf(share - float(P.CALM_SHARES[t2])) < 0.1,
			"%s takes its share of the rest: %.2f vs %.2f" % [t2, share, float(P.CALM_SHARES[t2])])
		# The encyclopedia says the rest split roughly evenly; hold the table to that.
		check(share > 0.2 and share < 0.47, "%s is roughly a third of the rest: %.2f" % [t2, share])
	var calm_att: float = float(n - int(att_counts.get("hostile", 0)))
	check(absf(float(att_counts.get("hostile", 0)) / float(n) - P.DEFAULT_HOSTILE_SHARE) < 0.1,
		"the hostile share is the setup's: %.2f" % (float(att_counts.get("hostile", 0)) / float(n)))
	for t2a: String in ["unfriendly", "neutral", "friendly"]:
		var share_a: float = float(att_counts.get(t2a, 0)) / calm_att
		check(absf(share_a - float(P.CALM_ATTITUDES[t2a])) < 0.1,
			"%s takes its share of the rest: %.2f vs %.2f" % [t2a, share_a, float(P.CALM_ATTITUDES[t2a])])
		check(share_a > 0.2 and share_a < 0.47, "%s is roughly a third of the rest: %.2f" % [t2a, share_a])
	# Apart: how likely a government is to be hostile to us does not depend on what it is.
	for t2b: String in P.TEMPERAMENTS:
		var ht2: Array = hostile_by_temper.get(t2b, [0, 1])
		var rate: float = float(ht2[0]) / float(maxi(int(ht2[1]), 1))
		check(absf(rate - P.DEFAULT_HOSTILE_SHARE) < 0.15,
			"a %s government is hostile to us as often as any: %.2f of %d" % [t2b, rate, int(ht2[1])])
	# No name form is the tail of another temperament's, so a name can only match its own.
	for t3: String in P.TEMPERAMENTS:
		for t4: String in P.TEMPERAMENTS:
			if t3 == t4:
				continue
			for fa: String in P.forms_for(t3):
				for fb: String in P.forms_for(t4):
					check(not (fa % "X").ends_with(fb % "X"),
						"'%s' (%s) does not read as '%s' (%s)" % [fa, t3, fb, t4])
	# Forcing: the setup screen makes the first neighbours hostile to us, and the rest not, without
	# making every one of them friendly — and a forced attitude leaves everything else, the
	# temperament and the name, where it would have been.
	var forced_calm: Dictionary = {}
	var kept: bool = true
	var all_hostile: bool = true
	for x2 in range(60):
		var fpos := Vector3(x2 * P.FACTION_CELL_LY, 0, 0)
		var free: Dictionary = P.faction_at(fpos, seed_a)
		var off: Dictionary = P.faction_at(fpos, seed_a, 0.5, 0)
		var on: Dictionary = P.faction_at(fpos, seed_a, 0.5, 1)
		forced_calm[str(off["attitude"])] = true
		all_hostile = all_hostile and str(on["attitude"]) == "hostile"
		for forced: Dictionary in [off, on]:
			kept = kept and str(free["name"]) == str(forced["name"]) \
				and str(free["alignment"]) == str(forced["alignment"])
		if str(free["attitude"]) != "hostile":
			kept = kept and str(free["attitude"]) == str(off["attitude"])
	check(not forced_calm.has("hostile"), "forced calm is never hostile")
	check(forced_calm.size() == 3, "and still any of the other three: %s" % str(forced_calm.keys()))
	check(all_hostile, "forced hostile is hostile")
	check(kept, "forcing the attitude changes neither the temperament nor the name")
	var none_hostile: bool = true
	var some_aggressive: bool = false
	for x3 in range(60):
		var f3: Dictionary = P.faction_at(Vector3(x3 * P.FACTION_CELL_LY, 0, 0), seed_a, 0.0)
		none_hostile = none_hostile and str(f3["attitude"]) != "hostile"
		some_aggressive = some_aggressive or str(f3["alignment"]) == "aggressive"
	check(none_hostile, "a sky asked to hold no hostiles has none")
	check(some_aggressive, "and still has aggressive governments, which are not about us")
	# Breakaway states roll the same four of each, unless told how they regard us.
	var sp_counts: Dictionary = {}
	var sp_att: Dictionary = {}
	var sp_misnamed: int = 0
	var told: bool = true
	for s_i in range(80):
		var sp: Dictionary = P.splinter_of({"race_name": "Thessi", "race_id": "r"},
			Vector3(s_i * P.FACTION_CELL_LY, 0, 0), seed_a, s_i)
		sp_counts[str(sp["alignment"])] = true
		sp_att[str(sp["attitude"])] = true
		if not P.name_matches_alignment(sp):
			sp_misnamed += 1
		var sp2: Dictionary = P.splinter_of({"race_name": "Thessi", "race_id": "r"},
			Vector3(s_i * P.FACTION_CELL_LY, 0, 0), seed_a, s_i, 0.5, "neutral")
		told = told and str(sp2["attitude"]) == "neutral" and str(sp2["name"]) == str(sp["name"])
	check(sp_counts.size() == 4, "breakaway states come in all four temperaments: %s" % str(sp_counts.keys()))
	check(sp_att.size() == 4, "and all four attitudes: %s" % str(sp_att.keys()))
	check(sp_misnamed == 0, "and are named for theirs")
	check(told, "one told how it regards us does so, and is otherwise the same state")

	# ── A species' colour ──
	# The eight territories meeting at Sol all get colours of their own...
	var at_sol: Dictionary = {}
	for cx in [-1, 0]:
		for cy in [-1, 0]:
			for cz in [-1, 0]:
				var rpos := Vector3((cx + 0.5) * P.RACE_CELL_LY, (cy + 0.5) * P.RACE_CELL_LY,
					(cz + 0.5) * P.RACE_CELL_LY)
				at_sol[str(P.race_color(str(P.race_at(rpos, seed_a)["id"])))] = true
	check(at_sol.size() == 8, "the eight species around Sol are eight colours: %d" % at_sol.size())
	var first_eight: bool = true
	for k8 in range(8):
		first_eight = first_eight and at_sol.has(str(P.SPECIES_COLORS[k8]))
	check(first_eight, "and they are the palette's first eight, its most distinct")
	# ...and no two territories sharing a face share one, anywhere.
	var clash: int = 0
	for cx2 in range(-4, 4):
		for cy2 in range(-4, 4):
			for cz2 in range(-4, 4):
				var c0: Color = P.race_color("race_%d_%d.%d.%d" % [seed_a, cx2, cy2, cz2])
				for step: Vector3i in [Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1)]:
					var c1: Color = P.race_color("race_%d_%d.%d.%d" % [seed_a,
						cx2 + step.x, cy2 + step.y, cz2 + step.z])
					if c0 == c1:
						clash += 1
	check(clash == 0, "neighbouring species never share a colour: %d clashes" % clash)
	var neg: Color = P.race_color("race_-77_-3.2.-1")
	check(P.SPECIES_COLORS.has(neg), "a negative seed and cell still parse to a palette colour")
	check(not P.SPECIES_COLORS.has(sm.STATUS_COL_HUMAN), "no species is painted human green")

	# ── What each fields: the temperament, and a hostile attitude ──
	var civs: Array = (g.star_factions as Dictionary).keys()
	check(civs.size() >= 4, "the run seeded enough civilisations to test with: %d" % civs.size())
	var S: String = str(civs[0])
	var gov: Dictionary = g.faction_of(S)
	check(not gov.is_empty(), "%s has a government" % S)
	var traits := func(temper: String, att: String) -> void:
		g.star_factions[S] = temper
		gov["alignment"] = temper
		gov["attitude"] = att
	var old_since: float = float(g._alien_since.get(S, 0.0))
	var old_gov: Dictionary = gov.duplicate()
	g._alien_since[S] = float(g.year) - 2.0e6
	var arms: Dictionary = {}
	for t5: String in P.TEMPERAMENTS:
		traits.call(t5, "friendly")
		arms[t5] = g._alien_infra_at(S, float(g.year))
	print("arms at two million years, friendly to us: %s" % arms)
	check(int(arms["aggressive"]["lasers"]) > 0 and int(arms["aggressive"]["missiles"]) > 0
		and int(arms["aggressive"]["berserkers"]) > 0, "the aggressive build everything, friendly or not")
	check(int(arms["guarded"]["lasers"]) > 0, "the guarded ring their worlds with lasers")
	check(int(arms["guarded"]["missiles"]) == 0 and int(arms["guarded"]["berserkers"]) == 0,
		"and build nothing to strike with")
	for t6: String in ["neutral", "peaceful"]:
		check(int(arms[t6]["lasers"]) == 0 and int(arms[t6]["missiles"]) == 0
			and int(arms[t6]["berserkers"]) == 0, "the %s are unarmed" % t6)
	traits.call("peaceful", "hostile")
	var ph: Dictionary = g._alien_infra_at(S, float(g.year))
	check(int(ph["lasers"]) > 0 and int(ph["missiles"]) > 0 and int(ph["berserkers"]) > 0,
		"a peaceful government hostile to us arms to fight us: %s" % ph)

	# Who fires on us: the hostile, whatever they are, and anyone at war with what it has built.
	var saved_factions: Dictionary = (g.star_factions as Dictionary).duplicate()
	var diplo: Dictionary = g.get("_diplo_status")
	var fire := func(temper: String, att: String, at_war: bool) -> Dictionary:
		g.star_factions = {S: temper}
		gov["alignment"] = temper
		gov["attitude"] = att
		if at_war:
			diplo[S] = "war"
		else:
			diplo.erase(S)
		g.incoming_attacks.clear()
		g._alien_fired.erase(S)
		# The launch roll is seeded on the year, so repeating a call repeats it: one long interval
		# instead, long enough to expect several launches.
		g._launch_alien_attacks(5.0e4)
		var kinds: Dictionary = {}
		for atk: Dictionary in g.incoming_attacks:
			kinds[str(atk.get("kind", ""))] = true
		return kinds
	var k_g: Dictionary = fire.call("guarded", "unfriendly", true)
	check(not k_g.is_empty(), "a guarded system at war fires")
	check(k_g.keys() == ["laser"], "and only lasers: %s" % [k_g.keys()])
	check(fire.call("neutral", "neutral", true).is_empty(), "a neutral system at war has nothing to fire")
	check(fire.call("guarded", "unfriendly", false).is_empty(), "a guarded one at peace fires nothing")
	check(fire.call("aggressive", "friendly", false).is_empty(),
		"an aggressive government friendly to us fires nothing at us, arsenal and all")
	check(not g._hostile_systems().has(S), "and is not one of the systems hostile to us")
	check(not fire.call("peaceful", "hostile", false).is_empty(),
		"a peaceful government hostile to us fires on us unprovoked")
	check(not fire.call("aggressive", "friendly", true).is_empty(), "at war, the aggressive friend fires too")
	g.incoming_attacks.clear()
	diplo.erase(S)
	g.star_factions = saved_factions

	# ── Who allies: by attitude, whatever the temperament ──
	var cases: Array = [
		# attitude, standing before, standing after
		["friendly", "", "allied"],
		["friendly", "contact", "allied"],
		["friendly", "war", "war"],
		["neutral", "", "contact"],
		["neutral", "contact", "contact"],
		["neutral", "trading", "allied"],
		["neutral", "war", "war"],
		["unfriendly", "", "contact"],
		["unfriendly", "trading", "trading"],
		["hostile", "", "war"],
		["hostile", "contact", "war"],
	]
	var pid_s: String = str(g.star_polity.get(S, ""))
	for temper2: String in ["aggressive", "peaceful"]:
		for cse: Array in cases:
			traits.call(temper2, str(cse[0]))
			if str(cse[1]) == "":
				diplo.erase(S)
			else:
				diplo[S] = str(cse[1])
			g._resolve_message(S, "ally")
			check(str(diplo.get(S, "")) == str(cse[2]),
				"an alliance overture to a %s system %s to us at '%s' leaves it '%s': '%s'" % [
					temper2, cse[0], cse[1], cse[2], diplo.get(S, "")])
			# And the record says why: at war is a refusal whatever the attitude.
			var log_s: Array = (g._faction_log.get(pid_s, []) as Array)
			var last: String = str((log_s.back() as Dictionary).get("text", "")) if not log_s.is_empty() else ""
			if str(cse[1]) == "war" and str(cse[0]) != "hostile":
				check(last.contains("refused") and last.contains("at war"),
					"a %s system at war refuses because of the war: '%s'" % [cse[0], last])
			elif str(cse[2]) != "allied" and str(cse[0]) != "hostile":
				check(last.contains("declined (%s toward us)" % cse[0]),
					"a %s system declines as itself: '%s'" % [cse[0], last])
	# The old fixed-cache trade: neutral takes it, unfriendly refuses, whatever they are.
	traits.call("aggressive", "neutral")
	diplo.erase(S)
	g._resolve_message(S, "trade")
	check(str(diplo.get(S, "")) == "trading", "a neutral system takes a trade, aggressive or not")
	traits.call("peaceful", "unfriendly")
	diplo.erase(S)
	g._resolve_message(S, "trade")
	check(str(diplo.get(S, "")) != "trading", "an unfriendly one refuses the fixed cache, peaceful or not")

	# ── Terms of trade ──
	var base: float = float(TradeData.ACCEPT_RATIO["contact"])
	var need_p: float = float(TradeData.assess(1.0, 1.0, "contact", "friendly", INF)["need"])
	var need_n: float = float(TradeData.assess(1.0, 1.0, "contact", "neutral", INF)["need"])
	var need_u: float = float(TradeData.assess(1.0, 1.0, "contact", "unfriendly", INF)["need"])
	check(is_equal_approx(need_p, base), "a friendly partner asks the standing's ratio: %.3f" % need_p)
	check(need_n > need_p and need_u > need_n,
		"a neutral one asks more, an unfriendly one more again: %.3f %.3f %.3f" % [need_p, need_n, need_u])
	check(bool(TradeData.assess(1.2, 1.0, "contact", "friendly", INF)["accept"]),
		"120% of the request is enough for a friendly partner")
	check(not bool(TradeData.assess(1.2, 1.0, "contact", "unfriendly", INF)["accept"]),
		"but not for an unfriendly one")
	check(str(TradeData.assess(9.0, 1.0, "contact", "hostile", INF)["reason"]) == "hostile",
		"and a hostile one refuses anything")
	# A proposal is judged on the attitude: an aggressive friend trades at par.
	traits.call("aggressive", "friendly")
	check(is_equal_approx(float(TradeData.assess(1.0, 1.0, "contact", g._attitude_of(S), INF)["need"]), base),
		"the partner's attitude is what is judged, not its temperament")

	# ── What the map is told: the attitude, never the temperament ──
	var det: Dictionary = g.get("_detected_aliens")
	var known: Dictionary = g.get("_known_alignments")
	for c in civs:
		det[str(c)] = true
	traits.call("aggressive", "neutral")
	known[S] = true
	diplo[S] = "trading"
	check(str(g._displayed_factions().get(S, "")) == "neutral", "a neutral trading partner shows neutral")
	diplo[S] = "allied"
	check(str(g._displayed_factions().get(S, "")) == "allied", "an ally shows allied")
	diplo[S] = "war"
	check(str(g._displayed_factions().get(S, "")) == "hostile", "war shows hostile")
	diplo.erase(S)
	traits.call("peaceful", "unfriendly")
	check(str(g._displayed_factions().get(S, "")) == "unfriendly", "a confirmed unfriendly system shows so")
	traits.call("aggressive", "friendly")
	check(str(g._displayed_factions().get(S, "")) == "friendly", "an aggressive friend shows friendly")
	var intel_s: Dictionary = g._alien_intel_for(S, 1.0, 10.0)
	check(str(intel_s.get("temperament", "")) == "aggressive" and str(intel_s.get("attitude", "")) == "friendly",
		"and its intel states both: %s / %s" % [intel_s.get("temperament", ""), intel_s.get("attitude", "")])
	check(FI.shown_alignment(2, {"allied": 1}, "neutral") == "allied",
		"a government with an ally is listed allied")
	check(FI.shown_alignment(2, {"trading": 2}, "neutral") == "neutral",
		"a trading one by its attitude")
	check(FI.shown_alignment(2, {"trading": 2}, "unknown") == "friendly",
		"or friendly if that was never confirmed")
	check(FI.shown_alignment(2, {"war": 1}, "friendly") == "hostile", "one at war, hostile")
	for st: String in ["allied", "friendly", "neutral", "unfriendly", "hostile"]:
		check(_close(load("res://factions_page.gd").alignment_color(st), sm._status_color_of(false, st)),
			"the politics page colours %s as the map does" % st)
	for k_o: String in old_gov:
		gov[k_o] = old_gov[k_o]
	g.star_factions[S] = str(old_gov.get("alignment", g.star_factions.get(S, "")))
	g._alien_since[S] = old_since

	# ── An old save: the attitude its temperament meant, "unfriendly" read as guarded ──
	var olds: Dictionary = {
		"aggressive": "hostile", "unfriendly": "unfriendly", "neutral": "neutral", "peaceful": "friendly"}
	for ot: String in olds:
		var od: Dictionary = {"id": "x", "name": "n", "alignment": ot, "race_name": "Thessi"}
		P.migrate(od)
		check(str(od["attitude"]) == str(olds[ot]), "an old %s government is %s to us" % [ot, olds[ot]])
		check(str(od["alignment"]) == ("guarded" if ot == "unfriendly" else ot),
			"and stays %s: %s" % [ot, od["alignment"]])
	var own: Dictionary = {"id": "y", "alignment": "aggressive", "race_name": "Humanity", "splinter": true}
	P.migrate(own)
	check(str(own["attitude"]) == "friendly", "an old seceded colony of ours parts friendly, as it would now")
	var offshoot: Dictionary = {"id": "z", "alignment": "aggressive", "race_name": "Humanity",
		"splinter": true, "parent_id": "y"}
	P.migrate(offshoot)
	check(str(offshoot["attitude"]) == "hostile", "but a state that broke from it keeps what it was")
	var kept_att: Dictionary = {"id": "w", "alignment": "aggressive", "attitude": "friendly"}
	check(not P.migrate(kept_att) and str(kept_att["attitude"]) == "friendly", "and a new save is left alone")

	# The species, and a human breakaway state as humanity.
	var spc: Dictionary = g._displayed_species()
	for c2 in civs:
		var want: String = str((g._factions[str(g.star_polity[str(c2)])] as Dictionary)["race_id"])
		check(str(spc.get(str(c2), "")) == want, "%s's species is its government's" % c2)
	var H: String = str(civs[1])
	var old_pid: String = str(g.star_polity[H])
	g._factions["pol_test_human"] = {"id": "pol_test_human", "name": "Free Worlds of Humanity",
		"race_name": "Humanity", "race_id": "", "alignment": "peaceful"}
	g.star_polity[H] = "pol_test_human"
	spc = g._displayed_species()
	check(str(spc.get(H, "")) == sm.SPECIES_HUMAN, "a human state is humanity's: '%s'" % spc.get(H, ""))
	check(str(g._species_names(spc).get(sm.SPECIES_HUMAN, "")) == "Humanity", "and named so")
	g.star_polity[H] = old_pid
	g._factions.erase("pol_test_human")

	# ── The views ──
	g.sidebar.hide_all()
	sm.show()
	for _i in range(3): await process_frame
	check(sm.view_mode() == sm.VIEW_STARS, "the map opens in the Stars view")
	for v: Dictionary in sm.VIEWS:
		check(sm._view_buttons.has(str(v["id"])), "there is a button for the %s view" % v["id"])
	g.refresh_star_map()
	for _i in range(2): await process_frame
	var pushed: Dictionary = sm.get("_star_race")
	check(pushed.size() == civs.size(), "the species reach the map: %d of %d" % [pushed.size(), civs.size()])
	check(str(pushed.get(S, "")) == str(spc.get(S, "")), "as Game has them")

	# Stage the map directly: one ally, one neutral, one colony, one empty star nearby.
	var stars: Array = sm.all_stars()
	var near: Array = []
	for i in range(stars.size()):
		var nm: String = str(stars[i]["name"])
		if nm == "Sol" or g.star_factions.has(nm) or g.is_own_colony(nm):
			continue
		near.append([(stars[i]["pos"] as Vector3).length(), nm])
	near.sort()
	var A: String = str(near[0][1])
	var B: String = str(near[1][1])
	var E: String = str(near[2][1])
	var rid_a: String = "race_%d_0.0.0" % seed_a
	var rid_b: String = "race_%d_-1.0.0" % seed_a
	# Pause the pushes: the Game would overwrite the staging four times a second.
	sm.hide()
	sm.set_star_factions({A: "allied", B: "neutral"})
	sm.set_star_species({A: rid_a, B: rid_b}, {rid_a: "Thessi", rid_b: "Korvani"})
	# Through the cache, with a real tolerance: a push that forgot to invalidate it shows here.
	var colour_of = func(nm: String) -> Color:
		sm._ensure_star_view_cache(sm._drawn_star_list(), 1.0)
		var idx: int = -1
		for i2 in range(stars.size()):
			if str(stars[i2]["name"]) == nm:
				idx = i2
		var at: int = Array(sm._sv_idx).find(idx)
		return sm._sv_col[at] if at >= 0 else Color(0, 0, 0, 0)
	# Stars: the status colours, as always.
	check(_close(colour_of.call(A), sm.STATUS_COL_ALLIED), "Stars view: an ally's point is allied cyan")
	check(_close(colour_of.call(B), sm.STATUS_COL_NEUTRAL), "and a neutral one violet")
	check(_close(colour_of.call(E), sm.STATUS_COL_EMPTY), "and an empty star the usual white")
	# Alignment: the same for the inhabited, the empty greyed.
	(sm._view_buttons[sm.VIEW_ALIGNMENT] as Button).button_pressed = true
	check(sm.view_mode() == sm.VIEW_ALIGNMENT, "the Alignment button switches the view")
	check(_close(colour_of.call(A), sm.STATUS_COL_ALLIED), "Alignment view: the ally in its colour")
	check(_close(colour_of.call(B), sm.STATUS_COL_NEUTRAL), "the neutral in its")
	var ce: Color = colour_of.call(E)
	check(_close(ce, sm.VIEW_EMPTY_COL) and ce.a < 0.5, "and an empty star greyed out: %s" % ce)
	# Its filter lists alignments: our own systems are Ours, and nothing is listed as Human.
	var shown_labels = func(boxes: Dictionary) -> Array:
		var out: Array = []
		for k in boxes:
			# Its own flag and its list's: the map itself is hidden while it is staged.
			var b: CheckBox = boxes[k]
			if b.visible and (b.get_parent() as Control).visible:
				out.append(b.text)
		return out
	var align_labels: Array = shown_labels.call(sm._class_boxes)
	check(align_labels.has("Ours") and align_labels.has("Allied") and align_labels.has("Uninhabited"),
		"Alignment view: the filter lists the alignments, Ours among them: %s" % [align_labels])
	check(not align_labels.has("Human") and shown_labels.call(sm._species_boxes).is_empty(),
		"and no Human box, nor any species: %s" % [align_labels])
	# Species: painted by species.
	(sm._view_buttons[sm.VIEW_SPECIES] as Button).button_pressed = true
	check(sm.view_mode() == sm.VIEW_SPECIES, "the Species button switches the view")
	check(not (sm._view_buttons[sm.VIEW_ALIGNMENT] as Button).button_pressed, "and only one view is lit")
	check(_close(colour_of.call(A), P.race_color(rid_a)), "Species view: the ally in its species' colour")
	check(_close(colour_of.call(B), P.race_color(rid_b)), "the neutral in its own")
	check(not _close(colour_of.call(A), colour_of.call(B)), "two species, two colours")
	check(_close(colour_of.call(E), sm.VIEW_EMPTY_COL), "the empty star greyed")
	check(sm._view_color(true, "", "") == sm.STATUS_COL_HUMAN, "our own systems are human green")
	sm.set_star_species({A: rid_a, B: sm.SPECIES_HUMAN}, {rid_a: "Thessi", sm.SPECIES_HUMAN: "Humanity"})
	check(_close(colour_of.call(B), sm.STATUS_COL_HUMAN), "and so is a human state's")
	sm.set_star_species({A: rid_a, B: rid_b}, {rid_a: "Thessi", rid_b: "Korvani"})
	# Its filter lists species instead: Human first, then each species seen, in its colour, with
	# Uninhabited still there; the alignment classes give way.
	var sp_labels: Array = shown_labels.call(sm._species_boxes)
	var cls_labels: Array = shown_labels.call(sm._class_boxes)
	check(cls_labels == ["Uninhabited"], "Species view: of the alignment boxes only Uninhabited stays: %s" % [cls_labels])
	check(sp_labels.size() == 3, "a box for Human and one per species seen: %s" % [sp_labels])
	var human_box: CheckBox = sm._species_boxes.get(sm.SPECIES_HUMAN)
	check(human_box != null and human_box.get_index() == 0 and human_box.text.begins_with("Human"),
		"Human first: %s" % (human_box.text if human_box else "none"))
	var thessi: CheckBox = sm._species_boxes.get(rid_a)
	check(thessi != null and thessi.text.contains("Thessi")
		and _close(thessi.get_theme_color("font_color"), P.race_color(rid_a)),
		"each species in its own colour")
	# Many systems of one species list it first, after Human.
	sm.set_star_species({A: rid_a, B: rid_b, E: rid_b}, {rid_a: "Thessi", rid_b: "Korvani"})
	var second: CheckBox = sm._species_box_list.get_child(1)
	check(second.text.contains("Korvani") and second.text.contains("2"), "most systems first: '%s'" % second.text)
	sm.set_star_species({A: rid_a, B: rid_b}, {rid_a: "Thessi", rid_b: "Korvani"})
	# A box is a filter: Korvani off hides its system and nobody else's.
	var in_cache = func(nm: String) -> bool:
		sm._ensure_star_view_cache(sm._drawn_star_list(), 1.0)
		for i3 in range(stars.size()):
			if str(stars[i3]["name"]) == nm:
				return Array(sm._sv_idx).has(i3)
		return false
	(sm._species_boxes[rid_b] as CheckBox).button_pressed = false
	check(not in_cache.call(B) and in_cache.call(A) and in_cache.call(E),
		"unticking Korvani hides its system alone")
	# The species filter is the species view's: in Alignment that system is back, as neutral.
	(sm._view_buttons[sm.VIEW_ALIGNMENT] as Button).button_pressed = true
	check(in_cache.call(B), "the Alignment view still draws it")
	(sm._view_buttons[sm.VIEW_SPECIES] as Button).button_pressed = true
	check(not in_cache.call(B), "and the Species view still hides it")
	(sm._species_boxes[rid_b] as CheckBox).button_pressed = true
	check(in_cache.call(B), "until it is ticked again")
	# Intel: painted by how much is known of each system.
	check(sm.intel_class(true, 0.0) == sm.INTEL_PROBED and sm.intel_class(false, 0.95) == sm.INTEL_RESOLVED
		and sm.intel_class(false, 0.5) == sm.INTEL_PARTIAL and sm.intel_class(false, 0.2) == sm.INTEL_DETECTED,
		"the intel levels follow the readout's thresholds")
	sm.set_alien_intel({A: {"probed": true, "detail": 1.0}, B: {"probed": false, "detail": 0.1}})
	(sm._view_buttons[sm.VIEW_INTEL] as Button).button_pressed = true
	check(sm.view_mode() == sm.VIEW_INTEL, "the Intel button switches the view")
	check(_close(colour_of.call(A), sm._intel_color(sm.INTEL_PROBED)), "Intel view: a probed system in the probed colour")
	check(_close(colour_of.call(B), sm._intel_color(sm.INTEL_DETECTED)), "one the telescopes cannot resolve as detected")
	check(_close(colour_of.call(E), sm.VIEW_EMPTY_COL), "the empty star greyed")
	var intel_labels: Array = shown_labels.call(sm._intel_boxes)
	check(intel_labels.size() == sm.INTEL_CLASSES.size() and shown_labels.call(sm._class_boxes) == ["Uninhabited"]
		and shown_labels.call(sm._species_boxes).is_empty(),
		"its filter lists the intel levels, and Uninhabited: %s" % [intel_labels])
	check((sm._intel_boxes[sm.INTEL_PROBED] as CheckBox).text == "Probed · 1"
		and (sm._intel_boxes[sm.INTEL_DETECTED] as CheckBox).text == "Detected · 1",
		"each level counts its systems: %s" % [intel_labels])
	# Sharper telescopes move a system up a level, and the map with it.
	sm.set_alien_intel({A: {"probed": true, "detail": 1.0}, B: {"probed": false, "detail": 0.95}})
	check(_close(colour_of.call(B), sm._intel_color(sm.INTEL_RESOLVED)), "resolved once the telescopes reach it")
	(sm._intel_boxes[sm.INTEL_RESOLVED] as CheckBox).button_pressed = false
	check(not in_cache.call(B) and in_cache.call(A) and in_cache.call(E), "unticking Resolved hides that system alone")
	(sm._view_buttons[sm.VIEW_ALIGNMENT] as Button).button_pressed = true
	check(in_cache.call(B), "the Alignment view still draws it")
	(sm._view_buttons[sm.VIEW_INTEL] as Button).button_pressed = true
	(sm._intel_boxes[sm.INTEL_RESOLVED] as CheckBox).button_pressed = true
	check(in_cache.call(B), "and ticked again it is back")
	# Back to stars.
	(sm._view_buttons[sm.VIEW_STARS] as Button).button_pressed = true
	check(_close(colour_of.call(E), sm.STATUS_COL_EMPTY), "the Stars view puts the empty star back")
	check(shown_labels.call(sm._species_boxes).is_empty() and shown_labels.call(sm._intel_boxes).is_empty()
		and shown_labels.call(sm._class_boxes).has("Ours"), "and the alignment list with it")

	print("FAILS: %d" % fails)
	quit()
