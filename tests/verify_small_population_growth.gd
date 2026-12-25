extends SceneTree

## A population grows, and starves, at the same rate whatever the length of a frame.
##
## Both passes rounded a world down to whole people every frame.  At 1x a frame is a fifteenth of
## a day, in which a hundred thousand people, which is what a minimal colony ship lands, grow by
## half a person: the colony stood at exactly 100,000 for ever.  The same rounding took at least
## one person a frame from any world that was hungry at all, however slightly.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const YEAR: float = 365.25
const FRAME_1X: float = 4.0 / 60.0      # days in a frame at 1x and 60 frames a second

var g: Node

## Earth alone holds `pop`; `pass_name` is stepped over `days` in frames of `step` days.
func _after(pass_name: String, pop: float, days: float, step: float) -> float:
	g.world_pop = {"earth": pop}
	g.stats["current_population"] = pop
	g._famine = {}
	g._invalidate_pop_parts()
	var n: int = int(round(days / step))
	for _i in range(n):
		g.call(pass_name, days / float(n))
	return float(g.world_pop.get("earth", 0.0))

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45):
		await process_frame
	g = current_scene
	g.set_process(false)

	# Growth: a year of frames at 1x, and at a faster frame rate, comes to a year in one step.
	for pop: float in [1.0e3, 1.0e5, 3.0e5, 1.0e6, 1.0e7]:
		var whole: float = _after("_update_population", pop, YEAR, YEAR) - pop
		check(whole > pop * 0.01, "%.0f people grow in a year taken whole, by %.1f" % [pop, whole])
		for step: float in [FRAME_1X, FRAME_1X * 0.5, 1.0]:
			var got: float = _after("_update_population", pop, YEAR, step) - pop
			check(absf(got - whole) <= maxf(whole * 0.001, 0.01),
				"%.0f people in frames of %.4f days grow by %.1f a year, got %.1f" % [pop, step, whole, got])

	# Hunger: no food at all for a tenth of a year.
	g._planet_inv("earth").clear()
	for pop: float in [1.0e3, 1.0e5, 1.0e7]:
		var whole2: float = pop - _after("_consume_food", pop, YEAR * 0.1, YEAR * 0.1)
		check(whole2 > 0.0, "%.0f people with no food die" % pop)
		var got2: float = pop - _after("_consume_food", pop, YEAR * 0.1, FRAME_1X)
		check(absf(got2 - whole2) <= maxf(whole2 * 0.001, 0.01),
			"%.0f starving lose %.1f whatever the frame, got %.1f" % [pop, whole2, got2])

	# Less than one person is nobody: a starving world still empties, and the run can still end.
	check(_after("_consume_food", 100.0, YEAR * 400.0, YEAR) == 0.0, "a world with no food empties")
	check(float(g.stats["current_population"]) < 1.0, "and nobody is left in the total, got %s"
		% g.stats["current_population"])

	print("FAILS: ", fails)
	quit(1 if fails else 0)
