extends SceneTree

## A save loads whatever one bad value is in it, a load comes back as the run that wrote it and goes
## on as that run would have, and a new run begun on top of a load keeps nothing of it.  As in
## verify_audit_saves.gd, every load here is a real scene change.
##
## ── What was wrong ──
##
## DAMAGED VALUES. load_game converted a custom field's numbers with float() and int() and cast its
## records outright.  JSON writes a NaN as null, and float(null) is a script error: one bad world
## population, signature epoch or impact year abandoned the load halfway, and _ready started a 1945
## run instead.  A research node or a statistics series that was not what it should be did the
## same inside the research tree's and the graph's own loaders, and silently lost everything after
## it.  A plain field's map with a null in it (colony_loyalty) threw in the schema, and a policy
## that was not a number in the politics page.
##
## LEAKS. That 1945 run was started on the scene the load had got partway through, and
## start_new_game did not set again everything a load sets: the saved run's achievements, record
## population, the clusters its neighbours held and what the alliance owed came with it, and its
## colonies' telescope reach.
##
## LINEAGE. The evolution tree was replayed in the file's order, and the file's keys were sorted:
## the asteroid belt came before Earth and its lineage was hung off the baseline, not Earth's.
##
## SANDBOX DENSITY. The sandbox wrote no cluster_count, so it loaded as a save from before the
## clusters shrank.
##
## CURSORS. The sliced passes' cursors were not saved: a load started each again at the top, and
## the colonies visited just before the save were visited and credited again at once.
##
## ORDER. Keys were sorted on save, so a load rebuilt star_factions and star_polity in another
## order, and the year-keyed rolls that pick a star by index named different stars.
##
## ── What is asserted ──
##
## DAMAGED VALUES. A save with one of nineteen values nulled or of the wrong shape loads
## without a script error at the saved year, with the bad value at its default or the bad entry
## left out and the rest as saved; a NaN the game itself saves loads as a colony's seed.
##
## LEAKS. A new run started on a loaded run, with a probe in every field of the save table, holds
## in each of those fields exactly what a new run started on a new run holds, and has counted no
## colony's telescopes.
##
## LINEAGE. The colony lineage descends from Earth's after a load of the file as saved and of the
## same file written with sorted keys, as every save before this was.
##
## SANDBOX DENSITY. The sandbox writes today's cluster_count, loads at it, and writes none of the
## keys nothing reads.
##
## CURSORS. The five cursors come back as saved, and one past the end of its list comes back
## inside it.
##
## ORDER. star_factions, star_polity and the hostile list come back in the order saved, and a save
## loaded from a sorted file and saved again writes, loaded and saved once more, the same file.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

## Counts the script errors raised while it is installed.  A script error abandons the function it
## is in and the caller goes on, so a load that threw says nothing else.
class ScriptErrorLog extends Logger:
	var count: int = 0
	var first: String = ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		if error_type != Logger.ERROR_TYPE_SCRIPT:
			return
		if count == 0:
			first = "%s at %s (%s:%d)" % [rationale if rationale != "" else code, function, file, line]
		count += 1
	func _log_message(_message: String, _error: bool) -> void:
		pass

func _initialize() -> void:
	_run.call_deferred()

const BASE    := "user://saves/savefix_audit3_base.json"
const NAN_    := "user://saves/savefix_audit3_nan.json"
const DMG     := "user://saves/savefix_audit3_damaged.json"
const SORTED  := "user://saves/savefix_audit3_sorted.json"
const AGAIN1  := "user://saves/savefix_audit3_again1.json"
const AGAIN2  := "user://saves/savefix_audit3_again2.json"
const SANDBOX := "user://saves/savefix_audit3_sandbox.json"
const SCRATCH := "user://saves/savefix_audit3_scratch.json"

## A solar-system colony whose name sorts before "earth", settled from Earth.
const BELT := "asteroid_belt"
const STARS: Array = ["Proxima Centauri", "Barnard's Star", "Alpha Centauri A"]

var _errs: ScriptErrorLog = null
var _rt: Node
var _gs: Node
var _base: Dictionary          # the saved run, parsed
var _base_known: int = 0       # research nodes it holds known
var _alien: String = ""        # a neighbour's star, with a signature epoch and a record of fire
var _first_id: String = ""     # a research node it holds known, first in the file

## One bad value or entry each, of the kinds a NaN or a hand edit leaves in a file.
const CASES: Array = [
	"world_pop entry null", "resources.energy null", "population null", "galaxy_seed null",
	"alien_since entry null", "next_impact_year null", "colonized_year entry null",
	"regions entry not a record", "alien_fired entry not a record",
	"compound_inventory first world flat", "stats_history series not a list",
	"research node not a record", "research queue and bench not what they are",
	"setup_choices value null", "colony_loyalty entry null", "colony_news fields null",
	"policy null", "building counts null", "cursors outside their lists",
]

func _damage(c: String, d: Dictionary) -> void:
	match c:
		"world_pop entry null":
			d["world_pop"][STARS[1]] = null
		"resources.energy null":
			d["resources"]["energy"] = null
		"population null":
			d["population"] = null
		"galaxy_seed null":
			d["galaxy_seed"] = null
		"alien_since entry null":
			d["alien_since"][_alien] = null
		"next_impact_year null":
			d["next_impact_year"] = null
		"colonized_year entry null":
			d["colonized_year"][BELT] = null
		"regions entry not a record":
			d["regions"]["r1"] = 5
		"alien_fired entry not a record":
			d["alien_fired"][_alien] = 3
		"compound_inventory first world flat":
			# First in the file, where the format used to be told from the first entry alone.
			var ci: Dictionary = {"earth": 5.0}
			for k: String in (d["compound_inventory"] as Dictionary):
				if k != "earth":
					ci[k] = d["compound_inventory"][k]
			d["compound_inventory"] = ci
		"stats_history series not a list":
			var hist: Dictionary = d["stats_history"]["history"]
			hist[hist.keys()[0]] = 5
		"research node not a record":
			d["research"]["nodes"][_first_id] = 2
		"research queue and bench not what they are":
			d["research"]["research_queue"] = 7
			d["research"]["active_research"] = null
		"setup_choices value null":
			d["setup_choices"] = {"hostility": null, "neighbours": 0}
		"colony_loyalty entry null":
			d["colony_loyalty"][STARS[0]] = null
		"colony_news fields null":
			d["colony_news"] = {STARS[0]: {"at": null, "pop": null, "gone": null}}
		"policy null":
			d["policies"][str((d["policies"] as Dictionary).keys()[0])] = null
		"building counts null":
			d["planet_buildings"]["earth"]["Mine"] = null
			d["active_buildings"] = {"earth": {"Mine": null, "Coal Plant": 3}}
		"cursors outside their lists":
			d["allegiance_cursor"] = 99999
			d["econ_cursor"] = -5

## "" when the damaged run came back as it should, else what is wrong.
func _verify(c: String, h: Node) -> String:
	match c:
		"world_pop entry null":
			if is_equal_approx(float(h.world_pop.get(STARS[1], -1.0)), h.COLONY_SEED_POP) \
					and is_equal_approx(float(h.world_pop.get(STARS[2], -1.0)), 2.0e6):
				return ""
			return "world_pop %s" % str(h.world_pop)
		"resources.energy null":
			return "" if float(_rt.resources.get("minerals", 0.0)) > 0.0 else str(_rt.resources)
		"galaxy_seed null":
			return "" if h.galaxy_seed == 0 else str(h.galaxy_seed)
		"alien_since entry null":
			var e: float = float(h._alien_since.get(_alien, NAN))
			return "" if is_finite(e) and e <= float(h.year) else "epoch %s" % str(e)
		"next_impact_year null":
			return "" if h._next_impact_year > h.year else "impact %d" % h._next_impact_year
		"colonized_year entry null":
			# Back-filled, as a planet an older save has no clock for is: settled the loaded year.
			return "" if int(h._colonized_year.get("earth", -1)) == 1900 \
				and int(h._colonized_year.get(BELT, -1)) == h.year else str(h._colonized_year)
		"regions entry not a record":
			if not h._regions.has("r1") and is_equal_approx(float(h._regions["r2"]["pop"]), 5.0):
				return ""
			return str(h._regions)
		"alien_fired entry not a record":
			return "" if h._alien_fired.is_empty() else str(h._alien_fired)
		"compound_inventory first world flat":
			var mars: Dictionary = h.compound_inventory.get("mars", {})
			if is_equal_approx(float(mars.get("H2O", 0.0)), 5.0e9) \
					and not (h.compound_inventory.get("earth", {}) as Dictionary).has("mars"):
				return ""
			return str(h.compound_inventory.keys())
		"stats_history series not a list":
			var want: int = (_base["stats_history"]["history"] as Dictionary).size() - 1
			var got: int = (h.statistics_page.get_save_data()["history"] as Dictionary).size()
			return "" if got == want else "%d series, wanted %d" % [got, want]
		"research node not a record":
			return "" if _known(_rt) == _base_known - 1 \
				else "%d known, wanted %d" % [_known(_rt), _base_known - 1]
		"research queue and bench not what they are":
			return "" if _known(_rt) == _base_known and _rt.research_queue.is_empty() \
				else "%d known, queue %s" % [_known(_rt), str(_rt.research_queue)]
		"setup_choices value null":
			return "" if _gs.setup == {"neighbours": 0} else str(_gs.setup)
		"colony_loyalty entry null":
			if not h.colony_loyalty.has(STARS[0]) \
					and is_equal_approx(float(h.colony_loyalty.get(STARS[1], 0.0)), 0.75):
				return ""
			return str(h.colony_loyalty)
		"colony_news fields null":
			return "" if h._colony_news.has(STARS[0]) else str(h._colony_news)
		"building counts null":
			var on: Dictionary = h.active_buildings.get("earth", {})
			if not (h.planet_buildings["earth"] as Array).has("Mine") and not on.has("Mine") \
					and int(on.get("Coal Plant", -1)) == 3:
				return ""
			return "Mine on Earth: %d, switched on %s" % [
				(h.planet_buildings["earth"] as Array).count("Mine"), str(on)]
		"cursors outside their lists":
			if h._allegiance_cursor == h.colonized_stars.size() - 1 and h._econ_cursor == 0:
				return ""
			return "cursors %d %d" % [h._allegiance_cursor, h._econ_cursor]
	return ""

## A fresh game scene, the way the start menu (with a path) or the setup screen (without) opens
## one, counting the script errors raised on the way in.  The slot is then pointed at a scratch
## file, so nothing autosaves over the files under test.
func _enter(load_path: String = "") -> Node:
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = load_path != ""
	gs.current_save_path = load_path
	paused = false
	root.get_node("SolarSystem").ui_paused = false
	_errs = ScriptErrorLog.new()
	OS.add_logger(_errs)
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30):
		await process_frame
	OS.remove_logger(_errs)
	paused = false
	var g: Node = current_scene
	g.set_process(false)
	gs.current_save_path = SCRATCH
	return g

func _read(path: String) -> Dictionary:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}

func _write(path: String, data: Dictionary, sorted: bool = false) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t", sorted))
	f.close()

func _known(rt: Node) -> int:
	var n: int = 0
	for id in rt.nodes:
		if rt.is_unlocked(str(id)):
			n += 1
	return n

func _lineage_parents(g: Node, world: String) -> Array:
	var td: Dictionary = g.evolution_ui.tree.tree_data
	var node: Dictionary = td.get("homo_sapiens_" + world, {})
	return node.get("parents", ["(no lineage)"])

## Every plain field of the save table as it stands, written out so two runs compare as text.
func _plain_values(g: Node, ss: Node, SS_) -> Dictionary:
	var out: Dictionary = {}
	for f: Dictionary in SS_.plain_fields():
		var target: Node = ss if str(f.get("on", "game")) == "solar" else g
		out[str(f["key"])] = var_to_str(target.get(SS_.prop_of(f)))
	return out

## A value of the right shape that no run would produce on its own (as audit_schema.gd's).
func _probe(SS_, kind: int, n: int) -> Variant:
	match kind:
		SS_.INT:          return 700000 + n
		SS_.FLOAT:        return 900000.0 + float(n)
		SS_.BOOL:         return true
		SS_.STR:          return "probe_%d" % n
		SS_.VEC3:         return Vector3(float(n), float(n) + 0.5, float(n) + 0.25)
		SS_.RAW_DICT:     return {"probe_%d" % n: 1}
		SS_.RAW_ARRAY:    return ["probe_%d" % n]
		SS_.DICT_FLOAT:   return {"probe_%d" % n: 12.5}
		SS_.DICT_INT:     return {"probe_%d" % n: 13}
		SS_.DICT_STR:     return {"probe_%d" % n: "value_%d" % n}
		SS_.DICT_TRUE:    return {"probe_%d" % n: true}
		SS_.DICT_DICT:    return {"probe_%d" % n: {"a": 1}}
		SS_.ARRAY_DICT:   return [{"probe": n}]
		SS_.ARRAY_STR:    return ["probe_%d" % n]
		SS_.NESTED_FLOAT: return {"probe_%d" % n: {"a": 2.5}}
	return null

func _run() -> void:
	seed(20261216)
	var gs: Node = root.get_node("GameSession")
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	_gs = gs
	_rt = rt
	var SMP = load("res://StarMapPanel.gd")
	var SS_ = load("res://save_schema.gd")
	var SB = load("res://sandbox_save.gd")
	gs.setup = {}

	# ── The run under test: lineages, colonies, records, cursors ──
	var g: Node = await _enter()
	# Earth's people diverge first, then the belt's, settled from Earth.
	g.colonized_planets.append(BELT)
	g.world_pop[BELT] = 1.0e6
	g._colony_parent[BELT] = "earth"
	g._colonized_year["earth"] = 1900
	g._split_thresholds["earth"] = 1
	g._colonized_year[BELT] = 1900
	g._split_thresholds[BELT] = 2_000_000
	g._check_population_splits()
	g._split_thresholds[BELT] = 1
	g._check_population_splits()
	check(str(_lineage_parents(g, BELT)) == str(["homo_sapiens_earth"]),
		"the belt's lineage descends from Earth's in the run: %s" % str(_lineage_parents(g, BELT)))
	for s: String in STARS:
		g.colonized_stars.append(s)
		g._col_star_set[s] = true
		g.world_pop[s] = 2.0e6
	g.colony_loyalty = {STARS[0]: 0.5, STARS[1]: 0.75}
	g._world_stock[BELT] = (g._world_stock["earth"] as Dictionary).duplicate(true)
	g._vn_seeds = {STARS[0]: true, STARS[1]: true, STARS[2]: true}
	g._allegiance_cursor = 2
	g._econ_cursor = 1
	g._adapt_cursor = 1
	g._vn_resume_idx = 2
	g._vn_resume_year = 1940.0
	g.achievements_earned = {"kardashev": 1945}
	g.peak_population = 5.0e9
	g.peak_population_year = 1945
	g.stars_at_front = 3
	g.cluster_aliens = {"Cluster 0:0-1": 2.0}
	g._last_catastrophe = {"kind": "asteroid", "year": 1944}
	g._regions = {"r1": {"colonized": 1.0, "pop": 2.0, "colonizable": 3.0},
		"r2": {"colonized": 4.0, "pop": 5.0, "colonizable": 6.0}}
	_alien = str((g.star_factions as Dictionary).keys()[0])
	g._alien_fired = {_alien: {"missiles": 2, "berserkers": 1}}
	g.compound_inventory["mars"] = {"H2O": 5.0e9}
	# A known node, so losing one to a damaged entry shows in the count.
	_first_id = str(rt.nodes.keys()[0])
	rt.nodes[_first_id].state = load("res://ResearchNode.gd").State.UNLOCKED
	rt.nodes[_first_id].level = 1
	var sf_keys: Array = (g.star_factions as Dictionary).keys()
	var sp_keys: Array = (g.star_polity as Dictionary).keys()
	var hostiles: Array = g._hostile_systems()
	check(g.save_game(BASE), "the run saves")
	# The game's own NaN, which JSON writes as null.
	g.world_pop[STARS[0]] = NAN
	check(g.save_game(NAN_), "the run saves with a NaN in it")
	var saved_year: int = g.year
	_base = _read(BASE)
	check((_base.get("variant_parent", {}) as Dictionary).keys() == ["earth", BELT],
		"ORDER: variant_parent is written in the order the lineages diverged: %s"
		% str(_base.get("variant_parent")))

	# ── The run as saved ──
	g = await _enter(BASE)
	check(_errs.count == 0, "the save loads without a script error: %s" % _errs.first)
	_base_known = _known(rt)
	check(str(_lineage_parents(g, BELT)) == str(["homo_sapiens_earth"]),
		"LINEAGE: the belt's lineage descends from Earth's after a load: %s"
		% str(_lineage_parents(g, BELT)))
	check(g._allegiance_cursor == 2 and g._econ_cursor == 1 and g._adapt_cursor == 1
		and g._vn_resume_idx == 2 and is_equal_approx(g._vn_resume_year, 1940.0),
		"CURSORS: the sliced passes resume where they were: %d %d %d %d %.1f" % [g._allegiance_cursor,
			g._econ_cursor, g._adapt_cursor, g._vn_resume_idx, g._vn_resume_year])
	check((g.star_factions as Dictionary).keys() == sf_keys,
		"ORDER: star_factions comes back in the order saved: %s" % str((g.star_factions as Dictionary).keys().slice(0, 3)))
	check((g.star_polity as Dictionary).keys() == sp_keys, "ORDER: and star_polity")
	check(g._hostile_systems() == hostiles, "ORDER: and the hostile list the rolls pick from: %s vs %s"
		% [str(g._hostile_systems()), str(hostiles)])

	# ── DAMAGED VALUES ──
	g = await _enter(NAN_)
	check(_errs.count == 0 and g.year == saved_year,
		"a save with the game's own NaN in a population loads: year %d, %s" % [g.year, _errs.first])
	check(is_equal_approx(float(g.world_pop.get(STARS[0], -1.0)), g.COLONY_SEED_POP)
		and is_equal_approx(float(g.world_pop.get(STARS[1], -1.0)), 2.0e6),
		"the NaN world gets a colony's seed and the others what they had: %s %s" % [
			str(g.world_pop.get(STARS[0])), str(g.world_pop.get(STARS[1]))])

	for c: String in CASES:
		var d: Dictionary = _base.duplicate(true)
		_damage(c, d)
		_write(DMG, d)
		g = await _enter(DMG)
		check(_errs.count == 0, "%s: loads without a script error: %d, first %s" % [c, _errs.count, _errs.first])
		check(g.year == saved_year and g.achievements_earned.has("kardashev"),
			"%s: the saved run is what loads, not a new one: year %d" % [c, g.year])
		var why: String = _verify(c, g)
		check(why == "", "%s: the bad value takes its default and the rest loads: %s" % [c, why])

	# ── LEAKS ──
	# A new run started on a new run, against one started on the saved run with a probe in every
	# field of the table: the worst a failed load can leave behind is everything it reads.
	g = await _enter()
	gs.setup = {}
	seed(77)
	g.start_new_game()
	g._push_observation_range()
	var clean: Dictionary = _plain_values(g, ss, SS_)
	var clean_reach: float = SMP.observation_range_reached()
	g = await _enter(BASE)
	var i: int = 0
	for f: Dictionary in SS_.plain_fields():
		i += 1
		var target: Node = ss if str(f.get("on", "game")) == "solar" else g
		var v: Variant = _probe(SS_, int(f["kind"]), i)
		if v != null:
			target.set(SS_.prop_of(f), v)
	gs.setup = {}
	seed(77)
	g.start_new_game()
	var after: Dictionary = _plain_values(g, ss, SS_)
	var kept: Array = []
	for k: String in clean:
		if after.get(k) != clean[k]:
			kept.append("%s (%s)" % [k, str(after.get(k)).left(40)])
	check(kept.is_empty(), "LEAKS: a new run keeps no field of the run it was started on: %s" % str(kept))
	check(g.achievements_earned.is_empty() and g.peak_population == 0.0 and g.cluster_aliens.is_empty(),
		"LEAKS: no achievements, record or neighbours' clusters: %s %s %s" % [
			str(g.achievements_earned), str(g.peak_population), str(g.cluster_aliens)])
	g._push_observation_range()
	check(g._obs_counted.size() == g.colonized_stars.size()
		and is_equal_approx(SMP.observation_range_reached(), clean_reach),
		"LEAKS: and sees as far as a new run, counting none of the old colonies: %.1f vs %.1f ly, %d counted"
		% [SMP.observation_range_reached(), clean_reach, g._obs_counted.size()])

	# ── LINEAGE and ORDER, from a file written as every save before this one was ──
	_write(SORTED, _base, true)
	g = await _enter(SORTED)
	check(_errs.count == 0 and g.year == saved_year, "a sorted save loads: %s" % _errs.first)
	check(str(_lineage_parents(g, BELT)) == str(["homo_sapiens_earth"]),
		"LINEAGE: the belt's lineage descends from Earth's after a load of a sorted file: %s"
		% str(_lineage_parents(g, BELT)))
	g.save_game(AGAIN1)
	g = await _enter(AGAIN1)
	g.save_game(AGAIN2)
	var again1: String = FileAccess.get_file_as_string(AGAIN1)
	check(again1 != "" and again1 == FileAccess.get_file_as_string(AGAIN2),
		"ORDER: a save loaded and saved again writes the same file")
	check(again1.find("\"year\"") < again1.find("\"achievements\""),
		"ORDER: the file keeps the table's order rather than sorting its keys")

	# ── SANDBOX DENSITY ──
	var sb: Dictionary = SB.build()
	check(int(sb.get("cluster_count", -1)) == SMP.CLUSTER_COUNT,
		"SANDBOX: the sandbox writes today's density: %s" % str(sb.get("cluster_count")))
	check(not sb.has("fired_events") and not sb.has("fired_event_years"),
		"SANDBOX: and none of the keys nothing reads")
	SB.write(SANDBOX)
	g = await _enter(SANDBOX)
	check(_errs.count == 0 and SMP.cluster_count() == SMP.CLUSTER_COUNT,
		"SANDBOX: it loads at today's density: %d, %s" % [SMP.cluster_count(), _errs.first])

	print("FAILS: %d" % fails)
	quit()
