extends SceneTree

## Nothing on the build list loses on every count to something always available beside it.
##
## ── What was wrong ──
##
## Compute, detection, storage, radiating capacity and the beam link are civilisation-wide, and
## no world limits what stands on it, so two buildings doing the same job differ only in what
## they cost per unit of it and when they open.  Several lost on both: the generated third tiers
## of the Mine, Workshop, Research Lab, Observatory and Battery Bank all open with
## autonomous_factories, by which point the Automated Mine, the Factory, the Data Center, the
## Radio Telescope Array and the Orbital Battery are open and do the same work for less; the
## Orbital Rectenna and Power Relay Satellite opened on the same node as the Orbital Power Grid,
## which carries fifty times the link per tonne; Pumped Hydro held less per tonne than a Flywheel
## Array, unlocked beside it and allowed everywhere it is.
##
## Under that was a gating bug the scan turned up: a generated tier was gated on its level's
## research alone, so tier II of anything opened with precision_manufacturing, before the
## research that opens the building at all.  A tier now needs both (Game._unmet_requirement), and
## this scan gates the same way.
##
## ── What is asserted ──
##
## For every buildable entry A and every other buildable entry B not of A's own line, B does NOT
## dominate A, where dominating means all of:
##   B is open whenever A is: every research B needs is A's or an ancestor of A's, and every
##     crafted material in B's bill has a recipe that research opens
##   B may stand wherever A may
##   B has every output A has, and more of each per gram of its level-1 bill
## Left out of the comparison on purpose:
##   a building's own tiers — a higher tier beating a lower one per tonne is what tiers are for,
##     and the lower one is what a young colony can pay for
##   anything that burns or draws something (a "consumption" block): fuel is a running cost the
##     bill does not show, and power plants are balanced on it (verify_power_balance)
##   a building with a "min_count" floor, which is there to be impossible to lose, not to compete
##   a building with a "max_count" cap as B, since it cannot be built in A's place at scale

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Every key that is something a building gives, beside production and storage.
const OUTPUT_KEYS: Array = ["mc_capacity", "detection", "habitat", "farm_capacity", "ranch_capacity",
	"shelter", "radiator_capacity", "beam_send", "beam_recv", "atmo_rate", "disassembly_rate",
	"star_lift_power", "swarm_panels", "shade_fraction", "mirror_coverage", "husbandry_power",
	"launch_cost_mult", "launch_duration_mult"]

func _outputs(b: Dictionary) -> Dictionary:
	var o: Dictionary = {}
	var prod: Dictionary = b.get("production", {})
	for k: String in prod:
		if float(prod[k]) > 0.0:
			o["production." + k] = float(prod[k])
	var stor: Dictionary = b.get("storage", {})
	for k: String in stor:
		if float(stor[k]) > 0.0:
			o["storage." + k] = float(stor[k])
	for k: String in OUTPUT_KEYS:
		if float(b.get(k, 0.0)) > 0.0:
			o[k] = float(b[k])
	return o

func _grams(b: Dictionary) -> float:
	var g: float = 0.0
	var cost: Dictionary = b.get("cost", {})
	for k: String in cost:
		if k != "energy":
			g += float(cost[k])
	return maxf(g, 1.0)

func _run() -> void:
	var UL = load("res://unlocks.gd")
	var BD = load("res://buildings.gd")
	# Research ancestry, the node itself included.
	var prereqs: Dictionary = {}
	for n in load("res://ResearchTreeData.gd").build():
		prereqs[str(n.id)] = n.prerequisites
	var ancestry: Dictionary = {}
	for id: String in prereqs:
		var seen: Dictionary = {}
		var stack: Array = [id]
		while not stack.is_empty():
			var cur: String = str(stack.pop_back())
			if seen.has(cur):
				continue
			seen[cur] = true
			for p in prereqs.get(cur, []):
				stack.append(str(p))
		ancestry[id] = seen
	# What research makes each crafted material; a material no recipe makes is mined.
	var makers: Dictionary = {}
	for r: Dictionary in load("res://recipes.gd").RECIPES:
		for o: String in (r.get("outputs", {}) as Dictionary):
			if not makers.has(o):
				makers[o] = []
			(makers[o] as Array).append(str(r.get("requires", "")))

	var gates := func(b: Dictionary) -> Array:
		var out: Array = []
		var base: String = str(UL.BUILDING_UNLOCK_REQUIREMENTS.get(str(b.get("base_name", b["name"])), ""))
		if base != "":
			out.append(base)
		if str(b.get("level_research", "")) != "":
			out.append(str(b["level_research"]))
		return out

	var catalogue: Array = []
	for b: Dictionary in BD.all():
		if bool(b.get("buildable", true)):
			catalogue.append(b)

	var found: Array = []
	for a: Dictionary in catalogue:
		var oa: Dictionary = _outputs(a)
		if oa.is_empty() or not (a.get("consumption", {}) as Dictionary).is_empty() \
				or int(a.get("min_count", 0)) > 0:
			continue
		var open: Dictionary = {}
		for gname: String in gates.call(a):
			open.merge(ancestry.get(gname, {gname: true}))
		var types_a: Array = a.get("allowed_types", [])
		for b: Dictionary in catalogue:
			if str(b.get("base_name", "")) == str(a.get("base_name", "")):
				continue
			if not (b.get("consumption", {}) as Dictionary).is_empty() or int(b.get("max_count", 0)) > 0:
				continue
			var reachable := true
			for gname: String in gates.call(b):
				if not open.has(gname):
					reachable = false
			for m: String in (b.get("cost", {}) as Dictionary):
				if m == "energy" or not makers.has(m):
					continue
				var any := false
				for req: String in makers[m]:
					if req == "" or open.has(req):
						any = true
				if not any:
					reachable = false
			if not reachable:
				continue
			var types_b: Array = b.get("allowed_types", [])
			if not types_b.is_empty():
				var fits := true
				for t in types_a:
					if not types_b.has(t):
						fits = false
				if types_a.is_empty() or not fits:
					continue
			var ob: Dictionary = _outputs(b)
			var worst: float = INF
			for k: String in oa:
				var mine: float = float(oa[k]) / _grams(a)
				var theirs: float = float(ob.get(k, 0.0)) / _grams(b)
				worst = minf(worst, theirs / mine)
			if worst > 1.0:
				found.append("%s loses to %s, %.2fx per gram on everything it does" % [a["name"], b["name"], worst])
	for line: String in found:
		check(false, line)

	# The tiers this retired are the ones it would otherwise report, so they had better be retired.
	for nm: String in ["Mine III", "Workshop III", "Research Lab III", "Observatory III", "Battery Bank III"]:
		var d: Dictionary = BD.find(nm)
		check(not d.is_empty() and not bool(d.get("buildable", true)) and bool(d.get("retired", false)),
			"%s is retired" % nm)

	print("FAILS: %d" % fails)
	quit()
