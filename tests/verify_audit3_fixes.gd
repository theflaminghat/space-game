extends SceneTree

## What the December 2026 bug audit found in play, each held to its fix.  The night sky's white
## dwarfs are checked in verify_star_sky.gd.
##
## ── What was wrong ──
##
## DOCTRINE FREEZE. A first-strike doctrine asked _attack_in_flight of every civilisation it had
## found, and that walked every strike in the air.  With twelve thousand found and a strike on its
## way to each, one year's tick took eighteen seconds, and the game stopped at 1 000× to 100 000×.
## A doctrine short of energy was refused by every one of them, every tick, a star lookup apiece.
##
## CONQUERED ACCOUNTS. The alliance's account against a system, and our doctrine's grudge, stayed
## on the star when another government took it: the conqueror was struck for what the old one
## did, and our answer recorded it as the one we struck first, so its own attacks went unpunished.
## A wiped system's account closed only when the next pass noticed, after a polity could resettle it.
##
## OLD GRUDGES. A save from before who-struck-first was kept had no record of it, and the doctrine's
## first answer to each grudge recorded us as the aggressor.
##
## ALLIED OVERTURE. An overture to a neutral ally was declined: it is no longer "trading", and the
## reply said it would take no side.
##
## SWALLOWED WORLDS. A load re-hid the bodies taken apart but not the planets the Sun had swallowed.
##
## OBSERVATION RANGE. The reach the telescopes and colonies had resolved was not saved, and a load
## worked it out from what was held then.
##
## LASER CHARGE. The array's charge was stamped with the year, so on New Year's Day a rock was met
## by a year of the grid's output on top of the charge it had already drawn, day by day.  Only a
## grid making less than a shot a day could tell.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const SAVE := "user://saves/audit3_fixes.json"
const OLD  := "user://saves/audit3_fixes_old.json"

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

## A government of our own making, holding `star`.
func _polity(g: Node, id: String, alignment: String, star: String) -> void:
	g._factions[id] = {"id": id, "name": id.capitalize(), "alignment": alignment,
		"race_id": "auditors", "race_name": "Auditors"}
	g._attach_star_to_polity(star, id)

func _account(g: Node) -> Dictionary:
	return {"year": float(g.year), "act": "fired on Earth", "acts": 1, "attempts": 0,
		"next": float(g.year)}

func _titles(g: Node) -> Array:
	var out: Array = []
	for n: Dictionary in g._pending_event_notifications:
		out.append(str(n.get("title", "")))
	return out

func _run() -> void:
	seed(20261212)
	var g: Node = await _enter()
	_doctrine(g)
	_accounts(g)
	_overture(g)
	_laser(g)
	await _saves(g)
	await _stock()
	print("FAILS: %d" % fails)
	quit()


func _doctrine(g: Node) -> void:
	var rt: Node = root.get_node("ResearchTree")
	rt.force_unlock("relativistic_navigation")
	g.compound_inventory["earth"]["Missile"] = 100000.0
	# Real catalogue stars, so every launch has a distance to plan for and is refused on energy
	# alone, the way a doctrine short of power is.
	var targets: Array = []
	for s: Dictionary in g.sidebar.star_map.all_stars():
		if (s["pos"] as Vector3).length() > 1.0e-3 and not g.star_factions.has(str(s["name"])):
			targets.append(str(s["name"]))
		if targets.size() >= 4000:
			break
	check(targets.size() >= 2000, "enough stars to stand in for a late game: %d" % targets.size())
	g.contact_doctrine = "dark_forest"
	for s: String in targets:
		g.star_factions[s] = "neutral"
		g._detected_aliens[s] = true
		g.interstellar_attacks.append({"target": s, "kind": "missile",
			"start_year": float(g.year), "end_year": float(g.year) + 100.0})

	# ── Every one under fire: nothing to do, and it must not take long to find that out ──
	var t: int = Time.get_ticks_msec()
	g._apply_doctrine()
	var ms: int = Time.get_ticks_msec() - t
	check(ms < 300, "with %d civilisations under fire the doctrine decides in %d ms" % [targets.size(), ms])
	check(g.interstellar_attacks.size() == targets.size(), "and fires nothing more: %d in flight" % g.interstellar_attacks.size())

	# ── None under fire and no energy: refused a few times, then left for next year ──
	g.interstellar_attacks.clear()
	rt.resources["energy"] = 0.0
	t = Time.get_ticks_msec()
	g._apply_doctrine()
	ms = Time.get_ticks_msec() - t
	check(g.interstellar_attacks.is_empty(), "nothing leaves without the energy to send it")
	check(ms < 300, "and a doctrine that cannot pay stops asking: %d ms over %d systems" % [ms, targets.size()])
	check(float(g.compound_inventory["earth"]["Missile"]) == 100000.0, "no missile was spent on a refusal")

	# ── Affordable: it fires, and a neutral struck first is at war ──
	for s: String in targets.slice(3):
		g.star_factions.erase(s)
		g._detected_aliens.erase(s)
	rt.resources["energy"] = 1.0e40
	g._apply_doctrine()
	var hit: Dictionary = {}
	for a: Dictionary in g.interstellar_attacks:
		hit[str(a["target"])] = true
	check(hit.size() == 3, "each of three found is fired on once: %s" % str(hit.keys()))
	var war: int = 0
	for s: String in targets.slice(0, 3):
		if str(g._diplo_status.get(s, "")) == "war":
			war += 1
	check(war == 3, "and is at war after a first strike: %d of 3" % war)
	g._apply_doctrine()
	check(g.interstellar_attacks.size() == hit.size(), "a second pass fires nothing at a system already under fire")

	for s: String in targets.slice(0, 3):
		g.star_factions.erase(s)
		g._detected_aliens.erase(s)
		g._diplo_status.erase(s)
	g.interstellar_attacks.clear()
	g.contact_doctrine = "tit_for_tat"


func _accounts(g: Node) -> void:
	# ── Conquest: what was owed by the old government is not owed by the new ──
	_polity(g, "audit_a", "neutral", "Audit T")
	_polity(g, "audit_b", "aggressive", "Audit S")
	g._punish_owed["Audit T"] = _account(g)
	g._grudges["Audit T"] = 2
	g._conquer_system("Audit T", "Audit S", "audit_b")
	check(str(g.star_polity.get("Audit T", "")) == "audit_b", "the conqueror holds the system")
	check(not g._punish_owed.has("Audit T"), "and the alliance stands down from the old holder's account")
	check(not g._grudges.has("Audit T"), "and our doctrine owes the new holder nothing")

	# ── Wiped: the account closes with the system, not on the next pass ──
	g._punish_owed["Audit S"] = _account(g)
	g._wipe_system("Audit S")
	check(not g._punish_owed.has("Audit S"), "a wiped system's account is closed at once")

	# ── Punished: an allied strike that gets through still says so ──
	_polity(g, "audit_c", "aggressive", "Audit U")
	g._punish_owed["Audit U"] = _account(g)
	g.allied_strikes = [{"by": "Audit Ally", "target": "Audit U",
		"start_year": float(g.year) - 10.0, "end_year": float(g.year)}]
	g._pending_event_notifications.clear()
	g._check_allied_strikes()
	check(not g.star_factions.has("Audit U"), "the strike removed the offender")
	check(not g._punish_owed.has("Audit U"), "and settled the account")
	check(_titles(g).has("Punished: Audit U"), "and is announced as punishment: %s" % str(_titles(g)))
	for s: String in ["Audit T", "Audit S", "Audit U"]:
		g.star_factions.erase(s)
		g.star_polity.erase(s)


func _overture(g: Node) -> void:
	_polity(g, "audit_n", "neutral", "Audit N")
	g._diplo_status["Audit N"] = "allied"
	g._pending_event_notifications.clear()
	g._resolve_message("Audit N", "ally")
	check(str(g._diplo_status.get("Audit N", "")) == "allied", "a neutral ally stays allied")
	var said: String = ""
	for n: Dictionary in g._pending_event_notifications:
		said += str(n.get("desc", ""))
	check("reaffirms" in said and not "declines" in said, "and says so: %s" % said)
	g.star_factions.erase("Audit N")
	g.star_polity.erase("Audit N")
	g._diplo_status.erase("Audit N")


func _laser(g: Node) -> void:
	# One shot's charge is less than a day of an ordinary grid's output, so the amount credited
	# says nothing here: the days it is credited for are what was wrong, and are what is checked.
	root.get_node("ResearchTree").resources["energy"] = 0.0
	var y: int = g.year
	g.month = 11
	g.day = 30
	g._charge_lasers()
	check(g._laser_charged_year > float(y) + 0.99, "the charge stands at 31 December: %s" % g._laser_charged_year)
	# New Year's Day: a rock found now is met by a day of the grid's output, not a year of it.
	var days: float = (float(y + 1) - g._laser_charged_year) * 365.25
	check(days > 0.0 and days <= 1.5, "a rock on New Year's Day is credited a day's charge: %s days" % days)
	g.month = 0
	g.day = 0


func _saves(g: Node) -> void:
	var SM: GDScript = load("res://StarMapPanel.gd")
	# ── Swallowed worlds and the observed reach go into the save ──
	g._engulfed_planets = {"mercury": true, "venus": true}
	SM.set_observation_range(1234.0)
	check(g.save_game(SAVE), "saved")
	var g2: Node = await _enter(SAVE)
	var planets: Node = g2.get_node("WorldRoot/Planets")
	for p: String in ["mercury", "venus"]:
		var n: Node3D = planets.get_node_or_null(p)
		check(n != null and not n.visible, "%s, swallowed by the Sun, stays gone after a load" % p)
	var earth: Node3D = planets.get_node_or_null("earth")
	check(earth != null and earth.visible, "and Earth is still drawn")
	check(SM.observation_range_reached() >= 1234.0 - 0.5,
		"the reach resolved before the save is resolved after it: %s ly" % SM.observation_range_reached())

	# ── An older save: who struck first is worked out from who is still owed an answer ──
	var old: Dictionary = _read(SAVE)
	old.erase("first_hostile")
	old["grudges"] = {"Audit G": 1}
	_write(OLD, old)
	g2.load_game(OLD)
	check(str(g2._first_hostile.get("Audit G", "")) == "them",
		"a system owed an answer in an old save struck first: %s" % str(g2._first_hostile))
	old["first_hostile"] = {"Audit G": "us"}
	_write(OLD, old)
	g2.load_game(OLD)
	check(str(g2._first_hostile.get("Audit G", "")) == "us", "a save that knows who struck first is believed")


## A sandbox-sized stockpile: more of an item than int64 holds once it is added up over the
## worlds.  int() of it wrapped negative, and the launch buttons all said there were none.
func _stock() -> void:
	var g: Node = await _enter()
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		root.get_node("ResearchTree").force_unlock(str(n.id))
	for item: String in ["VNProbe", "Missile", "Berserker"]:
		g._planet_inv(g.HOME_WORLD)[item] = 1.0e19
	root.get_node("ResearchTree").resources["energy"] = 1.0e40
	g.sidebar.show_star_map()
	for _i in range(3):
		await process_frame
	g.refresh_star_map()
	var sm: Node = g.sidebar.star_map
	check(sm.focus_star("Barnard's Star"), "Barnard's Star is on the map")
	check(not sm._vn_btn.disabled, "1e19 von Neumann probes can seed one: %s" % sm._vn_btn.tooltip_text)
	check(not sm._missile_btn.disabled, "1e19 missiles can fire: %s" % sm._missile_btn.text)
	check(not sm._berserker_btn.disabled, "1e19 berserkers can launch: %s" % sm._berserker_btn.text)
	var before: int = g.interstellar_missions.size()
	sm._open_action_dialog("vnprobe", "Barnard's Star")
	sm._on_dialog_confirm()
	check(g.interstellar_missions.size() == before + 1, "and the probe leaves")
