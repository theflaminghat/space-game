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

	DirAccess.remove_absolute(a_path)
	DirAccess.remove_absolute(b_path)
	print("FAILS: %d" % fails)
	quit()
