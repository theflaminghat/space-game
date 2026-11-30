extends SceneTree

## A mine lifts the rock around a deposit with it.
##
## ── What was wrong ──
##
## The Extraction tab could send a mine's whole throughput to one compound, so a crust that is
## 0.05 % coal gave up nothing but coal — and the 1945 start did exactly that, sending 97.5 % of
## Earth's mining to coal and oil.  No seam comes out of the ground without the rock around it.
##
## ── What is asserted ──
##
## THE FLOOR.  Whatever the allocation, each compound gets at least EXTRACTION_BULK_FLOOR times its
## share of what is left of the crust, and the shares still sum to one.  With everything sent to
## coal, coal gets the steered part plus its own floor and no more, and silica still arrives at
## its floor.  With no allocation the split is the crust itself.
##
## NOT THE AIR.  A condenser separating air has no floor: sent to nitrogen, it gives nitrogen.
##
## THE TAB.  Each slider runs from its compound's floor to the floor plus the steerable part, and
## what it sends is the steered allocation — so dragging coal to the top stores coal alone, and the
## mining then shows the floor added once, not twice.  The planet page's readout is the same split.
##
## THE START.  The 1945 mines still dig the coal the 1945 coal fleet burns.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	g.set_process(false)
	var f: float = float(g.EXTRACTION_BULK_FLOOR)
	check(f > 0.0 and f < 1.0, "there is a floor, and something left to steer: %s" % f)
	var crust: Dictionary = g._layer_remaining("earth", "crust")
	var mass: float = 0.0
	for c: String in crust:
		mass += float(crust[c])

	# ── The start ──
	g._get_total_production()
	var rate: float = float(g.extraction_data("earth")["mine_rate"])
	var split0: Dictionary = g._extraction_split("earth", crust)
	var coal_dug: float = rate * float(split0.get("Coal", 0.0))
	var coal_burned: float = float(g._count_building("earth", "Coal Plant")) \
		* float((g._find_building_def("Coal Plant")["consumption"] as Dictionary)["Coal"])
	check(coal_dug >= coal_burned,
		"the 1945 mines dig what the 1945 coal fleet burns: %s vs %s g/day" % [
			Units.format_si(coal_dug, "g"), Units.format_si(coal_burned, "g")])
	check(float(split0.get("SiO2", 0.0)) >= f * float(crust["SiO2"]) / mass - 1.0e-9,
		"and bring up silica with it: %s" % split0.get("SiO2", 0.0))

	# ── The floor ──
	g.set_extraction_focus("earth", {"Coal": 1.0})
	var split: Dictionary = g._extraction_split("earth", crust)
	var total: float = 0.0
	var under: Array = []
	for c: String in crust:
		var share: float = float(split.get(c, 0.0))
		total += share
		if share < f * float(crust[c]) / mass - 1.0e-12:
			under.append(c)
	check(absf(total - 1.0) < 1.0e-9, "the shares sum to one: %s" % total)
	check(under.is_empty(), "nothing goes below its floor: %s" % str(under))
	var coal_a: float = float(crust["Coal"]) / mass
	check(absf(float(split["Coal"]) - ((1.0 - f) + f * coal_a)) < 1.0e-9,
		"all-in on coal is the steered part plus coal's floor: %s" % split["Coal"])
	check(float(split["Coal"]) < 0.51, "which is not all of it")
	g.set_extraction_focus("earth", {})
	var plain: Dictionary = g._extraction_split("earth", crust)
	var off: float = 0.0
	for c: String in crust:
		off = maxf(off, absf(float(plain.get(c, 0.0)) - float(crust[c]) / mass))
	check(off < 1.0e-9, "with no allocation the split is the crust itself (off by %s)" % off)

	# ── Not the air ──
	var air: Dictionary = g._layer_remaining("earth", "atmosphere")
	g.set_extraction_focus("earth", {"N2": 1.0})
	var inv: Dictionary = g._planet_inv("earth")
	var had_o2: float = float(inv.get("O2", 0.0))
	var had_n2: float = float(inv.get("N2", 0.0))
	g._extract_layer("earth", air, 1.0e9, false, "atmosphere")
	check(float(inv.get("O2", 0.0)) == had_o2, "a condenser sent to nitrogen gives no oxygen")
	check(absf(float(inv.get("N2", 0.0)) - had_n2 - 1.0e9) < 1.0, "only nitrogen")
	g.set_extraction_focus("earth", {})

	# ── The tab ──
	var ss: Node = root.get_node("SolarSystem")
	ss.paused = true
	g.select_planet("earth")
	var tabs: TabContainer = g._planet_tabs
	var page: Node = g._extraction_page
	tabs.current_tab = page.get_index()
	for _i in range(2): await process_frame
	var slider: HSlider = page._sliders["SiO2"]
	var floor_pct: float = f * float(crust["SiO2"]) / mass * 100.0
	check(absf(slider.min_value - floor_pct) < 1.0e-6, "silica's slider starts at its floor: %s vs %s" % [slider.min_value, floor_pct])
	check(absf(slider.max_value - slider.min_value - (1.0 - f) * 100.0) < 1.0e-6,
		"and runs over the steerable part: %s..%s" % [slider.min_value, slider.max_value])
	(page._sliders["Coal"] as HSlider).value = (page._sliders["Coal"] as HSlider).max_value
	var stored: Dictionary = g.extraction_focus.get("earth", {})
	check(float(stored.get("Coal", 0.0)) > 0.99, "dragging coal to the top stores coal alone: %s" % str(stored))
	var after: Dictionary = g._extraction_split("earth", crust)
	check(absf(float(after["Coal"]) - float(page._weights["Coal"])) < 1.0e-9,
		"and the mining is what the slider shows, the floor added once: %s vs %s" % [after["Coal"], page._weights["Coal"]])
	g._get_total_production()
	var mined: Dictionary = g.get_planet_data("earth")["mined_resources"]
	var r: float = float(g.extraction_data("earth")["mine_rate"])
	check(absf(float(mined.get("SiO2", 0.0)) - float(after["SiO2"]) * r) <= 1.0e-6 * r,
		"the planet page reads the same split: %s vs %s" % [mined.get("SiO2"), float(after["SiO2"]) * r])
	page._on_reset_pressed()
	ss.paused = false

	print("FAILS: %d" % fails)
	quit()
