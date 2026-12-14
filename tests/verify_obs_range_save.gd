extends SceneTree

## A save records the reach the run has earned, whether or not the star map was ever opened.
##
## The telescopes' and colonies' reach is pushed to the map only while it is open, and on a load.
## So a run that had never opened its map saved the reach it started with, the load came back
## with the reach it had earned, and saving again wrote a different file (audit_invariants caught
## it as observation_range_ly drifting across a round trip).  The save now catches the range up
## before recording it.
##
##  - With the map closed, a colony far out widens the reach, and the save records it.
##  - The live range is the one saved, and a load and second save keep it.
##  - The range never shrinks: losing the colony does not take it back.
##  - It is caught up every game year as well, with the map closed: on the day clock as the year
##    turns, and on the fast clock on a frame that crosses one, at most four times a second.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _saved_range(path: String) -> float:
	var f := FileAccess.open(path, FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	return float(d.get("observation_range_ly", -1.0))

func _run() -> void:
	seed(20261213)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var SMP: GDScript = load("res://StarMapPanel.gd")
	check(not g.sidebar.star_map.visible, "the star map is closed")

	var start: float = float(SMP.observation_range_reached())
	var far: String = "Deneb"
	var d_far: float = g._star_distance_ly(far)
	check(d_far > 1000.0 and d_far * 2.0 > start + 1.0,
		"%s is further out than the run can see: %.0f ly against %.0f" % [far, d_far, start])
	g.colonized_stars.append(far)
	g._colony_year[far] = float(g.year)

	var a_path: String = "user://saves/obs_range_a.json"
	var b_path: String = "user://saves/obs_range_b.json"
	g.save_game(a_path)
	var saved_a: float = _saved_range(a_path)
	check(saved_a >= 2.0 * d_far - 1.0,
		"with the map never opened, the save records the colony's reach: %.0f ly, %s at %.0f" % [
			saved_a, far, d_far])
	check(is_equal_approx(float(SMP.observation_range_reached()), saved_a),
		"and it is the range the run now has: %.0f" % float(SMP.observation_range_reached()))

	g.load_game(a_path)
	check(is_equal_approx(float(SMP.observation_range_reached()), saved_a),
		"loaded, the range is the saved one: %.0f" % float(SMP.observation_range_reached()))
	g.save_game(b_path)
	check(is_equal_approx(_saved_range(b_path), saved_a),
		"and saved again, the same: %.0f vs %.0f" % [_saved_range(b_path), saved_a])

	# Never shrinks: the colony gone, the stars it showed stay shown.
	g.colonized_stars.erase(far)
	g.save_game(b_path)
	check(is_equal_approx(_saved_range(b_path), saved_a),
		"losing the colony keeps what it showed: %.0f" % _saved_range(b_path))

	g.colonized_stars.append(far)
	# ── Every game year, map closed ──
	# A colony fields another telescope every COLONY_TELESCOPE_YEARS, each reaching
	# COLONY_TELESCOPE_REACH_LY further.  Deneb's fourth, the first to see past twice its
	# distance, comes due as the year turns.
	var tel_years: float = g.COLONY_TELESCOPE_YEARS
	var tel_reach: float = g.COLONY_TELESCOPE_REACH_LY
	var founded: float = float(g._colony_year[far])
	var due: int = 4
	check(d_far + float(due) * tel_reach > 2.0 * d_far + 100.0,
		"its %dth telescope sees further than the colony itself does" % due)
	g.year = int(founded + float(due) * tel_years) - 1
	g.month = 11
	g.day = 29
	var reach0: float = float(SMP.observation_range_reached())
	g.advance_day()
	check(is_equal_approx(float(SMP.observation_range_reached()), reach0),
		"a day that does not turn the year leaves it: %.0f" % float(SMP.observation_range_reached()))
	g.advance_day()
	var want: float = d_far + float(due) * tel_reach
	check(float(SMP.observation_range_reached()) >= want - 1.0,
		"the turn of the year brings the new telescope's reach in: %.0f ly, want %.0f" % [
			float(SMP.observation_range_reached()), want])
	# The fast clock: a frame that crosses years pushes it, but not within a quarter second of the
	# last push.
	var reach1: float = float(SMP.observation_range_reached())
	g.year += int(tel_years)
	g._obs_pushed_ms = Time.get_ticks_msec()
	g._on_years_advanced_fast(int(tel_years))
	check(is_equal_approx(float(SMP.observation_range_reached()), reach1),
		"within a quarter second of the last push, a fast frame waits: %.0f" % float(
			SMP.observation_range_reached()))
	g._obs_pushed_ms -= 300
	# A colony added bare, with no people behind it, does not outlast a fast frame's own upkeep.
	if not g.colonized_stars.has(far):
		g.colonized_stars.append(far)
		g._colony_year[far] = founded
	g._on_years_advanced_fast(1)
	check(float(SMP.observation_range_reached()) >= reach1 + tel_reach - 1.0,
		"past it, the next fast frame brings the one after in: %.0f ly, was %.0f" % [
			float(SMP.observation_range_reached()), reach1])
	check(not g.sidebar.star_map.visible, "and the map was never opened")

	DirAccess.remove_absolute(a_path)
	DirAccess.remove_absolute(b_path)
	print("FAILS: %d" % fails)
	quit()
