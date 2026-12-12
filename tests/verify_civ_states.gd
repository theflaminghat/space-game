extends SceneTree

## Other civilisations come in more states than hostile and friendly.
##
## A polity's TEMPERAMENT is one of four — aggressive, unfriendly, neutral, peaceful — and each
## behaves differently: only the aggressive build an offensive arsenal, the unfriendly ring their
## worlds with lasers and nothing else, neutral and peaceful ones are unarmed; a peaceful system
## allies with anyone, a neutral one only once trading, an unfriendly one never, and an aggressive
## one goes to war over the overture; neutral and unfriendly ones drive a harder bargain.  "Allied"
## is the STANDING an accepted alliance gives, and the map shows it as a state of its own.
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

	# ── Generation: four temperaments, in the shares asked for, each named for what it is ──
	var counts: Dictionary = {}
	var n: int = 0
	var misnamed: int = 0
	for x in range(0, 16):
		for z in range(0, 16):
			for k in range(3):
				var pos := Vector3(x * P.RACE_CELL_LY + k * P.FACTION_CELL_LY, 0, z * P.RACE_CELL_LY)
				var f: Dictionary = P.faction_at(pos, seed_a)
				var a: String = str(f["alignment"])
				counts[a] = int(counts.get(a, 0)) + 1
				n += 1
				if not P.name_matches_alignment(f):
					misnamed += 1
	print("temperaments over %d polities: %s" % [n, counts])
	for t: String in P.TEMPERAMENTS:
		check(int(counts.get(t, 0)) > 0, "some polities are %s" % t)
	check(counts.size() == 4, "and nothing else: %s" % counts)
	check(misnamed == 0, "every polity's name says which it is: %d misnamed" % misnamed)
	var calm: float = float(n - int(counts.get("aggressive", 0)))
	check(absf(float(counts.get("aggressive", 0)) / float(n) - 0.5) < 0.1,
		"the hostile share is still the setup's: %.2f" % (float(counts.get("aggressive", 0)) / float(n)))
	for t2: String in ["unfriendly", "neutral", "peaceful"]:
		var share: float = float(counts.get(t2, 0)) / calm
		check(absf(share - float(P.CALM_SHARES[t2])) < 0.1,
			"%s takes its share of the rest: %.2f vs %.2f" % [t2, share, float(P.CALM_SHARES[t2])])
		# The encyclopedia says the rest split roughly evenly; hold the table to that.
		check(share > 0.2 and share < 0.47, "%s is roughly a third of the rest: %.2f" % [t2, share])
	# No name form is the tail of another temperament's, so a name can only match its own.
	for t3: String in P.TEMPERAMENTS:
		for t4: String in P.TEMPERAMENTS:
			if t3 == t4:
				continue
			for fa: String in P.forms_for(t3):
				for fb: String in P.forms_for(t4):
					check(not (fa % "X").ends_with(fb % "X"),
						"'%s' (%s) does not read as '%s' (%s)" % [fa, t3, fb, t4])
	# Forcing: the setup screen arms the first neighbours, and disarms the rest without making
	# every one of them peaceful — and a forced roll leaves the name where it would have been.
	var forced_calm: Dictionary = {}
	var kept_name: bool = true
	var all_armed: bool = true
	for x2 in range(60):
		var fpos := Vector3(x2 * P.FACTION_CELL_LY, 0, 0)
		var free: Dictionary = P.faction_at(fpos, seed_a)
		var off: Dictionary = P.faction_at(fpos, seed_a, 0.5, 0)
		var on: Dictionary = P.faction_at(fpos, seed_a, 0.5, 1)
		forced_calm[str(off["alignment"])] = true
		all_armed = all_armed and str(on["alignment"]) == "aggressive" and P.name_matches_alignment(on)
		if str(free["alignment"]) != "aggressive":
			kept_name = kept_name and str(free["name"]) == str(off["name"]) \
				and str(free["alignment"]) == str(off["alignment"])
	check(not forced_calm.has("aggressive"), "forced calm is never hostile")
	check(forced_calm.size() == 3, "and still any of the other three: %s" % str(forced_calm.keys()))
	check(all_armed, "forced hostile is hostile, and named so")
	check(kept_name, "forcing a calm polity calm changes nothing about it")
	var none_hostile: bool = true
	for x3 in range(60):
		none_hostile = none_hostile and str(P.faction_at(Vector3(x3 * P.FACTION_CELL_LY, 0, 0),
			seed_a, 0.0)["alignment"]) != "aggressive"
	check(none_hostile, "a sky asked to be unarmed has no hostiles")
	# Breakaway states roll the same four.
	var sp_counts: Dictionary = {}
	var sp_misnamed: int = 0
	for s_i in range(80):
		var sp: Dictionary = P.splinter_of({"race_name": "Thessi", "race_id": "r"},
			Vector3(s_i * P.FACTION_CELL_LY, 0, 0), seed_a, s_i)
		sp_counts[str(sp["alignment"])] = true
		if not P.name_matches_alignment(sp):
			sp_misnamed += 1
	check(sp_counts.size() == 4, "breakaway states come in all four: %s" % str(sp_counts.keys()))
	check(sp_misnamed == 0, "and are named for theirs")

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

	# ── What each temperament fields ──
	var civs: Array = (g.star_factions as Dictionary).keys()
	check(civs.size() >= 4, "the run seeded enough civilisations to test with: %d" % civs.size())
	var S: String = str(civs[0])
	var old_since: float = float(g._alien_since.get(S, 0.0))
	g._alien_since[S] = float(g.year) - 2.0e6
	var arms: Dictionary = {}
	for t5: String in P.TEMPERAMENTS:
		g.star_factions[S] = t5
		arms[t5] = g._alien_infra_at(S, float(g.year))
	print("arms at two million years: %s" % arms)
	check(int(arms["aggressive"]["lasers"]) > 0 and int(arms["aggressive"]["missiles"]) > 0
		and int(arms["aggressive"]["berserkers"]) > 0, "the aggressive build everything")
	check(int(arms["unfriendly"]["lasers"]) > 0, "the unfriendly ring their worlds with lasers")
	check(int(arms["unfriendly"]["missiles"]) == 0 and int(arms["unfriendly"]["berserkers"]) == 0,
		"and build nothing to strike with")
	for t6: String in ["neutral", "peaceful"]:
		check(int(arms[t6]["lasers"]) == 0 and int(arms[t6]["missiles"]) == 0
			and int(arms[t6]["berserkers"]) == 0, "the %s are unarmed" % t6)

	# An unfriendly system at war answers with its lasers; a neutral one has nothing to answer with.
	var saved_factions: Dictionary = (g.star_factions as Dictionary).duplicate()
	var diplo: Dictionary = g.get("_diplo_status")
	for temper: String in ["unfriendly", "neutral"]:
		g.star_factions = {S: temper}
		diplo[S] = "war"
		g.incoming_attacks.clear()
		g._alien_fired.erase(S)
		# The launch roll is seeded on the year, so repeating a call repeats it: one long interval
		# instead, long enough to expect several launches.
		g._launch_alien_attacks(5.0e4)
		var kinds: Dictionary = {}
		for atk: Dictionary in g.incoming_attacks:
			kinds[str(atk.get("kind", ""))] = true
		if temper == "unfriendly":
			check(not g.incoming_attacks.is_empty(), "an unfriendly system at war fires")
			check(kinds.keys() == ["laser"], "and only lasers: %s" % [kinds.keys()])
		else:
			check(g.incoming_attacks.is_empty(), "a neutral system at war has nothing to fire: %d" % g.incoming_attacks.size())
	g.incoming_attacks.clear()
	# Not at war, an unfriendly system starts nothing.
	g.star_factions = {S: "unfriendly"}
	diplo.erase(S)
	g._launch_alien_attacks(5.0e4)
	check(g.incoming_attacks.is_empty(), "an unfriendly system at peace fires nothing")
	g.star_factions = saved_factions
	g._alien_since[S] = old_since

	# ── Who allies ──
	var cases: Array = [
		# temperament, standing before, standing after
		["peaceful", "", "allied"],
		["peaceful", "contact", "allied"],
		["peaceful", "war", "war"],
		["neutral", "", "contact"],
		["neutral", "contact", "contact"],
		["neutral", "trading", "allied"],
		["neutral", "war", "war"],
		["unfriendly", "", "contact"],
		["unfriendly", "trading", "trading"],
		["aggressive", "", "war"],
		["aggressive", "contact", "war"],
	]
	var pid_s: String = str(g.star_polity.get(S, ""))
	for cse: Array in cases:
		g.star_factions[S] = str(cse[0])
		if str(cse[1]) == "":
			diplo.erase(S)
		else:
			diplo[S] = str(cse[1])
		g._resolve_message(S, "ally")
		check(str(diplo.get(S, "")) == str(cse[2]),
			"an alliance overture to a %s system at '%s' leaves it '%s': '%s'" % [
				cse[0], cse[1], cse[2], diplo.get(S, "")])
		# And the record says why: at war is a refusal whatever the temperament.
		var log_s: Array = (g._faction_log.get(pid_s, []) as Array)
		var last: String = str((log_s.back() as Dictionary).get("text", "")) if not log_s.is_empty() else ""
		if str(cse[1]) == "war" and str(cse[0]) != "aggressive":
			check(last.contains("refused") and last.contains("at war"),
				"a %s system at war refuses because of the war: '%s'" % [cse[0], last])
		elif str(cse[2]) != "allied" and str(cse[0]) != "aggressive":
			check(last.contains("declined (%s)" % cse[0]),
				"a %s system declines as itself: '%s'" % [cse[0], last])
	# The old fixed-cache trade: neutral takes it, unfriendly refuses.
	g.star_factions[S] = "neutral"
	diplo.erase(S)
	g._resolve_message(S, "trade")
	check(str(diplo.get(S, "")) == "trading", "a neutral system takes a trade")
	g.star_factions[S] = "unfriendly"
	diplo.erase(S)
	g._resolve_message(S, "trade")
	check(str(diplo.get(S, "")) != "trading", "an unfriendly one refuses the fixed cache")

	# ── Terms of trade ──
	var base: float = float(TradeData.ACCEPT_RATIO["contact"])
	var need_p: float = float(TradeData.assess(1.0, 1.0, "contact", "peaceful", INF)["need"])
	var need_n: float = float(TradeData.assess(1.0, 1.0, "contact", "neutral", INF)["need"])
	var need_u: float = float(TradeData.assess(1.0, 1.0, "contact", "unfriendly", INF)["need"])
	check(is_equal_approx(need_p, base), "a peaceful partner asks the standing's ratio: %.3f" % need_p)
	check(need_n > need_p and need_u > need_n,
		"a neutral one asks more, an unfriendly one more again: %.3f %.3f %.3f" % [need_p, need_n, need_u])
	check(bool(TradeData.assess(1.2, 1.0, "contact", "peaceful", INF)["accept"]),
		"120% of the request is enough for a peaceful partner")
	check(not bool(TradeData.assess(1.2, 1.0, "contact", "unfriendly", INF)["accept"]),
		"but not for an unfriendly one")
	check(str(TradeData.assess(9.0, 1.0, "contact", "aggressive", INF)["reason"]) == "hostile",
		"and a hostile one refuses anything")

	# ── What the map is told ──
	var det: Dictionary = g.get("_detected_aliens")
	var known: Dictionary = g.get("_known_alignments")
	for c in civs:
		det[str(c)] = true
	g.star_factions[S] = "neutral"
	known[S] = true
	diplo[S] = "trading"
	check(str(g._displayed_factions().get(S, "")) == "neutral", "a neutral trading partner shows neutral")
	diplo[S] = "allied"
	check(str(g._displayed_factions().get(S, "")) == "allied", "an ally shows allied")
	diplo[S] = "war"
	check(str(g._displayed_factions().get(S, "")) == "aggressive", "war shows aggressive")
	diplo.erase(S)
	g.star_factions[S] = "unfriendly"
	check(str(g._displayed_factions().get(S, "")) == "unfriendly", "a confirmed unfriendly system shows so")
	check(FI.shown_alignment(2, {"allied": 1}, "neutral") == "allied",
		"a government with an ally is listed allied")
	check(FI.shown_alignment(2, {"trading": 2}, "neutral") == "neutral",
		"a trading one by its temperament")
	check(FI.shown_alignment(2, {"trading": 2}, "unknown") == "peaceful",
		"or peaceful if that was never confirmed")
	for st: String in ["allied", "peaceful", "neutral", "unfriendly", "aggressive"]:
		check(_close(load("res://factions_page.gd").alignment_color(st), sm._status_color_of(false, st)),
			"the politics page colours %s as the map does" % st)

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
