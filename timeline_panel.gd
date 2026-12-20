## TimelinePanel — built entirely in code so no extra .tscn is needed.
## Add this script to a bare Control node in the scene.
extends Control

## Forwarded from the cards: a click on an event that names a star.
signal star_focus_requested(star_name: String)

## How far the content sits inside the page's border, sideways and top/bottom.
const PAD_X: int = 12
const PAD_Y: int = 10

var _canvas: TimelineCanvas
var _year_label: Label

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		accept_event()


func _ready() -> void:
	PanelBackground.attach(self)
	# Expand to fill whatever space HBoxContainer2 gives us
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical   = Control.SIZE_EXPAND_FILL

	# Inset from the page's own edges, by the statistics page's margins.  The page used to fill
	# its whole rect, so the title, the year readout and the axis sat on the border, and the
	# cards ran into it at the bottom.
	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", PAD_X)
	pad.add_theme_constant_override("margin_right", PAD_X)
	pad.add_theme_constant_override("margin_top", PAD_Y)
	pad.add_theme_constant_override("margin_bottom", PAD_Y)
	add_child(pad)

	var root_vbox := VBoxContainer.new()
	pad.add_child(root_vbox)

	# ── Header bar ────────────────────────────────────────────────────────────
	var header := HBoxContainer.new()
	root_vbox.add_child(header)

	var title_lbl := Label.new()
	title_lbl.text = "Historical Timeline"
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", UIPalette.TITLE)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_lbl)

	_year_label = Label.new()
	_year_label.text = "Year: 1945"
	_year_label.add_theme_color_override("font_color", TimelineCanvas.COL_NOW)
	header.add_child(_year_label)

	# ── Category legend ───────────────────────────────────────────────────────
	# Merge both color palettes so the legend covers game events too.
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 8)
	root_vbox.add_child(legend)

	var all_cat_colors: Dictionary = {}
	for k: String in TimelineEvents.CATEGORY_COLORS:
		all_cat_colors[k] = TimelineEvents.CATEGORY_COLORS[k]
	for k: String in GameEvents.CATEGORY_COLORS:
		all_cat_colors[k] = GameEvents.CATEGORY_COLORS[k]

	for cat_name: String in all_cat_colors:
		var cat_color: Color = all_cat_colors[cat_name]

		var dot := ColorRect.new()
		dot.color = cat_color
		dot.custom_minimum_size = Vector2(12, 12)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		legend.add_child(dot)

		var lbl := Label.new()
		lbl.text = cat_name.capitalize()
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", UIPalette.TEXT)
		legend.add_child(lbl)

		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(8, 0)
		legend.add_child(spacer)

	# ── The axis, pinned above the cards ─────────────────────────────────────
	var ruler := TimelineRuler.new()
	ruler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(ruler)

	# ── The cards, scrolling down beneath it ──────────────────────────────────
	# The whole axis (start to heat death) is fitted to the width, so there is nothing to scroll
	# sideways; vertical scrolling is for a busy moment's cards stacking in rows downward.
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode   = ScrollContainer.SCROLL_MODE_AUTO
	root_vbox.add_child(scroll)

	_canvas = TimelineCanvas.new()
	scroll.add_child(_canvas)

	ruler.canvas = _canvas
	ruler.scroll = scroll
	_canvas.layout_changed.connect(ruler.queue_redraw)
	_canvas.star_focus_requested.connect(func(s: String) -> void: star_focus_requested.emit(s))
	# Refit whenever the panel changes size.  The vertical scrollbar's width is always held back,
	# so the scale doesn't jump when enough cards stack up for the bar to appear.
	scroll.resized.connect(func() -> void:
		var bar: float = scroll.get_v_scroll_bar().get_combined_minimum_size().x
		_canvas.fit_width(scroll.size.x - bar)
		ruler.queue_redraw())

# ── Public API ────────────────────────────────────────────────────────────────

func set_current_year(year) -> void:
	if _year_label:
		_year_label.text = "Year: %s" % (str(year) if year is int \
			else TimelineCanvas.fmt_year(float(year)))
	if _canvas:
		_canvas.set_current_year(year)

## Replace the projected events shown ahead of the present marker.
func set_forecast_events(events: Array) -> void:
	if _canvas:
		_canvas.set_forecast_events(events)

## Add a live game event card to the timeline canvas.
## The dict should contain "year", "title", "desc", and "category".
func add_live_event(ev: Dictionary) -> void:
	if _canvas:
		_canvas.add_event(ev)
