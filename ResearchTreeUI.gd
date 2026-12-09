extends Control

var showing: bool = false

## Node buttons clip their text (clip_text), so the width sets how much of a research name is
## readable.  Columns sit ResearchTreeData.X_SPACING (430) apart, so this must stay comfortably
## under that to leave room for the elbow connection lanes routed through the gap.
const NODE_W: float = 300.0
const NODE_H: float = 56.0
const TIER_GAP_X: float = 220.0
const NODE_GAP_Y: float = 90.0
## Multiplier applied to every node's stored y so rows sit further apart vertically.
const V_SPACING_MULT: float = 1.15

## The three live states of a research node — open to take, being taken, taken — in the
## palette's accents. The node's fill is the same colour darkened, so a tree reads as four
## brightnesses of three hues rather than twelve unrelated colours. A locked node has no accent
## at all: it is DISABLED, like everything else you cannot use yet.
const STATE_AVAILABLE:   Color = UIPalette.POPULATION
const STATE_RESEARCHING: Color = UIPalette.WARN
const STATE_KNOWN:       Color = UIPalette.GOOD

const TREE_LEFT_PAD: float = 40.0
const TREE_TOP_PAD: float = 90.0
const TREE_RIGHT_PAD: float = 360.0   # extra right scroll room so the last column
									  # can be panned out from under the info panel
const TREE_BOTTOM_PAD: float = 40.0

const INFO_PANEL_W: float = 260.0
const INFO_PANEL_MARGIN_R: float = 48.0   # inset from the right edge
const INFO_PANEL_GAP: float = 64
## Panel stylebox padding + scrollbar, subtracted to get the width text actually wraps at.
const INFO_PANEL_PAD: float = 40.0
## Vertical room kept clear below the scrolling text for the progress bar and buttons.
const INFO_PANEL_CONTROLS_H: float = 96.0
## Gap between the info panel's stacked blocks.  Zero — the blocks are already distinguished by
## colour and their own headings, so any separation on top of that just spreads the readout out.
const INFO_LINE_GAP: int = 0
## Leading WITHIN a multi-line label (the "Enables …" lists are one label each).  A font carries
## its own leading above and below the glyphs, and line_spacing stacks on top of that — zero
## still leaves a visible gap on a bullet list, so this goes negative to pull the lines together.
const INFO_TEXT_LEADING: int = -4

const LINE_STUB: float = 18.0
const LINE_WIDTH: float = 2.0

const PAN_STEP: int = 80

var _scroll: ScrollContainer
var _tree_container: Control
var _conn_layer: Control
var _info_panel: PanelContainer
## Scrolling text area inside the info panel, and the column it holds.  The scroll is sized to
## its content (see _clamp_info_panel) so the panel stays only as tall as it needs to be.
var _info_scroll: ScrollContainer
var _info_text_box: VBoxContainer
var _info_title: Label
var _info_desc: Label
var _info_prereqs: Label
var _info_unlocks: Label
var _info_cost: Label
var _info_boosts: Label
var _progress_bar: ProgressBar
var _research_btn: Button
var _pause_btn: Button   # hold/resume the active research (only shown for the active node)

## Always-visible science total + rate banner (moved here from the top HUD bar).
var _science_label: Label


var _node_rects: Dictionary = {}
var _node_controls: Dictionary = {}
var _queue_labels: Dictionary = {}
var _selected_id: String = ""

var _drag_panning: bool = false
var _drag_last_mouse_pos: Vector2 = Vector2.ZERO

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	PanelBackground.attach(self)
	_build_scene()

	ResearchTree.node_state_changed.connect(_on_node_state_changed)
	ResearchTree.research_completed.connect(_on_research_completed)
	ResearchTree.queue_changed.connect(_update_queue_labels)
	ResearchTree.tree_loaded.connect(_on_tree_loaded)

	if ResearchTree.nodes.is_empty():
		ResearchTree.resources = {
			"science": 9999.0,
			"minerals": 9999.0,
			"energy": 9999.0
		}
		ResearchTree.load_tree(ResearchTreeData.build())

	_populate_tree()


func _process(delta: float) -> void:
	ResearchTree.tick(delta)
	_update_progress_bar()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton

		# Always swallow wheel input while the mouse is over the tech tree
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP \
		or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN \
		or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT \
		or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
			if mb.shift_pressed:
				if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
					_scroll.scroll_horizontal = max(_scroll.scroll_horizontal - PAN_STEP, 0)
				elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					_scroll.scroll_horizontal += PAN_STEP
				elif mb.button_index == MOUSE_BUTTON_WHEEL_LEFT:
					_scroll.scroll_horizontal = max(_scroll.scroll_horizontal - PAN_STEP, 0)
				elif mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
					_scroll.scroll_horizontal += PAN_STEP
			else:
				# Optional: normal wheel also pans horizontally since vertical scrolling is disabled
				if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
					_scroll.scroll_horizontal = max(_scroll.scroll_horizontal - PAN_STEP, 0)
				elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					_scroll.scroll_horizontal += PAN_STEP
				elif mb.button_index == MOUSE_BUTTON_WHEEL_LEFT:
					_scroll.scroll_horizontal = max(_scroll.scroll_horizontal - PAN_STEP, 0)
				elif mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
					_scroll.scroll_horizontal += PAN_STEP

			accept_event()
			get_viewport().set_input_as_handled()
			return

		# Middle mouse drag panning
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_drag_panning = true
				_drag_last_mouse_pos = mb.position
			else:
				_drag_panning = false

			accept_event()
			get_viewport().set_input_as_handled()
			return

	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion

		if _drag_panning:
			var delta: Vector2 = mm.position - _drag_last_mouse_pos
			_scroll.scroll_horizontal = max(_scroll.scroll_horizontal - int(delta.x), 0)
			_drag_last_mouse_pos = mm.position
			accept_event()
			get_viewport().set_input_as_handled()
			return


func _build_scene() -> void:
	_scroll = ScrollContainer.new()
	_scroll.anchor_left = 0.0
	_scroll.anchor_top = 0.0
	_scroll.anchor_right = 1.0
	_scroll.anchor_bottom = 1.0
	_scroll.offset_left = 0.0
	_scroll.offset_top = 0.0
	_scroll.offset_right = 0.0   # tree fills the full width; info panel floats on top
	_scroll.offset_bottom = 0.0
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	add_child(_scroll)

	_tree_container = Control.new()
	_tree_container.name = "TreeContainer"
	_tree_container.custom_minimum_size = Vector2(1200, 700)
	_scroll.add_child(_tree_container)


	# Info panel floats on the right (z_index 10) over the full-width tree, inset
	# slightly from the edge by INFO_PANEL_MARGIN_R.
	# The panel hugs its content at the top right.  Width is pinned and every label wraps, so no
	# amount of text can push it wider; height follows the text but is capped by _clamp_info_panel
	# so a node that enables a dozen recipes scrolls internally instead of running off the bottom.
	_info_panel = PanelContainer.new()
	_info_panel.custom_minimum_size = Vector2(INFO_PANEL_W, 0)
	_info_panel.anchor_left = 1.0
	_info_panel.anchor_right = 1.0
	_info_panel.anchor_top = 0.0
	_info_panel.anchor_bottom = 0.0
	_info_panel.offset_left = -(INFO_PANEL_W + INFO_PANEL_MARGIN_R)
	_info_panel.offset_right = -INFO_PANEL_MARGIN_R
	_info_panel.offset_top = 8.0
	_info_panel.z_index = 10
	add_child(_info_panel)
	resized.connect(_clamp_info_panel)

	# Outer column: scrolling text on top, controls pinned underneath so they never scroll away.
	var info_box: VBoxContainer = VBoxContainer.new()
	info_box.add_theme_constant_override("separation", INFO_LINE_GAP)
	_info_panel.add_child(info_box)

	_info_scroll = ScrollContainer.new()
	_info_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info_text_box = VBoxContainer.new()
	_info_text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_text_box.add_theme_constant_override("separation", INFO_LINE_GAP)
	_info_scroll.add_child(_info_text_box)
	var text_box: VBoxContainer = _info_text_box
	var info_scroll: ScrollContainer = _info_scroll

	_info_title = _make_label("", true)
	_info_desc = _make_label("", false, true)
	_info_cost = _make_label("")
	_info_boosts = _make_label("")
	_info_boosts.add_theme_color_override("font_color", UIPalette.GOOD)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0
	_progress_bar.max_value = 100
	_progress_bar.value = 0
	_progress_bar.custom_minimum_size = Vector2(0, 18)

	_research_btn = Button.new()
	_research_btn.text = "Add to Queue"
	_research_btn.pressed.connect(_on_research_button_pressed)
	UISound.mark(_research_btn, UISound.SELECT)

	_pause_btn = Button.new()
	_pause_btn.text = "Pause Research"
	_pause_btn.pressed.connect(_on_pause_button_pressed)
	UISound.mark(_pause_btn, UISound.SELECT)
	_pause_btn.hide()

	_info_unlocks = _make_label("", false, true)
	_info_unlocks.add_theme_color_override("font_color", UIPalette.HEADER)
	_info_unlocks.add_theme_font_size_override("font_size", 12)

	# What this node needs first — each prerequisite ticked or crossed by its own state, so a
	# locked node shows at a glance exactly what is still standing in the way.
	_info_prereqs = _make_label("", false, true)
	_info_prereqs.add_theme_color_override("font_color", UIPalette.WARN)
	_info_prereqs.add_theme_font_size_override("font_size", 12)

	text_box.add_child(_info_title)
	text_box.add_child(_info_desc)
	text_box.add_child(_info_prereqs)
	text_box.add_child(_info_unlocks)
	text_box.add_child(_info_cost)
	text_box.add_child(_info_boosts)
	info_box.add_child(info_scroll)
	# Every label wraps, so none of them can force the panel wider than INFO_PANEL_W.  Cost and
	# boost lines break ARBITRARILY because a single SI figure ("1.50×10^7 QFLOP") is one
	# unbreakable word, and word-wrapping would let it set the panel's minimum width.
	for l: Label in [_info_title, _info_desc, _info_prereqs, _info_unlocks]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for l2: Label in [_info_cost, _info_boosts]:
		l2.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	# Labels ship with leading between lines, which turns a bullet list into a widely-spaced
	# column.  Pull it in so a list reads as a list.
	for l3: Label in [_info_title, _info_desc, _info_prereqs, _info_unlocks, _info_cost, _info_boosts]:
		l3.add_theme_constant_override("line_spacing", INFO_TEXT_LEADING)
	info_box.add_child(_progress_bar)
	info_box.add_child(_research_btn)
	info_box.add_child(_pause_btn)

	_info_panel.hide()

	# Science total banner — always visible, floating top-left over the tree.  Science
	# funds research, so it belongs on this panel rather than the global HUD bar.
	var sci_panel := PanelContainer.new()
	sci_panel.z_index = 11
	sci_panel.anchor_left = 0.0
	sci_panel.anchor_top = 0.0
	sci_panel.offset_left = 10.0
	sci_panel.offset_top = 8.0
	add_child(sci_panel)
	var sci_margin := MarginContainer.new()
	sci_margin.add_theme_constant_override("margin_left", 8)
	sci_margin.add_theme_constant_override("margin_right", 8)
	sci_margin.add_theme_constant_override("margin_top", 4)
	sci_margin.add_theme_constant_override("margin_bottom", 4)
	sci_panel.add_child(sci_margin)
	_science_label = _make_label("Science: 0 FLOP", true)
	_science_label.add_theme_color_override("font_color", UIPalette.SCIENCE)
	sci_margin.add_child(_science_label)


## Update the always-visible science total + production rate (called by Game.gd).
func set_science(total: float, rate: float) -> void:
	if _science_label:
		_science_label.text = "Science: %s (+%s)" % [
			Units.format_si_verbose(total, "FLOP"),
			Units.format_si_verbose(rate, "FLOP/s")]


## Keep the panel inside the view without letting it become a full-height column.  Width is
## right-anchored and fixed (shrunk only on a window narrower than the panel itself); height
## follows the text, capped at what is left below the panel's top edge — past that the text
## area scrolls rather than the panel growing off the bottom.
func _clamp_info_panel() -> void:
	if _info_panel == null or _info_scroll == null:
		return
	var avail_w: float = size.x - INFO_PANEL_MARGIN_R * 2.0
	var w: float = clampf(INFO_PANEL_W, 120.0, maxf(120.0, avail_w))
	_info_panel.custom_minimum_size = Vector2(w, 0)
	_info_panel.offset_left = -(w + INFO_PANEL_MARGIN_R)
	_info_panel.offset_right = -INFO_PANEL_MARGIN_R
	# An autowrapping Label reports its minimum height at its minimum WIDTH — for ARBITRARY wrap
	# that is about one character, so it claims hundreds of lines and every panel would measure
	# as gigantic.  Pinning each label to the real inner width makes the wrap (and therefore the
	# reported height) match what is actually drawn.
	var inner: float = w - INFO_PANEL_PAD
	for l: Label in [_info_title, _info_desc, _info_prereqs, _info_unlocks, _info_cost, _info_boosts]:
		l.custom_minimum_size.x = inner
	# Leave room for the progress bar and buttons that sit below the scrolling text.
	var room: float = size.y - _info_panel.offset_top - 8.0 - INFO_PANEL_CONTROLS_H
	var wanted: float = _info_text_box.get_combined_minimum_size().y
	_info_scroll.custom_minimum_size.y = maxf(0.0, minf(wanted, maxf(80.0, room)))


func _make_label(txt: String, bold: bool = false, do_wrap: bool = false) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if do_wrap else TextServer.AUTOWRAP_OFF
	if bold:
		l.add_theme_font_size_override("font_size", 15)
	return l


func _populate_tree() -> void:
	for child: Node in _tree_container.get_children():
		child.queue_free()

	_node_rects.clear()
	_node_controls.clear()
	_queue_labels.clear()

	var min_x: float = 999999.0
	var min_y: float = 999999.0
	var max_x: float = -999999.0
	var max_y: float = -999999.0

	# First pass: find bounds from the actual tech tree positions (rows spread by 15%)
	for node_value: Variant in ResearchTree.nodes.values():
		var node: ResearchNode = node_value as ResearchNode
		var pos: Vector2 = Vector2(node.position.x, node.position.y * V_SPACING_MULT)

		min_x = min(min_x, pos.x)
		min_y = min(min_y, pos.y)
		max_x = max(max_x, pos.x + NODE_W)
		max_y = max(max_y, pos.y + NODE_H)

	# Keep everything inside positive UI space with padding
	var shift: Vector2 = Vector2.ZERO
	if min_x < TREE_LEFT_PAD:
		shift.x = TREE_LEFT_PAD - min_x
	if min_y < TREE_TOP_PAD:
		shift.y = TREE_TOP_PAD - min_y

	# Second pass: create buttons using the stored positions (rows spread by 15%)
	for node_value: Variant in ResearchTree.nodes.values():
		var node: ResearchNode = node_value as ResearchNode
		var pos: Vector2 = Vector2(node.position.x, node.position.y * V_SPACING_MULT) + shift
		_create_node_button(node, pos)

	var canvas_width: float = max_x + shift.x + TREE_RIGHT_PAD
	var canvas_height: float = max(600.0, max_y + shift.y + TREE_BOTTOM_PAD)

	_tree_container.custom_minimum_size = Vector2(canvas_width, canvas_height)
	_tree_container.size = Vector2(canvas_width, canvas_height)

	if _conn_layer != null and is_instance_valid(_conn_layer):
		_conn_layer.queue_free()

	_conn_layer = Control.new()
	_conn_layer.name = "ConnectionLayer"
	_conn_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_conn_layer.position = Vector2.ZERO
	_conn_layer.size = Vector2(canvas_width, canvas_height)
	_tree_container.add_child(_conn_layer)
	_tree_container.move_child(_conn_layer, 0)
	_conn_layer.draw.connect(_draw_connections)
	_conn_layer.queue_redraw()

	call_deferred("_reset_scroll_position")


func _reset_scroll_position() -> void:
	if _scroll != null:
		_scroll.scroll_horizontal = 0
		_scroll.scroll_vertical = 0


func _create_node_button(node: ResearchNode, pos: Vector2) -> void:
	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(NODE_W, NODE_H)
	btn.position = pos
	btn.size = Vector2(NODE_W, NODE_H)
	btn.text = _node_button_text(node)
	btn.clip_text = true

	_style_button(btn, node)

	btn.pressed.connect(_on_node_pressed.bind(node.id))

	# Queue-position badge: small label anchored to top-right of the button
	var queue_label := Label.new()
	queue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_label.anchor_left  = 1.0
	queue_label.anchor_right  = 1.0
	queue_label.anchor_top    = 0.0
	queue_label.anchor_bottom = 0.0
	queue_label.offset_left   = -24.0
	queue_label.offset_right  = -3.0
	queue_label.offset_top    = 3.0
	queue_label.offset_bottom = 21.0
	queue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	queue_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	queue_label.add_theme_font_size_override("font_size", 11)
	queue_label.z_index = 10
	queue_label.visible = false
	var badge_bg := StyleBoxFlat.new()
	badge_bg.bg_color = Color(UIPalette.SURFACE, 0.85)
	badge_bg.set_corner_radius_all(4)
	queue_label.add_theme_stylebox_override("normal", badge_bg)
	btn.add_child(queue_label)
	_queue_labels[node.id] = queue_label

	_tree_container.add_child(btn)
	_node_controls[node.id] = btn
	_node_rects[node.id] = Rect2(pos, Vector2(NODE_W, NODE_H))


## A repeatable line carries its progress along it in the button label, because that is the one
## thing about such a node the tree view cannot otherwise show — every level looks identical.
func _node_button_text(node: ResearchNode) -> String:
	if not node.is_repeatable():
		return node.display_name
	return "%s  %d/%d" % [node.display_name, node.level, node.max_level]


func _style_button(btn: Button, node: ResearchNode) -> void:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.set_corner_radius_all(6)
	s.set_border_width_all(2)

	match node.state:
		ResearchNode.State.LOCKED:
			s.bg_color = UIPalette.RAISED
			s.border_color = UIPalette.DISABLED
			btn.modulate = UIPalette.DISABLED

		ResearchNode.State.AVAILABLE:
			s.bg_color = STATE_AVAILABLE.darkened(0.55)
			s.border_color = STATE_AVAILABLE
			btn.modulate = Color.WHITE

		ResearchNode.State.RESEARCHING:
			s.bg_color = STATE_RESEARCHING.darkened(0.65)
			s.border_color = STATE_RESEARCHING
			btn.modulate = Color.WHITE

		ResearchNode.State.UNLOCKED:
			s.bg_color = STATE_KNOWN.darkened(0.70)
			s.border_color = STATE_KNOWN
			btn.modulate = Color.WHITE
			# Known but with passes left: still green, because it IS known and everything it
			# gates is open, but outlined in the available-blue to say there is more to take.
			if node.has_next_level():
				s.border_color = STATE_AVAILABLE

	btn.add_theme_stylebox_override("normal", s)
	btn.add_theme_stylebox_override("focus", s)
	# Hover keeps the state colour but outlines the node in white — the same cue the galaxy map
	# uses for its tiles.  These were all pointed at the one stylebox, so hovering did nothing.
	var hovered: StyleBoxFlat = s.duplicate()
	hovered.border_color = Color.WHITE
	btn.add_theme_stylebox_override("hover", hovered)
	btn.add_theme_stylebox_override("pressed", hovered)


func _draw_connections() -> void:
	for node_value: Variant in ResearchTree.nodes.values():
		var node: ResearchNode = node_value as ResearchNode

		for child_id_value: Variant in node.unlocks:
			var child_id: String = child_id_value as String

			if not _node_rects.has(node.id) or not _node_rects.has(child_id):
				continue

			var from_rect: Rect2 = _node_rects[node.id] as Rect2
			var to_rect: Rect2 = _node_rects[child_id] as Rect2

			var start: Vector2 = from_rect.position + Vector2(from_rect.size.x, from_rect.size.y * 0.5)
			var end: Vector2 = to_rect.position + Vector2(0.0, to_rect.size.y * 0.5)

			var child_node: ResearchNode = ResearchTree.get_research_node(child_id)
			var col: Color = UIPalette.DISABLED

			if child_node.is_known():
				# Both ends done — full green
				col = Color(STATE_KNOWN, 0.90)
			elif child_node.state == ResearchNode.State.RESEARCHING:
				col = Color(STATE_RESEARCHING, 0.95)
			elif child_node.state == ResearchNode.State.AVAILABLE:
				col = Color(STATE_AVAILABLE, 0.95)
			elif node.is_known():
				# Parent is done but child still needs other prerequisites —
				# dim green so the line lights up along the numerical_methods
				# path even when the child is waiting on a second prerequisite.
				col = Color(STATE_KNOWN.darkened(0.35), 0.65)

			_draw_elbow_connection(start, end, col, LINE_WIDTH)


func _draw_elbow_connection(start: Vector2, end: Vector2, col: Color, width: float) -> void:
	var start_stub_x: float = start.x + LINE_STUB
	var end_stub_x: float = end.x - LINE_STUB
	var lane_x: float = (start_stub_x + end_stub_x) * 0.5

	if lane_x <= start.x + 4.0:
		lane_x = start.x + 24.0
	if lane_x >= end.x - 4.0:
		lane_x = end.x - 24.0

	var p1: Vector2 = start
	var p2: Vector2 = Vector2(start_stub_x, start.y)
	var p3: Vector2 = Vector2(lane_x, start.y)
	var p4: Vector2 = Vector2(lane_x, end.y)
	var p5: Vector2 = Vector2(end_stub_x, end.y)
	var p6: Vector2 = end

	_conn_layer.draw_line(p1, p2, col, width)
	_conn_layer.draw_line(p2, p3, col, width)
	_conn_layer.draw_line(p3, p4, col, width)
	_conn_layer.draw_line(p4, p5, col, width)
	_conn_layer.draw_line(p5, p6, col, width)


func _on_node_pressed(node_id: String) -> void:
	_selected_id = node_id
	var node: ResearchNode = ResearchTree.get_research_node(node_id)
	if node == null:
		return

	_info_title.text = node.display_name
	_info_desc.text = node.description
	var prereq_text: String = _format_prerequisites(node)
	_info_prereqs.text = prereq_text
	_info_prereqs.visible = not prereq_text.is_empty()
	var unlocks_text: String = _format_unlocks(node)
	_info_unlocks.text = unlocks_text
	_info_unlocks.visible = not unlocks_text.is_empty()
	# The bill for the pass the player would actually be buying, not the first one.
	_info_cost.text = _format_cost(node.cost_shown())
	_info_boosts.text = _format_level_boosts(node)
	_info_boosts.visible = not node.boosts.is_empty()
	# Deferred so the labels have recomputed their minimum sizes from the new text before the
	# panel measures them — calling it inline would size to the PREVIOUS node's content.
	call_deferred("_clamp_info_panel")
	_progress_bar.value = node.progress * 100.0
	_progress_bar.visible = node.state == ResearchNode.State.RESEARCHING

	var is_active: bool = ResearchTree.active_research != null \
		and ResearchTree.active_research.id == node_id
	var queue_pos: int = ResearchTree.research_queue.find(node_id)
	var in_queue: bool = queue_pos >= 0

	match node.state:
		ResearchNode.State.LOCKED:
			# Locked but plannable: everything it needs is already queued ahead of it.
			if ResearchTree.can_queue(node_id):
				_research_btn.text = "Add to Queue"
				_research_btn.disabled = false
			else:
				_research_btn.text = "Locked"
				_research_btn.disabled = true
		ResearchNode.State.AVAILABLE:
			_research_btn.text = "Add to Queue"
			_research_btn.disabled = false
		ResearchNode.State.RESEARCHING:
			_research_btn.text = "Cancel Research"
			_research_btn.disabled = false
		ResearchNode.State.UNLOCKED:
			if node.has_next_level():
				_research_btn.text = "Research Level %d" % (node.level + 1)
				_research_btn.disabled = false
			elif node.is_repeatable():
				_research_btn.text = "Fully Researched ✓"
				_research_btn.disabled = true
			else:
				_research_btn.text = "Unlocked ✓"
				_research_btn.disabled = true

	if in_queue:
		_research_btn.text = "Remove from Queue (#%d)" % (queue_pos + 2)
		_research_btn.disabled = false

	# Pause/Resume is offered only for the job currently being researched.
	_pause_btn.visible = is_active
	if is_active:
		_pause_btn.text = "Resume Research" if ResearchTree.research_paused else "Pause Research"

	_info_panel.show()





func _on_research_button_pressed() -> void:
	if _selected_id.is_empty():
		return

	var node: ResearchNode = ResearchTree.get_research_node(_selected_id)
	if node == null:
		return

	var is_active: bool = ResearchTree.active_research != null \
		and ResearchTree.active_research.id == _selected_id
	var in_queue: bool = ResearchTree.research_queue.has(_selected_id)

	if is_active:
		ResearchTree.cancel_research()
	elif in_queue:
		ResearchTree.remove_from_queue(_selected_id)
	elif node.state == ResearchNode.State.AVAILABLE \
			or (node.state == ResearchNode.State.UNLOCKED and node.has_next_level()) \
			or ResearchTree.can_queue(_selected_id):
		ResearchTree.start_research(_selected_id)

	_on_node_pressed(_selected_id)


## Hold or resume the active research job (keeps its progress) and refresh the info panel.
func _on_pause_button_pressed() -> void:
	ResearchTree.toggle_research_paused()
	if not _selected_id.is_empty():
		_on_node_pressed(_selected_id)


func _on_node_state_changed(node: ResearchNode) -> void:
	if _node_controls.has(node.id):
		var btn: Button = _node_controls[node.id] as Button
		# The label carries a repeatable line's level count, so it is rewritten here too — a
		# completed pass changes the text as well as the colour.
		btn.text = _node_button_text(node)
		_style_button(btn, node)

	if _conn_layer != null and is_instance_valid(_conn_layer):
		_conn_layer.queue_redraw()

	if _selected_id == node.id:
		_on_node_pressed(node.id)

	_update_queue_labels()

	if node.state == ResearchNode.State.AVAILABLE and _node_controls.has(node.id):
		var btn_available: Button = _node_controls[node.id] as Button
		var tw: Tween = create_tween()
		tw.tween_property(btn_available, "scale", Vector2(1.05, 1.05), 0.10)
		tw.tween_property(btn_available, "scale", Vector2.ONE, 0.12)


## The tree was rebuilt (a new run started): every node object is new and none of the state
## changes were signalled one by one, so restyle every button from the fresh nodes.
func _on_tree_loaded() -> void:
	for id: String in _node_controls:
		var node: ResearchNode = ResearchTree.get_research_node(id)
		if node != null:
			(_node_controls[id] as Button).text = _node_button_text(node)
			_style_button(_node_controls[id] as Button, node)
	if _conn_layer != null and is_instance_valid(_conn_layer):
		_conn_layer.queue_redraw()
	_update_queue_labels()
	if not _selected_id.is_empty():
		_on_node_pressed(_selected_id)


func _on_research_completed(node: ResearchNode) -> void:
	if not _node_controls.has(node.id):
		return

	var btn: Button = _node_controls[node.id] as Button
	var tw: Tween = create_tween()
	tw.tween_property(btn, "modulate", Color(0.6, 1.6, 0.8), 0.15)
	tw.tween_property(btn, "modulate", Color.WHITE, 0.35)


func _update_progress_bar() -> void:
	if ResearchTree.active_research == null or _selected_id.is_empty():
		return

	if _selected_id == ResearchTree.active_research.id:
		_progress_bar.value = ResearchTree.active_research.progress * 100.0
		# Grey the bar out while the job is held so a frozen progress reads as paused, not stalled.
		_progress_bar.modulate = UIPalette.DISABLED if ResearchTree.research_paused else Color.WHITE

	if _conn_layer != null and is_instance_valid(_conn_layer):
		_conn_layer.queue_redraw()




func _update_queue_labels() -> void:
	for nid_v: Variant in _queue_labels.keys():
		var lbl: Label = _queue_labels[nid_v as String] as Label
		lbl.visible = false
		lbl.text = ""

	if ResearchTree.active_research != null:
		var aid: String = ResearchTree.active_research.id
		if _queue_labels.has(aid):
			var lbl: Label = _queue_labels[aid] as Label
			lbl.text = "1"
			lbl.visible = true

	for i: int in range(ResearchTree.research_queue.size()):
		var qid: String = ResearchTree.research_queue[i] as String
		if _queue_labels.has(qid):
			var lbl: Label = _queue_labels[qid] as Label
			lbl.text = str(i + 2)
			lbl.visible = true


func _format_boosts(boosts: Dictionary) -> String:
	if boosts.is_empty():
		return ""
	var label_map: Dictionary = {
		"human_research_efficiency": "Human Research Efficiency",
		"ai_research_efficiency":    "Machine Research Efficiency",
		"matter_production": "Matter Output",
		"energy_production": "Energy Output",
		"science_production":"Compute Output",
	}
	var parts: Array[String] = []
	for key_v: Variant in boosts.keys():
		var key: String = key_v as String
		var label: String = label_map.get(key, key.capitalize())
		parts.append("%s +%d%%" % [label, int(float(boosts[key]) * 100.0)])
	return "Unlocks: " + "  |  ".join(parts)


## The research this node depends on, each marked by whether it is already done.  Returns ""
## for root nodes so the line disappears rather than reading "Requires: nothing".
## What a node's boosts are worth NOW and what one more pass would add.  A repeatable line's
## single-pass figures are meaningless on their own once it has been taken three times.
func _format_level_boosts(node: ResearchNode) -> String:
	if node.boosts.is_empty():
		return ""
	if not node.is_repeatable():
		return _format_boosts(node.boosts)
	var held: String = _format_boosts(node.boosts_at_level())
	var per: String = _format_boosts(node.boosts)
	if node.level <= 0:
		return "%s  (per level)" % per
	if not node.has_next_level():
		return "%s  (all %d levels)" % [held, node.max_level]
	return "%s  (level %d of %d)\nNext level adds: %s" % [held, node.level, node.max_level, per]


func _format_prerequisites(node: ResearchNode) -> String:
	if node.prerequisites.is_empty():
		return ""
	var lines: Array[String] = ["Requires:"]
	for prereq_id_v: Variant in node.prerequisites:
		var prereq_id: String = prereq_id_v as String
		var prereq: ResearchNode = ResearchTree.get_research_node(prereq_id)
		var label: String = prereq.display_name if prereq != null else prereq_id
		var done: bool = prereq != null and prereq.is_known()
		lines.append("  %s %s" % ["✓" if done else "•", label])
	return "\n".join(lines)

## Everything this node opens up: follow-on research, buildings, the higher LEVELS of every
## building, and manufacturing recipes.  A node's value is mostly in what it enables, so the
## panel lists all of it rather than only the research branch.
func _format_unlocks(node: ResearchNode) -> String:
	var lines: Array[String] = []

	# Child research nodes this node directly unlocks
	if not node.unlocks.is_empty():
		lines.append("Enables research:")
		for child_id_v: Variant in node.unlocks:
			var child_id: String = child_id_v as String
			var child: ResearchNode = ResearchTree.get_research_node(child_id)
			if child != null:
				lines.append("  • " + child.display_name)

	# Buildings gated behind this node
	var buildings: Array[String] = []
	for bname_v: Variant in BuildingUnlocks.BUILDING_UNLOCK_REQUIREMENTS.keys():
		var bname: String = bname_v as String
		if str(BuildingUnlocks.BUILDING_UNLOCK_REQUIREMENTS[bname]) == node.id:
			buildings.append(bname)
	buildings.sort()
	if not buildings.is_empty():
		lines.append("Enables buildings:")
		for b: String in buildings:
			lines.append("  • " + b)

	# A whole tier of every building — one node lifts the entire industrial base a level.
	var level: int = BuildingData.LEVEL_RESEARCH.find(node.id)
	if level > 0:
		lines.append("Enables building level %d:" % (level + 1))
		lines.append("  • every structure, at %.1f× output for %.1f× cost"
			% [pow(BuildingData.LEVEL_OUTPUT_MULT, float(level)),
				pow(BuildingData.LEVEL_COST_MULT, float(level))])
		# A building on its own ladder takes this level at its own rate.
		for b: Dictionary in BuildingData.own_ladders():
			var tr: Array = b.get("tier_research", BuildingData.LEVEL_RESEARCH)
			if level < tr.size() and str(tr[level]) == node.id:
				lines.append("  • the %s at %.0f× output" % [str(b["name"]),
					pow(BuildingData.level_output_mult(b), float(level))])
	# A level of one building's own ladder, which the shared line above does not cover.
	var own: Array = BuildingData.tiers_opened_by(node.id)
	if not own.is_empty():
		lines.append("Enables building levels:")
		for t: String in own:
			lines.append("  • " + t)

	# Manufacturing recipes gated behind this node
	var recipes: Array[String] = []
	for r: Dictionary in RecipeData.RECIPES:
		if str(r.get("requires", "")) == node.id:
			recipes.append(str(r["name"]))
	recipes.sort()
	if not recipes.is_empty():
		lines.append("Enables recipes:")
		for r_name: String in recipes:
			lines.append("  • " + r_name)

	return "
".join(lines)


func _format_cost(cost: Dictionary) -> String:
	if cost.is_empty():
		return "Free"

	# Science is the only research currency, and it is production-scaled (it can reach ~1e29),
	# so format with SI prefixes rather than printing a raw 30-digit integer.
	const UNITS := {"science": "FLOP", "minerals": "g"}
	var total: float = 0.0
	var parts: Array[String] = []
	for key_value: Variant in cost.keys():
		var k: String = key_value as String
		var v: float = float(cost[k])
		total += v
		if v > 0.0:
			parts.append("%s: %s" % [k.capitalize(), Units.format_si(v, UNITS.get(k, ""))])

	if total <= 0.0:
		return "Free"
	return "  |  ".join(parts)


func _on_research_pressed() -> void:
	if not showing:
		self.visible = true
	else:
		self.visible = false
	showing = not showing
