extends SceneTree

## The politics page's Factions tab: the governments the player knows of, and what is known of each.
##
## ── What was wrong ──
##
## There was nowhere to read about another civilisation as a whole. The star map described one
## system at a time; whether two systems answered to the same government, what that government
## had done, and what had passed between it and us lived only in timeline cards, which scroll
## away. Nothing recorded a government's history at all.
##
## ── What is asserted ──
##
## A staged neighbourhood: The Raiders (aggressive) at Alpha Centauri A, The Farmers (peaceful) at
## Alpha Centauri B. Through the game's own paths, in order:
##
## NOTHING IS KNOWN UNSEEN. With neither system detected, nobody is listed.
## A PROBE introduces The Raiders, and its contact confirms their temperament and attitude.
## A SIGNATURE introduces The Farmers; what they are and think of us is unconfirmed until contact.
## AN ALLIANCE OVERTURE is recorded when sent and when answered, and the answer sets the standing.
## A CONQUEST of a seen system is in both records, and the loser's ends with nothing held.
## MISSILES AT US are in the attacker's record and counted inbound.
## OUR STRIKES are in the target's record. A government whose every system is gone stays listed,
## and keeps the traits it was seen to have, although the star records that showed them are
## erased with the systems.
## THE RECORD survives a save and load, and an older save lists its detected governments.
## THE PAGE lists what the report lists, below our own government, and shows the selected
## government's record.
## OUR GOVERNMENT is in every report with its holdings and how the known governments stand with
## it. Selecting it shows its name in a field: a new name typed there is Game's at once and heads
## the list, a blank one keeps the old, and the name survives a save and a new game resets it.
## THE READOUT states a figure only once the view resolves it, and the record keeps the newest forty.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const S1: String = "Alpha Centauri A"
const S2: String = "Alpha Centauri B"

func _texts(rec: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in rec.get("log", []):
		out.append(str(e["text"]))
	return out

func _has_line(lines: Array, start: String) -> bool:
	for l: String in lines:
		if l.begins_with(start):
			return true
	return false

func _detail(g: Node, pid: String) -> Dictionary:
	return (g.faction_report(pid, false) as Dictionary)["detail"]

func _run() -> void:
	seed(20261128)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	g.set_process(false)
	# Loaded, not named: faction_intel.gd reaches the UISound autoload, and naming its class here
	# compiled it before autoloads existed — broken for the whole run, timeline and all.
	var FI: GDScript = load("res://faction_intel.gd")
	var rt: Node = root.get_node("ResearchTree")
	rt.resources["energy"] = 1.0e15

	# ── The neighbourhood ──
	g.star_polity = {S1: "A", S2: "B"}
	g.star_factions = {S1: "aggressive", S2: "peaceful"}
	g._factions = {
		"A": {"id": "A", "name": "The Raiders", "alignment": "aggressive", "race_name": "Raiders"},
		"B": {"id": "B", "name": "The Farmers", "alignment": "peaceful", "race_name": "Farmers"},
	}
	g._alien_since = {S1: float(g.year) - 1.0e8, S2: float(g.year)}
	g._detected_aliens = {}
	g._known_alignments = {}
	g._diplo_status = {}
	g._faction_known = {}
	g._faction_log = {}
	g.incoming_attacks = []
	check(((g.faction_report() as Dictionary)["list"] as Array).is_empty(),
		"nothing detected, nobody listed")

	# ── A probe introduces The Raiders ──
	g.probe_missions = [{"target": S1, "start_year": float(g.year), "end_year": float(g.year)}]
	g._check_probe_arrivals()
	var a: Dictionary = _detail(g, "A")
	check(not a.is_empty() and str(a["temperament"]) == "aggressive" and str(a["attitude"]) == "hostile",
		"a probe's contact confirms what they are and what they think of us: %s / %s" % [
			str(a.get("temperament", "")), str(a.get("attitude", ""))])
	var a_lines: Array = _texts(a)
	check(not a_lines.is_empty() and str(a_lines[a_lines.size() - 1]).begins_with("Probe arrived at %s" % S1),
		"and the first line of their record is the probe: %s" % str(a_lines))
	check(_has_line(a_lines, "Confirmed at %s: aggressive, and hostile toward us" % S1),
		"then the confirmation: %s" % str(a_lines))

	# ── A signature introduces The Farmers ──
	g._note_detected(S2, "Signature detected at %s (%.1f ly)." % [S2, g._star_distance_ly(S2)])
	var b: Dictionary = _detail(g, "B")
	check(str(b.get("temperament", "")) == "unknown" and str(b.get("attitude", "")) == "unknown",
		"a signature alone does not say what they are, or what they think of us")
	check(float(b.get("since", -1.0)) == float(g.year), "known since this year")
	var list: Array = (g.faction_report() as Dictionary)["list"]
	check(list.size() == 2, "two governments listed: %d" % list.size())

	# ── An alliance overture, sent and answered ──
	g._on_message_requested(S2, "ally")
	check(_has_line(_texts(_detail(g, "B")), "Alliance overture sent to %s" % S2), "the overture is recorded")
	g.year += int(ceil(2.0 * g._star_distance_ly(S2))) + 1
	g._check_message_arrivals()
	b = _detail(g, "B")
	var b_lines: Array = _texts(b)
	check(_has_line(b_lines, "Reply from %s: alliance accepted" % S2), "and its answer: %s" % str(b_lines))
	check(str(b["temperament"]) == "peaceful" and str(b["attitude"]) == "friendly",
		"which confirms what they are: %s / %s" % [b["temperament"], b["attitude"]])
	check(int((b["standing"] as Dictionary).get("allied", 0)) == 1, "and makes them allies")

	# ── A conquest the player can see ──
	g._alien_wars(1.0e6)
	check(str(g.star_polity.get(S2, "")) == "A", "the raiders take the farmers' system")
	check(_has_line(_texts(_detail(g, "A")), "Took %s from The Farmers" % S2), "in the winner's record")
	b_lines = _texts(_detail(g, "B"))
	check(_has_line(b_lines, "Lost %s to The Raiders" % S2), "and the loser's")
	check(str(b_lines[0]) == "Systems held: 0.", "which ends with nothing held: %s" % str(b_lines[0]))

	# ── Missiles at us ──
	g._launch_alien_attacks(1.0e6)
	check(not g.incoming_attacks.is_empty(), "the raiders fire on us")
	a = _detail(g, "A")
	check(_has_line(_texts(a), "1 relativistic missile launched at Earth from %s" % S1)
		or _has_line(_texts(a), "1 laser pulse launched at Earth from %s" % S1)
		or _has_line(_texts(a), "1 berserker seed launched at Earth from %s" % S1),
		"each launch is in their record: %s" % str(_texts(a).slice(0, 3)))
	check(int(a["inbound"]) == g.incoming_attacks.size(), "and counted inbound: %d" % int(a["inbound"]))

	# ── Our strikes ──
	for star: String in [S1, S2]:
		g.interstellar_attacks.append({"target": star, "kind": "missile",
			"start_year": float(g.year), "end_year": float(g.year)})
	g._check_interstellar_attacks()
	a = _detail(g, "A")
	check(_has_line(_texts(a), "1 relativistic missile reached %s" % S1), "our strike is in their record")
	check((a["systems"] as Array).is_empty(), "their systems are gone")
	check(str(a["temperament"]) == "aggressive" and str(a["attitude"]) == "hostile",
		"and they are still known to be aggressive and hostile, though the star records went with the systems")
	list = (g.faction_report() as Dictionary)["list"]
	check(list.size() == 2, "both governments are still listed")
	for row: Dictionary in list:
		check(FI.shown_alignment(int(row["n"]), row["standing"], str(row["attitude"])) == "gone",
			"%s is drawn as gone" % str(row["name"]))

	# ── Kept across a save, and filled in for an older one ──
	g.player_faction_name = "The Saved Republic"
	var known_before: String = JSON.stringify(g._faction_known)
	var log_before: String = JSON.stringify(g._faction_log)
	var path: String = "user://saves/verify_factions_tab.json"
	g.save_game(path)
	g._faction_known = {}
	g._faction_log = {}
	g.load_game(path)
	for _i in range(3): await process_frame
	g.set_process(false)
	check(JSON.stringify(g._faction_known) == known_before, "who is known survives a save")
	check(g.player_faction_name == "The Saved Republic", "and so does our government's name: %s"
		% g.player_faction_name)
	check(JSON.stringify(g._faction_log) == log_before and not g._faction_log.is_empty(),
		"and so does every record")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	g._detected_aliens = {S2: true}
	g.star_factions[S2] = "aggressive"
	g._known_alignments = {S2: true}
	g._faction_known = {}
	g._migrate_faction_known()
	check(g._faction_known.has("A") and bool((g._faction_known["A"] as Dictionary)["aligned"]),
		"an older save lists the governments it has detected")

	# ── The page ──
	g.sidebar.hide_all()
	g.sidebar._toggle_panel(g.politics_page)
	g.politics_page.show_factions()
	for _i in range(3): await process_frame
	check(g.politics_page.factions_visible(), "the Factions tab is showing")
	var page = g.politics_page._factions
	check(page._list.item_count == ((g.faction_report() as Dictionary)["list"] as Array).size() + 1,
		"it lists what the report lists, and ours: %d" % page._list.item_count)
	check(page._ids[0] == FI.PLAYER_ID and page._list.get_item_text(0).begins_with("The Saved Republic"),
		"ours heads the list: %s" % page._list.get_item_text(0))
	page.select("B")
	for _i in range(2): await process_frame
	var texts: Array = []
	for n: Node in page._detail.find_children("*", "Label", true, false):
		texts.append((n as Label).text)
	check(texts.has("The Farmers"), "selecting a government shows it")
	check(texts.has("Temperament:") and texts.has("Attitude to us:"),
		"with its two traits on lines of their own")
	check(texts.has("Lost %s to The Raiders." % S2), "with its record")

	# ── The readout and the cap ──
	var half: Dictionary = FI.readout({"detail": 0.6, "dyson": 0.5, "telescopes": 3, "lasers": 2})
	check(str(half["dyson"]) == "50%" and str(half["telescopes"]) == "3" and str(half["lasers"]) == "unknown",
		"a figure is stated only once the view resolves it: %s" % str(half))
	var probed: Dictionary = FI.readout({"detail": 0.0, "probed": true, "berserkers": 4})
	check(str(probed["berserkers"]) == "4", "and a probe states everything")
	for i in range(FI.LOG_CAP + 10):
		g._chronicle("B", "line %d" % i)
	var kept: Array = g._faction_log["B"]
	check(kept.size() == FI.LOG_CAP and str(kept[kept.size() - 1]["text"]) == "line %d" % (FI.LOG_CAP + 9),
		"the record keeps the newest %d" % FI.LOG_CAP)

	# ── Our own government ──
	g.player_faction_name = FI.DEFAULT_PLAYER_NAME
	g.colonized_stars = [S1]
	g._diplo_status = {S2: "allied"}
	var mine: Dictionary = (g.faction_report() as Dictionary)["player"]
	check(str(mine["name"]) == FI.DEFAULT_PLAYER_NAME and str(mine["race"]) == "Humanity",
		"every report carries our government: %s" % str(mine))
	check(int(mine["colonies"]) == 1 and float(mine["population"]) > 0.0,
		"with what it holds: %s" % str(mine))
	check(int((mine["standing"] as Dictionary).get("allied", 0)) == 1 \
		and int(mine["known"]) == ((g.faction_report() as Dictionary)["list"] as Array).size(),
		"and how the governments it knows stand with it: %s" % str(mine))
	check(((g.faction_report(FI.PLAYER_ID) as Dictionary)["detail"] as Dictionary).is_empty(),
		"selecting ours asks for no other government's detail")
	page.select(FI.PLAYER_ID)
	for _i in range(2): await process_frame
	check(page.selected_id() == FI.PLAYER_ID, "ours stays selected across a report")
	check(page._name_row.visible and page._name_edit.text == FI.DEFAULT_PLAYER_NAME,
		"its name is in an editable field: '%s'" % page._name_edit.text)
	texts = []
	for n: Node in page._detail.find_children("*", "Label", true, false):
		texts.append((n as Label).text)
	check(texts.has("Population:") and texts.has("Allied:"), "with what it holds and its allies")
	page.rename_player("  The Free Commonwealth  ")
	for _i in range(2): await process_frame
	check(g.player_faction_name == "The Free Commonwealth", "a new name is Game's: %s" % g.player_faction_name)
	check(page._list.get_item_text(0).begins_with("The Free Commonwealth"), "and heads the list")
	page.rename_player("   ")
	for _i in range(2): await process_frame
	check(g.player_faction_name == "The Free Commonwealth" and page._name_edit.text == "The Free Commonwealth",
		"a blank name keeps the old one")
	check(g.set_player_faction_name("x".repeat(200)).length() == FI.PLAYER_NAME_MAX,
		"a name is cut to %d characters" % FI.PLAYER_NAME_MAX)
	page.select("B")
	for _i in range(2): await process_frame
	check(not page._name_row.visible, "another government's page has no name field")
	g.start_new_game()
	check(g.player_faction_name == FI.DEFAULT_PLAYER_NAME, "a new game starts with the default name")

	print("FAILS: %d" % fails)
	quit()
