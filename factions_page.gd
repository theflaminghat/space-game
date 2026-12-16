class_name FactionsPage
extends Control

## The politics page's Factions tab: every government the player knows of, and what is known of
## each — its species and temperament, the systems of it that can be seen and what they show,
## the standing between it and us, and the record of what has passed.
##
## Built in code.  Game pushes Game.faction_report() through set_report(): the list of every known
## government, and the full detail of the selected one.  The page asks for a report
## (report_requested) whenever it comes into view — the whole of it, because a paused game does not
## refresh the UI on its own and paused is when a page like this gets read — and for the detail
## alone whenever a different government is selected, because only the selected one's detail is
## ever worked out.

signal report_requested(full: bool)

## Widths of the known-systems table's columns, left to right.
const SYSTEM_COLUMNS: Array = [
	["System", 150], ["Distance", 80], ["Standing", 90], ["Observed", 110],
	["Dyson swarm", 90], ["Telescopes", 80], ["Lasers", 60], ["Missiles", 70], ["Berserkers", 80],
]
## Width of the year column in the record.
const YEAR_COLUMN: int = 70
## Systems listed before the table folds: a large government shows forty, and the record below it
## — what has passed with it — is the part that is read.
const SYSTEMS_FOLDED: int = 12

var _list_rows: Array = []
var _detail_rec: Dictionary = {}
var _selected_id: String = ""
var _filter: String = ""
## Whether the systems table shows every system or only the nearest SYSTEMS_FOLDED.
var _all_systems: bool = false
## What the list and the detail were last built from, so a refresh that changes nothing rebuilds
## nothing — and the list keeps its scroll and the detail its place.
var _list_sig: String = ""
var _detail_sig: int = 0

var _count_lbl: Label = null
var _filter_box: LineEdit = null
var _list: ItemList = null
var _detail: VBoxContainer = null
## Item index → government id, for the list as last built.
var _ids: Array = []


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			report_requested.emit(true))


func _build_ui() -> void:
	var split := HSplitContainer.new()
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	split.split_offset = 300
	add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(260, 0)
	left.add_theme_constant_override("separation", 6)
	split.add_child(left)

	_count_lbl = _label("KNOWN GOVERNMENTS", 11, UIPalette.HEADER)
	left.add_child(_count_lbl)

	# A run that has filled the galaxy knows of a thousand governments.
	_filter_box = LineEdit.new()
	_filter_box.placeholder_text = "Filter by name or species"
	_filter_box.clear_button_enabled = true
	_filter_box.text_changed.connect(func(t: String) -> void:
		_filter = t.strip_edges().to_lower()
		_list_sig = ""
		_rebuild_list())
	left.add_child(_filter_box)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.select_mode = ItemList.SELECT_SINGLE
	_list.item_selected.connect(func(i: int) -> void:
		if i >= 0 and i < _ids.size() and str(_ids[i]) != _selected_id:
			_selected_id = str(_ids[i])
			_all_systems = false
			report_requested.emit(false))
	left.add_child(_list)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	split.add_child(scroll)

	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	scroll.add_child(pad)

	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 4)
	pad.add_child(_detail)
	_show_detail()


# ── Public API ────────────────────────────────────────────────────────────────

## Replace what is shown with Game's latest report: {"list": [...], "detail": {...}}.  A report
## without a list refreshes only the detail.
func set_report(report: Dictionary) -> void:
	if report.has("list"):
		_list_rows = report["list"]
	_detail_rec = report.get("detail", {})
	# Game sends the detail of the selected government, or the nearest's when nothing listed was
	# selected — and then that one is the selection.
	if not _detail_rec.is_empty():
		_selected_id = str(_detail_rec["id"])
	var sig: String = ""
	for rec: Dictionary in _list_rows:
		sig += "%s|%s|%s|%d;" % [str(rec["id"]), str(rec["name"]), _shown(rec), int(rec["n"])]
	if sig != _list_sig:
		_list_sig = sig
		_rebuild_list()
	else:
		_select_in_list()
	_show_detail()


## The government whose details are showing, or "" for none.
func selected_id() -> String:
	return _selected_id


## Select a government, as if it had been clicked in the list; its detail comes with the next report.
func select(id: String) -> void:
	if id != _selected_id:
		_all_systems = false
	_selected_id = id
	_select_in_list()
	report_requested.emit(false)


## The colour the star map paints a system in this state, so the list and the map agree.
static func alignment_color(shown: String) -> Color:
	if shown == "gone":
		return UIPalette.DIM
	if shown == "" or shown == "unknown":
		return StarMapPanel.STATUS_COL_UNKNOWN
	return StarMapPanel.alignment_color(shown)


static func _shown(rec: Dictionary) -> String:
	return FactionIntel.shown_alignment(int(rec["n"]), rec["standing"], str(rec["attitude"]))


# ── The list ──────────────────────────────────────────────────────────────────

func _rebuild_list() -> void:
	_list.clear()
	_ids = []
	for rec: Dictionary in _list_rows:
		var name_: String = str(rec["name"])
		var race: String = str(rec["race"])
		if _filter != "" and not name_.to_lower().contains(_filter) \
				and not race.to_lower().contains(_filter):
			continue
		var n: int = int(rec["n"])
		var i: int = _list.add_item("%s  ·  %d" % [name_, n])
		_list.set_item_custom_fg_color(i, alignment_color(_shown(rec)))
		_list.set_item_tooltip(i, "%s · %s · %s" % [name_, race,
			"no systems seen" if n == 0 else "%d system%s seen, nearest %s" % [
				n, "" if n == 1 else "s", _fmt_ly(float(rec["nearest"]))]])
		_ids.append(str(rec["id"]))
	_count_lbl.text = "KNOWN GOVERNMENTS: %d" % _list_rows.size() if _filter == "" \
		else "KNOWN GOVERNMENTS: %d of %d" % [_ids.size(), _list_rows.size()]
	_select_in_list()


func _select_in_list() -> void:
	var at: int = _ids.find(_selected_id)
	if at >= 0:
		_list.select(at)
		_list.ensure_current_is_visible()
	else:
		_list.deselect_all()


# ── The detail ────────────────────────────────────────────────────────────────

func _show_detail() -> void:
	if _detail == null:
		return
	var sig: int = var_to_str(_detail_rec).hash()
	if sig == _detail_sig and _detail.get_child_count() > 0:
		return
	_detail_sig = sig
	for c: Node in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	if _detail_rec.is_empty():
		_detail.add_child(_label("No other civilisation has been detected." if _list_rows.is_empty()
			else "Select a government.", 12, UIPalette.DIM))
		return
	_build_detail(_detail_rec)


func _build_detail(rec: Dictionary) -> void:
	_detail.add_child(_label(str(rec["name"]), 18, UIPalette.TITLE))

	var temper: String = str(rec["temperament"])
	var att: String = str(rec["attitude"])
	# In the colour the star map's species view paints it, so the page names the colour too.
	var race_col: Color = UIPalette.VALUE
	if str(rec["race"]) == AllegianceData.HUMAN_RACE:
		race_col = StarMapPanel.STATUS_COL_HUMAN
	elif str(rec.get("race_id", "")) != "":
		race_col = Polities.race_color(str(rec["race_id"]))
	_fact("Species", str(rec["race"]), race_col)
	# Two traits, apart: what the government is, and how it regards us.  Only the second is a
	# colour the map paints it in.
	_fact("Temperament", "unconfirmed" if temper == "unknown" else temper)
	_fact("Attitude to us", "unconfirmed" if att == "unknown" else att, alignment_color(att))
	var since: float = float(rec["since"])
	_fact("Known since", FactionIntel.fmt_year(since) if since >= 0.0 else "before records")
	if bool(rec.get("client", false)):
		var was: String = str(rec["parent"])
		var at: float = float(rec["founded"])
		var how: String = "installed by our attack fleet"
		if was != "":
			how += " in place of %s" % was
		if at >= 0.0:
			how += " in %s" % FactionIntel.fmt_year(at)
		_fact("Origin", how)
	elif bool(rec["breakaway"]):
		var parent: String = str(rec["parent"])
		var founded: float = float(rec["founded"])
		var origin: String = "breakaway state"
		if parent != "":
			origin = "broke away from %s" % parent
			if founded >= 0.0:
				origin += " in %s" % FactionIntel.fmt_year(founded)
		_fact("Origin", origin)
	var systems: Array = rec["systems"]
	_fact("Standing", FactionIntel.standing_summary(rec["standing"], systems.size())
		if not systems.is_empty() else "no systems seen", alignment_color(_shown(rec)))
	if int(rec["owed"]) > 0:
		_fact("Retaliation owed", "%d strike%s, under the contact doctrine" % [
			int(rec["owed"]), "" if int(rec["owed"]) == 1 else "s"])
	if int(rec.get("punish_n", 0)) > 0:
		var pn: int = int(rec["punish_n"])
		var ps: int = int(rec.get("punish_strikes", 0))
		_fact("Allied punishment", "%d system%s to be punished for aggression against the alliance; %s" % [
			pn, "" if pn == 1 else "s",
			"no strike yet" if ps == 0 else "%d strike%s sent so far" % [ps, "" if ps == 1 else "s"]],
			StarMapPanel.STATUS_COL_ALLIED)
	if int(rec["inbound"]) > 0:
		_fact("Inbound", "%d projectile%s from its systems. Next arrival: %s" % [
			int(rec["inbound"]), "" if int(rec["inbound"]) == 1 else "s",
			FactionIntel.fmt_year(float(rec["next_arrival"]))], UIPalette.BAD)

	_section("KNOWN SYSTEMS (%d)" % systems.size())
	if systems.is_empty():
		_detail.add_child(_label("None of its systems is visible.", 11, UIPalette.DIM))
	else:
		var grid := GridContainer.new()
		grid.columns = SYSTEM_COLUMNS.size()
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 2)
		_detail.add_child(grid)
		for col: Array in SYSTEM_COLUMNS:
			var h := _label(str(col[0]), 11, UIPalette.HEADER)
			h.custom_minimum_size = Vector2(int(col[1]), 0)
			grid.add_child(h)
		var shown_n: int = systems.size() if _all_systems else mini(systems.size(), SYSTEMS_FOLDED)
		for k in range(shown_n):
			var row: Dictionary = systems[k]
			var cells: Array = [
				str(row["star"]),
				_fmt_ly(float(row["dist"])),
				FactionIntel.standing_label(str(row["standing"])),
				"now (probe)" if bool(row["probed"])
					else "%s ago" % Units.format_si(float(row["observed_ago"]), "yr"),
				str(row["dyson"]), str(row["telescopes"]), str(row["lasers"]),
				str(row["missiles"]), str(row["berserkers"]),
			]
			for v: String in cells:
				grid.add_child(_label(v, 12, UIPalette.DIM if v == "unknown" else UIPalette.TEXT))
		if systems.size() > SYSTEMS_FOLDED:
			var more := Button.new()
			more.text = ("Show the nearest %d" % SYSTEMS_FOLDED) if _all_systems \
				else ("Show all %d systems" % systems.size())
			more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			more.pressed.connect(func() -> void:
				_all_systems = not _all_systems
				_detail_sig = 0          # rebuild with the other fold
				_show_detail())
			_detail.add_child(more)

	_section("RECORD")
	var entries: Array = rec["log"]
	if entries.is_empty():
		_detail.add_child(_label("No entries.", 11, UIPalette.DIM))
	for e: Dictionary in entries:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		_detail.add_child(line)
		var y := _label(FactionIntel.fmt_year(float(e.get("year", 0.0))), 12, UIPalette.VALUE)
		y.custom_minimum_size = Vector2(YEAR_COLUMN, 0)
		line.add_child(y)
		var t := _label(str(e.get("text", "")), 12, UIPalette.TEXT)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_child(t)


## One "Key: value" line of the header.
func _fact(key: String, value: String, value_color: Color = UIPalette.VALUE) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	_detail.add_child(line)
	var k := _label(key + ":", 12, UIPalette.DIM)
	k.custom_minimum_size = Vector2(120, 0)
	line.add_child(k)
	var v := _label(value, 12, value_color)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_child(v)


func _section(text: String) -> void:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	_detail.add_child(gap)
	_detail.add_child(_label(text, 11, UIPalette.HEADER))
	_detail.add_child(HSeparator.new())


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


static func _fmt_ly(d: float) -> String:
	if d == INF:
		return "—"
	return ("%.1f ly" % d) if d < 1000.0 else Units.format_si(d, "ly")
