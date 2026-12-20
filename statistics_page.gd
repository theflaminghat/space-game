## StatisticsPage — graph-based statistics view.
## Replaces the old scrollable-sections layout with a StatsGraph and toggle buttons.
extends Control

## The seven series, and the colour each one is drawn in WHEREVER it is named. These were this
## page's own until the rest of the UI was brought onto them: science was green here, one blue
## in the research tree, another in the build panel and a third on the timeline.
const GRAPH_METRICS: Array = [
	{"key": "current_population", "label": "Population",  "color": UIPalette.POPULATION, "type": "int"},
	{"key": "compute_rate",       "label": "Compute",     "color": UIPalette.COMPUTE,    "type": "float"},
	{"key": "science",            "label": "Science",     "color": UIPalette.SCIENCE,    "type": "float"},
	{"key": "minerals",           "label": "Minerals",    "color": UIPalette.MATTER,     "type": "float"},
	{"key": "energy",             "label": "Energy",      "color": UIPalette.ENERGY,     "type": "float"},
	{"key": "colony_count",       "label": "Colonies",    "color": UIPalette.COLONIES,   "type": "int"},
	{"key": "life_expectancy",    "label": "Life Expectancy", "color": UIPalette.LIFE,   "type": "int"},
]

var _stats: Dictionary = {}
var _graph: StatsGraph   = null
var _year_label: Label   = null
## key → Button
var _toggle_buttons: Dictionary = {}

# ── Lifecycle ─────────────────────────────────────────────────────────────────

## Swallow mouse-wheel events so scrolling over this panel doesn't zoom the
## solar-system camera behind it.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		accept_event()

func _ready() -> void:
	# Backing covers the whole page, so it reaches the top behind the header — the graph's own
	# background only ever covered the plot area, leaving the title over the 3-D view.
	PanelBackground.attach(self)
	_build_ui()

# ── UI construction ───────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Inset from the page's own edges, like every other page: the title, the legend and the
	# year readout all started at the border. The MarginContainer the scene wraps this page in
	# holds nothing any more — the whole layout is built here — so the padding belongs here too.
	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 10)
	add_child(pad)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	pad.add_child(root)

	# ── Header ────────────────────────────────────────────────────────────────
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 36)
	root.add_child(header)

	var title := Label.new()
	title.text = "Statistics"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", UIPalette.TITLE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_year_label = Label.new()
	_year_label.text = "Year 2026"
	_year_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_year_label.add_theme_color_override("font_color", UIPalette.GOOD)
	header.add_child(_year_label)

	# ── Series toggle buttons ─────────────────────────────────────────────────
	var toggle_flow := HFlowContainer.new()
	toggle_flow.add_theme_constant_override("h_separation", 5)
	toggle_flow.add_theme_constant_override("v_separation", 4)
	root.add_child(toggle_flow)

	for m: Dictionary in GRAPH_METRICS:
		var key: String = m["key"]
		var col: Color  = m["color"]

		var btn := Button.new()
		btn.text       = str(m["label"])
		btn.toggle_mode = true
		btn.button_pressed = true
		btn.custom_minimum_size = Vector2(108, 44)
		btn.add_theme_font_size_override("font_size", 11)
		# The colour belongs to the series that is BEING DRAWN. These were the other way
		# round — pressed (on the graph) was white and unpressed (off it) was the series
		# colour — so every toggle started white, the legend was blank until you switched
		# something off, and a line's colour appeared exactly when the line did not.
		btn.add_theme_color_override("font_pressed_color",       col)
		btn.add_theme_color_override("font_hover_pressed_color", col.lightened(0.25))
		btn.add_theme_color_override("font_color",               UIPalette.DISABLED)
		btn.add_theme_color_override("font_hover_color",         UIPalette.TEXT)
		btn.toggled.connect(_on_series_toggled.bind(key))
		toggle_flow.add_child(btn)
		_toggle_buttons[key] = btn

	# ── Graph ─────────────────────────────────────────────────────────────────
	_graph = StatsGraph.new()
	_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	root.add_child(_graph)

	# Register every metric with the graph (series_meta drives draw order + legend)
	for m: Dictionary in GRAPH_METRICS:
		_graph.series_meta.append(m.duplicate())
		_graph.active[str(m["key"])] = true

# ── Public API ────────────────────────────────────────────────────────────────

## Called every frame from Game.gd with the latest stat snapshot.
## Updates the year label and button value annotations; does NOT add a history point.
func set_stats(new_stats: Dictionary) -> void:
	_stats = new_stats.duplicate(true)

	if _year_label:
		# An int, or past Years.FLOAT_AT a float that "%d" would print as the bottom of an int.
		var y: Variant = Years.held(_stats.get("year", 2026))
		_year_label.text = "Year %s" % (str(y) if y is int else TimelineCanvas.fmt_year(float(y)))

	# Update each toggle button to show the current live value
	for m: Dictionary in GRAPH_METRICS:
		var key: String = m["key"]
		var btn: Button = _toggle_buttons.get(key) as Button
		if btn == null:
			continue
		var val: float = float(_stats.get(key, 0.0))
		var fmt: String = _fmt_val(val, str(m["type"]))
		btn.text = "%s\n%s" % [str(m["label"]), fmt]

## Called once per in-game year from Game.gd — records a permanent history point.
func push_snapshot(snap_year, data_dict: Dictionary) -> void:
	if _graph != null:
		_graph.push_snapshot(snap_year, data_dict)

## Clear all recorded history — call when starting a fresh game.
func clear_history() -> void:
	if _graph != null:
		_graph.clear_history()

## The live history graph, so the extinction screen can mirror it.
func get_graph() -> StatsGraph:
	return _graph

# ── Save / load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	if _graph == null:
		return {}
	return {
		"years":   _graph.history_years.duplicate(),
		"history": _graph.history_data.duplicate(true),
	}

## A part of the file that is not what it should be is skipped and the rest loads: a series that
## is not a list used to throw here, which lost it and every series after it.
## A point that is not a number (a NaN is written as null) keeps its place, as the one before it,
## because each series lines up with the years by position.
func load_save_data(saved: Dictionary) -> void:
	if _graph == null:
		return
	_graph.history_years.clear()
	var last_year: Variant = 0
	for v: Variant in (saved["years"] as Array if saved.get("years") is Array else []):
		last_year = SaveSchema.year_of(v, last_year)
		_graph.history_years.append(last_year)

	_graph.history_data.clear()
	_graph._cached_vmin.clear()
	_graph._cached_vmax.clear()
	var raw: Dictionary = saved["history"] if saved.get("history") is Dictionary else {}
	var n_years: int = _graph.history_years.size()
	for k: Variant in raw.keys():
		if raw[k] is not Array:
			continue
		var key: String = str(k)
		var arr: Array  = []
		var vmin := INF
		var vmax := -INF
		var last: float = 0.0
		for v2: Variant in (raw[k] as Array):
			last = SaveSchema.num(v2, last)
			var fv: float = last
			arr.append(fv)
			vmin = minf(vmin, fv)
			vmax = maxf(vmax, fv)
		# Each series lines up with the years by its LAST point: one written shorter than the
		# years is filled at the front, one written longer keeps its most recent stretch.
		if arr.size() > n_years:
			arr = arr.slice(arr.size() - n_years)
		elif not arr.is_empty():
			StatsGraph.pad_series(arr, n_years, float(arr[0]))
		_graph.history_data[key]  = arr
		_graph._cached_vmin[key] = vmin if vmin != INF else 0.0
		_graph._cached_vmax[key] = vmax if vmax != -INF else 0.0

	_graph.queue_redraw()

# ── Internals ─────────────────────────────────────────────────────────────────

func _on_series_toggled(pressed: bool, key: String) -> void:
	if _graph:
		_graph.active[key] = pressed
		_graph.queue_redraw()

func _fmt_val(val: float, type: String) -> String:
	match type:
		"percent":
			var p: float = val if val > 1.0 else val * 100.0
			return "%.1f%%" % p
		"int":
			if absf(val) >= 1e12: return "%.1fT" % (val / 1e12)
			if absf(val) >= 1e9:  return "%.1fB" % (val / 1e9)
			if absf(val) >= 1e6:  return "%.1fM" % (val / 1e6)
			if absf(val) >= 1e3:  return "%.1fK" % (val / 1e3)
			return str(int(val))
		_:
			return Units.format_si_verbose(val, "")
