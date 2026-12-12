extends SceneTree

## A monkey: the sandbox save played by random hands, across the eras.
##
## Every action is one the UI or a standing rule can send, with arguments the UI could give it,
## so a script error here is a bug a player can reach.  A script error only abandons the function
## it is in and play goes on, so nothing else in the suite would report one: each is logged here
## against the action that was running when it was raised.
##
## MONKEY_SEED picks the hands (default 1); MONKEY_STEPS how many actions (default 900);
## MONKEY_START=new starts from a fresh game rather than the sandbox; MONKEY_LOAD=<path> from a
## save, staying in its era; MONKEY_TRACE=1 prints each action before it runs, and slow frames.
##
## tests/run.sh skips it: a run takes many minutes.

class ErrLog extends Logger:
	var action: String = ""
	var seen: Dictionary = {}      # "file:line msg" -> {count, msg, action, trace}
	var engine: Dictionary = {}    # engine errors raised from script code, same shape
	var mutex := Mutex.new()
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, script_backtrace: Array[ScriptBacktrace]) -> void:
		var msg: String = rationale if rationale != "" else code
		var into: Dictionary
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			into = seen
		elif error_type == Logger.ERROR_TYPE_ERROR and not script_backtrace.is_empty() \
				and not msg.contains("material"):
			into = engine
		else:
			return
		var key: String = "%s:%d %s" % [file, line, msg.left(80)]
		mutex.lock()
		if not into.has(key):
			var trace: String = ""
			if not script_backtrace.is_empty():
				trace = script_backtrace[0].format(4, 4)
			into[key] = {"count": 0, "msg": msg, "action": action, "fn": function, "trace": trace}
		into[key]["count"] = int(into[key]["count"]) + 1
		mutex.unlock()
	func _log_message(_message: String, _error: bool) -> void:
		pass

var g: Node
var ss: Node
var rt: Node
var rng := RandomNumberGenerator.new()
var elog := ErrLog.new()
var bnames: Array = []
var stars: Array = []
var save_path := "user://saves/monkey.json"
var counts: Dictionary = {}
var trace: bool = OS.get_environment("MONKEY_TRACE") != ""
# Loaded once the scene is up: naming a class_name type that leans on an autoload from a --script
# runner compiles it before the autoloads exist, and the broken script is what the game then gets.
var SM: GDScript
var PD: GDScript
var DD: GDScript
var TD: GDScript
var RD: GDScript
var MD: GDScript
var AP: GDScript

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(20260927)
	var mseed: int = int(OS.get_environment("MONKEY_SEED")) if OS.get_environment("MONKEY_SEED") != "" else 1
	var steps: int = int(OS.get_environment("MONKEY_STEPS")) if OS.get_environment("MONKEY_STEPS") != "" else 900
	rng.seed = mseed
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	g = current_scene
	ss = root.get_node("SolarSystem")
	rt = root.get_node("ResearchTree")
	SM = load("res://StarMapPanel.gd")
	PD = load("res://politics_data.gd")
	DD = load("res://doctrine.gd")
	TD = load("res://trade_data.gd")
	RD = load("res://recipes.gd")
	MD = load("res://missions.gd")
	AP = load("res://AutomationPanel.gd")

	for b: Dictionary in load("res://buildings.gd").all():
		bnames.append(str(b["name"]))

	# MONKEY_START=new plays a fresh 1945 run instead, where most actions are refused for want of
	# research or stock: the refusal paths and the early economy, rather than the deep end.
	var SB: GDScript = load("res://sandbox_save.gd")
	SB.write("user://saves/monkey_sandbox.json")
	OS.add_logger(elog)
	if OS.get_environment("MONKEY_LOAD") != "":
		elog.action = "load " + OS.get_environment("MONKEY_LOAD")
		g.load_game(OS.get_environment("MONKEY_LOAD"))
		g.save_game(save_path)
	elif OS.get_environment("MONKEY_START") == "new":
		g.save_game("user://saves/monkey_sandbox.json")   # what a game over goes back to
	else:
		elog.action = "load sandbox"
		g.load_game("user://saves/monkey_sandbox.json")
	await _frames(10)

	# The eras: how far the clock is pushed after each block of actions, the way a fast-mode
	# frame pushes it (Game._process): the year moves, then the fast tick catches up.
	var eras: Array = [0, 30, 300, 5000, 200_000, 3_000_000, 40_000_000]
	if OS.get_environment("MONKEY_LOAD") != "":
		eras = [0]                   # stay in the era the save is in
	var per_era: int = maxi(1, steps / eras.size())
	var n: int = 0
	for jump: int in eras:
		if jump > 0:
			elog.action = "era jump +%d" % jump
			g.year += jump
			g.month = 0
			g.day = 0
			g._update_timescale()
			g._on_years_advanced_fast(jump)
			await _frames(20)
		_refresh_stars()
		for _i in range(per_era):
			n += 1
			if g.game_over:
				elog.action = "reload after game over"
				g.load_game(save_path if FileAccess.file_exists(save_path)
					else "user://saves/monkey_sandbox.json")
				await _frames(5)
			_act()
			await _frames(2 if n % 20 else 40)
		print("era +%d done: year %d, %d stars known, %d script error sites so far" % [
			jump, g.year, stars.size(), elog.seen.size()])

	OS.remove_logger(elog)
	print("actions: ", counts)
	for key: String in elog.seen:
		var e: Dictionary = elog.seen[key]
		print("SCRIPT ERROR x%d during [%s]: %s\n    %s" % [e["count"], e["action"], e["msg"], e["trace"]])
	for key: String in elog.engine:
		var e: Dictionary = elog.engine[key]
		print("ENGINE ERROR x%d during [%s]: %s\n    %s" % [e["count"], e["action"], e["msg"], e["trace"]])
	print("FAILS: %d" % (elog.seen.size() + elog.engine.size()))
	quit()


## Let the tree run, clearing whatever an event card paused.
func _frames(k: int) -> void:
	for _i in range(k):
		ss.paused = false
		ss.ui_paused = false
		paused = false
		var t: int = Time.get_ticks_msec()
		await process_frame
		var took: int = Time.get_ticks_msec() - t
		if trace and took > 1000:
			print("SLOW FRAME %d ms after [%s] year %d" % [took, elog.action, g.year])
		# MONKEY_SLOW_SAVE=<path>: keep the state a frame this slow came out of, and stop there.
		if took > 5000 and OS.get_environment("MONKEY_SLOW_SAVE") != "":
			g.save_game(OS.get_environment("MONKEY_SLOW_SAVE"))
			print("SLOW STATE SAVED: %d ms frame at year %d" % [took, g.year])
			print("FAILS: 0")
			quit()
			return


func _refresh_stars() -> void:
	var s: Dictionary = {}
	for k in g.star_factions:
		s[str(k)] = true
	for k in g._detected_aliens:
		s[str(k)] = true
	for k in g.colonized_stars:
		s[str(k)] = true
	var all: Array = SM.all_stars()
	for i in range(mini(40, all.size())):
		s[str((all[rng.randi() % all.size()] as Dictionary).get("name", ""))] = true
	s.erase("")
	stars = s.keys()


func _pick(a: Array) -> Variant:
	return a[rng.randi() % a.size()] if not a.is_empty() else null


func _world() -> String:
	var ends: Array = g.launch_endpoints()
	return str((_pick(ends) as Array)[1]) if not ends.is_empty() else "earth"


func _standing(w: String) -> String:
	var roster: Array = g.planet_buildings.get(w, [])
	return str(_pick(roster)) if not roster.is_empty() else ""


func _act() -> void:
	var kinds: Array = ["build", "build", "upgrade", "demolish", "active", "policy", "launch",
		"launch", "weapon", "weapon", "message", "probe", "compute", "doctrine", "thruster",
		"select", "page", "view", "speed", "save_load", "lineage", "threat", "keep", "dump",
		"rule", "rule", "trade", "focus", "production", "production"]
	var kind: String = _pick(kinds)
	counts[kind] = int(counts.get(kind, 0)) + 1
	var w: String = _world()
	var star: String = str(_pick(stars)) if not stars.is_empty() else ""
	elog.action = "%s @ year %d" % [kind, g.year]
	if trace:
		print("ACT %s w=%s star=%s" % [elog.action, w, star])
	match kind:
		"build":
			var b: String = _pick(bnames)
			elog.action += " %s on %s" % [b, w]
			g._on_build_requested(w, b, rng.randi_range(1, 3))
		"upgrade":
			var b: String = _standing(w)
			if b != "":
				elog.action += " %s on %s" % [b, w]
				g._on_upgrade_requested(w, b, 1)
		"demolish":
			var b: String = _standing(w)
			if b != "":
				elog.action += " %s on %s" % [b, w]
				g._on_demolish_requested(w, b, rng.randi_range(1, 2))
		"active":
			var b: String = _standing(w)
			if b != "":
				elog.action += " %s on %s" % [b, w]
				g._on_active_changed(w, b, rng.randi_range(0, 4))
		"policy":
			var p: Dictionary = _pick(PD.POLICIES)
			elog.action += " " + str(p["id"])
			if str(p["type"]) == "toggle":
				g._on_policy_changed(str(p["id"]), rng.randf() < 0.5)
			else:
				var lo: float = float(p["min"])
				var hi: float = float(p["max"])
				var st: float = float(p.get("step", 1.0))
				g._on_policy_changed(str(p["id"]), lo + st * float(rng.randi_range(0, int((hi - lo) / st))))
		"launch":
			_launch_from_panel()
		"weapon":
			if star == "":
				return
			var which: int = rng.randi_range(0, 2)
			elog.action += " %d at %s" % [which, star]
			match which:
				0: g._on_laser_requested(star, float(rng.randi_range(1, 10)))
				1: g._on_missile_requested(star, 1.0 + rng.randf() * 0.5, 9.81 * rng.randf_range(1.0, 100.0), rng.randi_range(1, 5))
				2: g._on_berserker_requested(star, 1.0 + rng.randf() * 0.5, 9.81 * rng.randf_range(1.0, 100.0), rng.randi_range(1, 5))
		"message":
			if star != "":
				var mk: String = _pick(g.MESSAGE_NAMES.keys())
				elog.action += " %s to %s" % [mk, star]
				g._on_message_requested(star, mk)
		"probe":
			if star == "":
				return
			var which: int = rng.randi_range(0, 2)
			elog.action += " %d to %s" % [which, star]
			match which:
				0: g._on_probe_requested(star, 1.0 + rng.randf() * 0.2, 9.81 * rng.randf_range(1.0, 50.0))
				1: g._on_colonize_requested(star, 1.0 + rng.randf() * 0.2, 9.81 * rng.randf_range(1.0, 50.0))
				2:
					var m: Dictionary = _pick(DD.PROBE_MISSIONS)
					var d: Dictionary = _pick(DD.DOCTRINES)
					g._on_vn_probe_requested(star, 1.0 + rng.randf() * 0.2, 9.81 * rng.randf_range(1.0, 50.0),
						str(m.get("id", DD.DEFAULT_MISSION)), str(d.get("id", DD.DEFAULT_ID)))
		"compute":
			var tracks: Array = g.compute_alloc.keys()
			if not tracks.is_empty():
				g._on_compute_alloc_changed(str(_pick(tracks)), "human" if rng.randf() < 0.5 else "ai", rng.randf())
		"doctrine":
			g._on_doctrine_changed(str((_pick(DD.DOCTRINES) as Dictionary).get("id", DD.DEFAULT_ID)))
		"thruster":
			if star != "":
				g.aim_star_thruster(star)
		"select":
			elog.action += " " + w
			g.select_planet(w)
		"page":
			var pages: Array = ["_on_research_pressed", "_on_launches_pressed", "_on_evolution_pressed",
				"_on_statistics_pressed", "_on_timeline_pressed", "_on_politics_pressed",
				"_on_achievements_pressed", "_on_compute_pressed", "_on_starmap_pressed",
				"_on_galaxy_map_pressed", "_on_automation_pressed"]
			var pg: String = _pick(pages)
			elog.action += " " + pg
			if g.sidebar.has_method(pg):
				g.sidebar.call(pg)
		"view":
			if g.sidebar.star_map != null:
				var v: Dictionary = _pick(SM.VIEWS)
				g.sidebar.star_map.set_view(str(v["id"]))
		"speed":
			g.set_speed_tier(rng.randi_range(0, g.unlocked_speed_tiers()))
		"save_load":
			g.save_game(save_path)
			g.load_game(save_path)
		"lineage":
			if star != "":
				g._on_lineage_requested(star)
		"threat":
			if not g._pending_threat.is_empty():
				var h: String = _pick(["_on_threat_divert", "_on_threat_accept", "_on_threat_fire"])
				elog.action += " " + h
				g.call(h)
		"keep":
			g.select_planet(w)
			var cs: Array = (g.compound_inventory.get(w, {}) as Dictionary).keys()
			if not cs.is_empty():
				g._on_inventory_keep(str(_pick(cs)), -1.0 if rng.randf() < 0.3 else rng.randf() * 1.0e12)
		"dump":
			g.select_planet(w)
			var cs: Array = (g.compound_inventory.get(w, {}) as Dictionary).keys()
			if not cs.is_empty():
				g._on_inventory_dump(str(_pick(cs)), rng.randf() * 1.0e12)


		"rule":
			_add_rule()
		"trade":
			if star == "":
				return
			var tws: Array = g._trade_worlds()
			var vals: Dictionary = TD.values(g)
			if tws.is_empty() or vals.is_empty():
				return
			var tw: String = str((_pick(tws) as Array)[1])
			var offer: Dictionary = {str(_pick(vals.keys())): rng.randf() * 1.0e12}
			var request: Dictionary = {str(_pick(vals.keys())): rng.randf() * 1.0e12}
			elog.action += " %s from %s: %s for %s" % [star, tw, str(offer), str(request)]
			g.propose_trade(star, tw, offer, request)
		"focus":
			var cs: Array = (g.compound_inventory.get(w, {}) as Dictionary).keys()
			var wts: Dictionary = {}
			if rng.randf() > 0.2:
				var tot: float = 0.0
				for c in cs:
					wts[str(c)] = rng.randf()
					tot += float(wts[str(c)])
				for c in wts:
					wts[c] = float(wts[c]) / maxf(tot, 1.0e-9)
			elog.action += " %s %d compounds" % [w, wts.size()]
			g._on_extraction_focus_changed(w, wts)
		"production":
			var jobs: Array = (g._production_jobs as Array).duplicate(true)
			if not jobs.is_empty() and rng.randf() < 0.35:
				jobs.remove_at(rng.randi() % jobs.size())
			else:
				var r: Dictionary = _pick(RD.RECIPES)
				elog.action += " %s on %s" % [r["name"], w]
				jobs.append({"id": 1000 + rng.randi() % 100000, "recipe": r["name"], "planet": w,
					"rate": pow(10.0, rng.randf_range(0.0, 12.0))})
			g._on_production_changed(jobs)


## A standing rule as the Automation panel writes one: its planet lists, lowercased.
func _add_rule() -> void:
	var rules: Array = (g._automation_rules as Array).duplicate(true)
	if rules.size() >= 6:
		rules.remove_at(rng.randi() % rules.size())
	var planets: Array = AP.PLANETS
	var targets: Array = AP.TARGETS
	var rid: int = 1000 + rng.randi() % 100000
	match rng.randi_range(0, 2):
		0:
			rules.append({"id": rid, "type": "build", "planet": str(_pick(planets)).to_lower(),
				"building": str(_pick(bnames)), "target": rng.randi_range(1, 20), "enabled": true})
		1:
			var m: Dictionary = _pick(MD.MISSION_TYPES)
			var f: Dictionary = _pick(MD.FUELS)
			var cargo: Dictionary = {}
			if rng.randf() < 0.3:
				cargo[str(_pick(bnames))] = 1.0
			rules.append({"id": rid, "type": "launch", "mission": str(m["name"]),
				"origin": str(_pick(planets)).to_lower(), "target": str(_pick(targets)).to_lower(),
				"fuel": str(f["id"]), "arrival": "land" if rng.randf() < 0.5 else "orbit",
				"keep": rng.randi_range(1, 4), "cargo": cargo, "enabled": true})
		2:
			rules.append({"id": rid, "type": "defend",
				"planet": AP.DEFEND_ANY if rng.randf() < 0.5 else str(_pick(planets)).to_lower(),
				"asteroids": rng.randf() < 0.7, "weapons": rng.randf() < 0.7, "enabled": true})
	elog.action += " " + str(rules.back())
	g._on_automation_changed(rules)


## The launch board, worked the way a player works it: open it, pick from each list, press Launch.
func _launch_from_panel() -> void:
	var lp: Node = g.launch_panel
	if not lp.visible:
		g.sidebar._on_launches_pressed()
	for opt_name: String in ["mission_option", "origin_option", "planet_option", "arrival_option"]:
		var opt: OptionButton = lp.get(opt_name)
		if opt == null or opt.item_count == 0:
			continue
		var idx: int = rng.randi() % opt.item_count
		opt.select(idx)
		opt.item_selected.emit(idx)
	elog.action += " %s %s->%s" % [lp.mission_option.text, lp.origin_option.text, lp.planet_option.text]
	lp._on_launch_pressed()
