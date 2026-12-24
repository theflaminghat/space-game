extends SceneTree

## An amount typed for an automated Supply Run is read as the Launch panel reads it.
##
## The Automation panel took the text through float(), which stops at the first character it
## does not know: "5k" was a standing order for five grams and "5,000" another, while the Launch
## panel, asked the same, loaded five thousand.  Nothing said so, and the route flew on empty.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45):
		await process_frame
	var g: Node = current_scene
	root.get_node("SolarSystem").paused = true
	var ap = g.sidebar.automation_panel
	var lp = g.launch_panel

	# Each panel offers Steel alone, and Earth holds more of it than any amount below.
	for opt: OptionButton in [ap._l_cargo_pick, lp._cargo_pick]:
		opt.clear()
		opt.add_item("Steel")
		opt.select(0)
	lp._launch_stock = {lp._origin_id(lp.origin_option.selected): {"Steel": 1.0e18}}

	var amounts: Dictionary = {
		"5000": 5.0e3, "5k": 5.0e3, "5,000": 5.0e3, "5 000": 5.0e3, " 5000 ": 5.0e3,
		"500g": 500.0, "4G": 4.0e9, "3 Mg": 3.0e6, "2.5T": 2.5e12, "1e6": 1.0e6,
	}
	for text: String in amounts:
		var want: float = float(amounts[text])
		ap._l_cargo = {}
		ap._l_cargo_amt.text = text
		ap._on_cargo_add()
		var route: float = float(ap._l_cargo.get("Steel", -1.0))
		check(is_equal_approx(route, want), "a route's '%s' is %s g, got %s" % [text, want, route])
		check(ap._l_cargo_amt.text == "", "'%s' was accepted, so the field clears" % text)
		lp._manifest = {}
		lp._cargo_amt.text = text
		lp._on_cargo_add()
		var single: float = float(lp._manifest.get("Steel", -1.0))
		check(is_equal_approx(single, want), "a launch's '%s' is %s g, got %s" % [text, want, single])

	# Text that is not an amount loads nothing, and stays where it was typed to be corrected.
	for text: String in ["", "abc", "5x", "k", "-5", "-5k", "0"]:
		ap._l_cargo = {}
		ap._l_cargo_amt.text = text
		ap._on_cargo_add()
		check(ap._l_cargo.is_empty(), "'%s' loads nothing, got %s" % [text, ap._l_cargo])
		check(ap._l_cargo_amt.text == text, "'%s' is left in the field" % text)

	print("FAILS: ", fails)
	quit(1 if fails else 0)
