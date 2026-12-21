## PoliticsPage — built entirely in code; attach to a bare Control node in the scene.
extends Control

signal policy_changed(policy_id: String, value: Variant)
## The Factions tab wants Game's report — with the list, or only the selected government's
## detail (see FactionsPage).
signal factions_requested(full: bool)
## The player renamed their own government on the Factions tab.
signal player_name_changed(new_name: String)

## Maps policy_id → CheckBox or HSlider so load_policies() can update them.
var _controls: Dictionary = {}

## Maps slider policy_id → its numeric value Label / unit suffix, so the readout
## can be set explicitly instead of relying on the value_changed signal (which
## doesn't fire when a loaded value matches the slider's current/stepped value).
var _slider_labels: Dictionary = {}
var _slider_units:  Dictionary = {}

## Live mirror of the current policy values, used to compute the effect summary.
var _state: Dictionary = {}

## Maps effect key → value Label in the "Current Effects" summary.
var _effect_labels: Dictionary = {}

## Live exposure from Game, or -1 before it has said. See _set_risk.
var _live_risk: float = -1.0
var _live_cap: float = -1.0       # the capability stock behind it, or -1 before a run
var _live_und: float = -1.0       # and the understanding

## The page's two tabs: the policies, and the governments the player knows of.
var _tabs: TabContainer = null
var _factions: FactionsPage = null

# ── Lifecycle ─────────────────────────────────────────────────────────────────

## Swallow mouse-wheel events so scrolling over this panel doesn't zoom the
## solar-system camera behind it.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		accept_event()

func _ready() -> void:
	PanelBackground.attach(self)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical   = Control.SIZE_EXPAND_FILL
	_build_ui()

# ── UI construction ───────────────────────────────────────────────────────────

func _build_ui() -> void:
	_tabs = TabContainer.new()
	_tabs.name = "Tabs"
	_tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The page draws the frame (PanelBackground); the tabs' body drawing one too put a second
	# outline a pixel inside the first.
	_tabs.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_tabs)

	var scroll := ScrollContainer.new()
	scroll.name = "Policies"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode   = ScrollContainer.SCROLL_MODE_AUTO
	_tabs.add_child(scroll)

	_factions = FactionsPage.new()
	_factions.name = "Factions"
	_factions.report_requested.connect(func(full: bool) -> void: factions_requested.emit(full))
	_factions.player_name_changed.connect(func(nm: String) -> void: player_name_changed.emit(nm))
	_tabs.add_child(_factions)

	var outer := MarginContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("margin_left",   10)
	outer.add_theme_constant_override("margin_right",  10)
	outer.add_theme_constant_override("margin_top",    10)
	outer.add_theme_constant_override("margin_bottom", 10)
	scroll.add_child(outer)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 4)
	outer.add_child(vbox)

	# Page title
	var title := Label.new()
	title.text = "Politics & Policy"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", UIPalette.TITLE)
	vbox.add_child(title)

	# Live effect summary, computed from the current policy state.
	_state = PoliticsData.default_state()
	_build_effects_summary(vbox)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	# One section per category
	for cat: String in PoliticsData.CATEGORIES:
		var cat_policies: Array = []
		for p: Dictionary in PoliticsData.POLICIES:
			if p["category"] == cat:
				cat_policies.append(p)
		if cat_policies.is_empty():
			continue
		_build_category(vbox, cat, cat_policies)

func _build_category(parent: VBoxContainer, cat: String, policies: Array) -> void:
	var cat_color: Color = PoliticsData.CATEGORY_COLORS.get(cat, Color.WHITE)

	# Category header label
	var cat_lbl := Label.new()
	cat_lbl.text = cat.to_upper()
	cat_lbl.add_theme_font_size_override("font_size", 11)
	cat_lbl.add_theme_color_override("font_color", cat_color)
	parent.add_child(cat_lbl)

	# Thin coloured separator
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", cat_color)
	parent.add_child(sep)

	for policy: Dictionary in policies:
		_build_policy_row(parent, policy)

	# Small gap after each category
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	parent.add_child(gap)

func _build_policy_row(parent: VBoxContainer, policy: Dictionary) -> void:
	var pid: String = policy["id"]

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)

	# Left column: name + description ─────────────────────────────────────────
	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_col)

	var name_lbl := Label.new()
	name_lbl.text = policy["name"]
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.add_theme_color_override("font_color", UIPalette.TITLE)
	text_col.add_child(name_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = policy["desc"]
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", UIPalette.DIM)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(desc_lbl)

	# Right column: CheckBox or slider ────────────────────────────────────────
	if policy["type"] == "toggle":
		var cb := CheckBox.new()
		cb.button_pressed = bool(policy["default"])
		cb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cb.toggled.connect(func(pressed: bool) -> void:
			_state[pid] = pressed
			_refresh_effects()
			policy_changed.emit(pid, pressed)
		)
		row.add_child(cb)
		_controls[pid] = cb
	else:
		# Vertical stack: value label on top, slider below
		var slider_col := VBoxContainer.new()
		slider_col.custom_minimum_size = Vector2(130, 0)
		slider_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(slider_col)

		var unit: String = policy.get("unit", "")
		var val_lbl := Label.new()
		val_lbl.text = _fmt_slider_value(float(policy["default"]), unit)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val_lbl.add_theme_font_size_override("font_size", 12)
		val_lbl.add_theme_color_override("font_color", UIPalette.VALUE)
		slider_col.add_child(val_lbl)
		_slider_labels[pid] = val_lbl
		_slider_units[pid]  = unit

		var slider := HSlider.new()
		slider.min_value = float(policy["min"])
		slider.max_value = float(policy["max"])
		slider.step      = float(policy["step"])
		slider.value     = float(policy["default"])
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value_changed.connect(func(v: float) -> void:
			val_lbl.text = _fmt_slider_value(v, unit)
			_state[pid] = v
			_refresh_effects()
			policy_changed.emit(pid, v)
		)
		slider_col.add_child(slider)
		_controls[pid] = slider

# ── Public API ────────────────────────────────────────────────────────────────

## Whether the Factions tab is what the player is looking at — Game only builds the report then.
func factions_visible() -> bool:
	return _factions != null and _factions.is_visible_in_tree()

## Game's report of the known governments (Game.faction_report), for the Factions tab.
func set_factions(report: Dictionary) -> void:
	if _factions:
		_factions.set_report(report)

## The government the Factions tab has selected, so Game can send its detail.
func selected_faction() -> String:
	return _factions.selected_id() if _factions else ""

## Bring the Factions tab to the front.
func show_factions() -> void:
	if _tabs and _factions:
		_tabs.current_tab = _factions.get_index()

## Sync all controls to match a saved policy state (e.g. after loading a game).
func load_policies(state: Dictionary) -> void:
	for pid: String in _controls:
		if not state.has(pid):
			continue
		_state[pid] = state[pid]
		var ctrl: Node = _controls[pid]
		if ctrl is CheckBox:
			(ctrl as CheckBox).button_pressed = bool(state[pid])
		elif ctrl is HSlider:
			# Set silently (avoids spurious policy_changed emits during load), then
			# read the snapped value back and update the label explicitly so the
			# number always matches the slider — even when no value_changed fires.
			var slider := ctrl as HSlider
			slider.set_value_no_signal(float(state[pid]))
			_set_slider_label(pid, slider.value)
			_state[pid] = slider.value
	_refresh_effects()

## Update a slider's numeric readout to match a value (with its unit suffix).
func _set_slider_label(pid: String, value: float) -> void:
	if _slider_labels.has(pid):
		(_slider_labels[pid] as Label).text = _fmt_slider_value(value, _slider_units.get(pid, ""))

## Format a slider value with its unit.  Policy sliders use whole-number steps, so
## show them as integers — GDScript's % operator has no %g specifier (using one
## makes the whole format fail and print the literal "%g%s").
func _fmt_slider_value(value: float, unit: String) -> String:
	return "%d%s" % [int(round(value)), unit]

# ── Live effect summary ─────────────────────────────────────────────────────

## Build the "Current Effects" panel that shows the live policy multipliers.
func _build_effects_summary(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	var style := UIPalette.inset()
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var hdr := Label.new()
	hdr.text = "CURRENT EFFECTS"
	hdr.add_theme_font_size_override("font_size", 11)
	hdr.add_theme_color_override("font_color", UIPalette.HEADER)
	box.add_child(hdr)

	var rows: Array = [
		["science",    "Science output"],
		["compute",    "Compute"],
		["minerals",   "Matter output"],
		["energy",     "Energy output"],
		["pop_growth", "Population growth"],
		["capacity",   "Carrying capacity"],
		["life_exp",   "Life expectancy"],
		["co2",        "CO₂ emissions"],
		["risk",       "Existential risk"],
	]
	for r: Array in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		box.add_child(row)

		var name_lbl := Label.new()
		name_lbl.text = r[1]
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.add_theme_color_override("font_color", UIPalette.TEXT)
		row.add_child(name_lbl)

		var val_lbl := Label.new()
		val_lbl.add_theme_font_size_override("font_size", 12)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val_lbl)
		_effect_labels[r[0]] = val_lbl

	_refresh_effects()

## Recompute every effect label from the live policy state.
func _refresh_effects() -> void:
	if _effect_labels.is_empty():
		return
	_set_effect("science",    PoliticsData.science_mult(_state),       false)
	_set_effect("compute",    PoliticsData.compute_mult(_state),       false)
	_set_effect("minerals",   PoliticsData.minerals_mult(_state),      false)
	_set_effect("energy",     PoliticsData.energy_mult(_state),        false)
	_set_effect("pop_growth", PoliticsData.pop_growth_mult(_state),    false)
	_set_effect("capacity",   PoliticsData.pop_capacity_mult(_state),  false)
	_set_effect_years("life_exp", PoliticsData.life_expectancy_bonus(_state))
	# CO₂: a multiplier below 1.0 is the beneficial direction.
	_set_effect("co2",        PoliticsData.co2_mult(_state),           true)
	_set_risk(_settled_risk())

## Update one effect label's text and colour.  `lower_is_better` flips the
## green/red sense (used for CO₂, where less is good).
func _set_effect(key: String, m: float, lower_is_better: bool) -> void:
	var lbl: Label = _effect_labels.get(key, null)
	if lbl == null:
		return
	var pct: int = int(round((m - 1.0) * 100.0))
	lbl.text = "×%.2f  (%+d%%)" % [m, pct]
	if pct == 0:
		lbl.add_theme_color_override("font_color", UIPalette.NEUTRAL)
	else:
		var beneficial: bool = (m < 1.0) if lower_is_better else (m > 1.0)
		lbl.add_theme_color_override("font_color",
			UIPalette.GOOD if beneficial else UIPalette.BAD)

## Effect shown as a year delta (life expectancy): "+12 yr".  More is better.
func _set_effect_years(key: String, years: float) -> void:
	var lbl: Label = _effect_labels.get(key, null)
	if lbl == null:
		return
	lbl.text = "%+d yr" % int(round(years))
	if abs(years) < 0.5:
		lbl.add_theme_color_override("font_color", UIPalette.NEUTRAL)
	else:
		lbl.add_theme_color_override("font_color",
			UIPalette.GOOD if years > 0.0 else UIPalette.BAD)

## Capability the civilisation does not understand, as a percentage. Lower is better, and zero
## is reachable — it is the one reading here that can be driven to a true zero and kept there.
##
## TWO numbers when they differ: where it is now, and where these settings take it. Capability
## and understanding are stocks that walk towards a setting over centuries, so a page showing
## only the settled figure would report a slider as having already worked — and the lag between
## moving it and the stock answering is the whole of the decision.
func _set_risk(settled: float) -> void:
	var lbl: Label = _effect_labels.get("risk", null)
	if lbl == null:
		return
	var shown: float = _live_risk if _live_risk >= 0.0 else settled
	if _live_risk >= 0.0 and absf(_live_risk - settled) >= 0.005:
		lbl.text = "%d%%  →  %d%%" % [
			int(round(_live_risk * 100.0)), int(round(settled * 100.0))]
	else:
		lbl.text = "%d%%" % int(round(shown * 100.0))
	# Green when low, red when high.
	lbl.add_theme_color_override("font_color",
		UIPalette.GOOD.lerp(UIPalette.BAD, clampf(shown / 0.5, 0.0, 1.0)))


## What the exposure actually IS right now, pushed in by Game. Negative means "not told yet",
## which is what the page shows before a run is under way.
## `cap` and `und` are the two stocks behind it, so the settled figure can be forecast from
## where they stand rather than from nothing: they are ratchets, and a forecast that ignored
## them showed investment cut to zero settling at 18% while the live figure stayed at 78%.
func set_live_risk(now: float, cap: float = -1.0, und: float = -1.0) -> void:
	if is_equal_approx(now, _live_risk) and is_equal_approx(cap, _live_cap) \
			and is_equal_approx(und, _live_und):
		return
	_live_risk = now
	_live_cap = cap
	_live_und = und
	_set_risk(_settled_risk())

## Where the exposure settles at the page's settings — see PoliticsData.settled_risk.
func _settled_risk() -> float:
	if _live_cap < 0.0:
		return PoliticsData.existential_risk(_state)
	return PoliticsData.settled_risk(_state, _live_cap, maxf(_live_und, 0.0))
