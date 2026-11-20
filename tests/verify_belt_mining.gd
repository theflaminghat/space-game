extends SceneTree

## Mining the asteroid belt thins it, and fewer rocks means fewer impacts.
##
## ── What was wrong ──
##
## A BELT THAT NEVER THINNED. The belt drew its 160 rocks whatever had been taken out of it, so a
## belt mined to nothing looked exactly as it did in 1945.
##
## IMPACTS THAT NEVER SLOWED. Major impacts came every 60,000–400,000 years whatever was left of
## the belt, although most impactors are asteroids Jupiter's resonances shake out of it.
##
## ── What is asserted ──
##
## A BELT THAT NEVER THINNED. Untouched, the belt is whole and draws all 160 rocks.  With half its
## mass taken it draws 80, spread over every mesh variant; mined out, none.
##
## IMPACTS THAT NEVER SLOWED. Untouched, the impact gaps are exactly the constants, so a run that
## never mines the belt keeps its schedule.  With half taken they are 1 / 0.55 as long, and a strike
## through the real check schedules the next one at least that far off.  Mined out, only the
## comets' tenth is left.  The encyclopedia says so.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


func _take(g: Node, share: float) -> void:
	var base: Dictionary = (g._body_composition("asteroid_belt") as Dictionary)["crust"]
	for c: String in base:
		var want: float = float(base[c]) * share - g._removed_grams("asteroid_belt", "crust", c)
		g._record_removed("asteroid_belt", "crust", c, want)


func _drawn(belt: Node) -> int:
	var n: int = 0
	var variants_used: int = 0
	for mm: MultiMesh in belt.get("_multimeshes"):
		# -1 is Godot's "all of them", which is what an untouched belt leaves it at.
		var shown: int = mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
		n += shown
		if shown > 0:
			variants_used += 1
	return n * 10 + variants_used   # both at once: count in the tens, variants in the units


func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30):
		await process_frame
	var g: Node = current_scene
	var belt: Node = g.get_node("WorldRoot/Planets/asteroid_belt")
	var n_rocks: int = int(belt.get("ASTEROID_COUNT"))

	# ── Untouched ──
	check(is_equal_approx(g.belt_remaining_fraction(), 1.0), "an untouched belt is whole: %s" % g.belt_remaining_fraction())
	check(g._impact_gap_min() == g.IMPACT_GAP_MIN and g._impact_gap_max() == g.IMPACT_GAP_MAX,
		"and the impact gaps are the constants: %d–%d" % [g._impact_gap_min(), g._impact_gap_max()])
	belt._sync_rock_count()
	var all_mm: int = 0
	for mm: MultiMesh in belt.get("_multimeshes"):
		all_mm += mm.instance_count
	check(all_mm == n_rocks, "the belt holds %d rocks: %d" % [n_rocks, all_mm])
	check(_drawn(belt) / 10 == n_rocks, "and draws them all: %d" % (_drawn(belt) / 10))

	# ── Half taken ──
	_take(g, 0.5)
	check(absf(g.belt_remaining_fraction() - 0.5) < 1e-6, "half taken leaves half: %s" % g.belt_remaining_fraction())
	for _i in range(40):          # the belt polls on its own, twice a second
		await process_frame
	var d: int = _drawn(belt)
	check(d / 10 == n_rocks / 2, "it draws half its rocks: %d" % (d / 10))
	check(d % 10 == int(belt.get("MESH_VARIANTS")), "from every mesh variant: %d" % (d % 10))
	var want_min: int = int(round(float(g.IMPACT_GAP_MIN) / 0.55))
	check(g._impact_gap_min() == want_min and g._impact_gap_max() == int(round(float(g.IMPACT_GAP_MAX) / 0.55)),
		"the impact gaps are 1/0.55 as long: %d–%d" % [g._impact_gap_min(), g._impact_gap_max()])
	g._pending_threat = {}
	g._impact_cooldown_ms = 0
	var due: int = g._next_impact_year
	g.year = due
	g._check_asteroid_impact()
	var gap: int = g._next_impact_year - due
	# Exactly the roll the forecast makes over the longer span — not merely a gap inside it, which a
	# roll over the old span can land in by chance.
	var expect: int = g._roll_int("impact_schedule", g._impact_gap_min(), g._impact_gap_max(), due)
	check(gap == expect and gap >= want_min,
		"a strike schedules the next one in the longer span, as forecast: %d vs %d years" % [gap, expect])
	var page: String = load("res://wiki_data.gd")._mechanics_page("belt", g)
	check(page.contains("50 % of its mass is left"), "the encyclopedia gives what is left")
	var cat: String = load("res://wiki_data.gd")._mechanics_page("catastrophes", g)
	check(cat.contains("Mining it makes them rarer"), "and says what that does to impacts")

	# ── Mined out ──
	_take(g, 1.0)
	belt._sync_rock_count()
	check(g.belt_remaining_fraction() == 0.0, "mined out leaves nothing: %s" % g.belt_remaining_fraction())
	check(_drawn(belt) == 0, "and draws no rocks: %d" % (_drawn(belt) / 10))
	check(is_equal_approx(g.impact_rate_mult(), float(g.IMPACT_COMET_SHARE)),
		"impacts come at the comets' rate: %s" % g.impact_rate_mult())

	print("FAILS: ", fails)
	quit()
