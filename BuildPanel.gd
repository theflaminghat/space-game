extends PanelContainer

## Each carries how many to act on, so a batch is one request rather than N clicks.
signal build_requested(planet_name: String, building_name: String, count: int)
signal demolish_requested(planet_name: String, building_name: String, count: int)
## Retrofit standing copies of this building into the next level up.
signal upgrade_requested(planet_name: String, building_name: String, count: int)
## How many of the standing copies are switched on.  Idle buildings cost nothing and do nothing.
signal active_changed(planet_name: String, building_name: String, count: int)
## Which building the panel is pointing at: the base name of the one open card while the panel is
## on screen, "" when every card is shut or the panel is not showing.  Game draws that structure's
## orbital lane highlighted, when it has one.  Said once per change.
signal focus_changed(planet_name: String, building_name: String)

@onready var build_list: VBoxContainer = $MarginContainer/VBoxContainer/ScrollContainer/BuildList

var current_planet: String = ""

## Cost line-item labels, tracked so affordability colouring can be refreshed live
## without rebuilding the whole list (which would reset scroll position).
## Each entry: { "label": Label, "key": String, "amount": float }
var _cost_items: Array = []

## Per-LEVEL mutable widgets, keyed by full building name ("Mine", "Mine II"), so a build,
## demolish, or upgrade can patch counts and button states in place instead of tearing down and
## recreating the whole list (which was the frame-stutter on every build).
## Each: { count, build[], demolish[], upgrade[], available, min_count }.
##
## Only for cards that have been OPENED: a card's levels are built the first time it is expanded
## (see _fill_card), so a level whose card nobody has opened has no row here.
var _rows: Dictionary = {}
## Per-FAMILY card state, keyed by base name: the header's total and construction badge, the body
## the levels go into, the latest catalogue entries for those levels, and whether they have been
## built yet, and the card's expander and body.  Each: { total, badge, detail, tiers, built,
## toggle, body }.
var _families: Dictionary = {}
## The one card that is open, by base name, or "".  Opening a card shuts every other: the list is
## long, two open cards are two screens of levels, and the one being read is the one in focus.
## Kept across a rebuild of the same world — research landing, a tab coming back — and dropped
## for a different one.
var _open_card: String = ""
## What focus_changed last said, as "planet|building", so it is said once.
var _focus_sent: String = "|"
## The catalogue's shape when the list was last built — every level's name and whether it is
## available — so apply_counts knows when patching is not enough.  It used to tell by the number
## of rows matching the catalogue, which a card that has not been opened no longer has.
var _shape: Array = []

## Batch sizes offered for build / demolish / upgrade.  Catalogue entries are single buildings,
## so infrastructure is raised by the hundred and one-at-a-time clicking is not a real option —
## and a developed world stands tens of thousands of a kind, which is what the larger two are for.
const BATCH_SIZES: Array = [1, 10, 100, 1000, 10000]
## Height of a batch button.  Its width is _batch_width(), the same for all of them.
const BATCH_BUTTON_H: float = 24.0

# Cost-label colours: ordinary text when affordable, dimmed when the player is short.
const COST_OK:    Color = UIPalette.TEXT
const COST_SHORT: Color = UIPalette.DISABLED

## What each line under a structure is ABOUT, so the card can be read down a column instead of
## sentence by sentence. The hues are the palette's and are shared with everywhere else they
## appear; what they mean here is this panel's business.
const LINE_MAKES: Color = UIPalette.POPULATION   ## what it produces
const LINE_BURNS: Color = UIPalette.MATTER       ## what it consumes to run
const LINE_DOES:  Color = UIPalette.COLONIES     ## what else it changes
const LINE_HOLDS: Color = UIPalette.GOOD         ## what it adds to this world's storage
const LINE_DRAWS: Color = UIPalette.LIFE         ## the power it draws just to stand


func _ready() -> void:
	# Hidden — another tab, the panel closed — the panel points at nothing, and shown again it
	# points at its open card again.
	visibility_changed.connect(_send_focus)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		accept_event()


func set_planet(planet_name: String, catalog: Array) -> void:
	if planet_name != current_planet:
		_open_card = ""
	current_planet = planet_name
	_populate(catalog)
	# Visibility is managed by the parent TabContainer / Game (this is a tab page now).

## Recolour cost line items against the player's current stockpiles without
## rebuilding the list.  `have` maps resource/compound name → amount held.
##
## The retrofit buttons are re-gated here too.  Whether one can be afforded moves with the stock,
## not with the roster, and this is the pass that runs while the roster stands still — so they
## used to stay greyed after the materials arrived, or live after they were spent.
func refresh_affordability(have: Dictionary) -> void:
	for item: Dictionary in _cost_items:
		var enough: bool = float(have.get(item["key"], 0.0)) >= float(item["amount"])
		(item["label"] as Label).modulate = COST_OK if enough else COST_SHORT
	for bname: String in _rows:
		var r: Dictionary = _rows[bname]
		var ups: Array = r.get("upgrade", [])
		if ups.is_empty():
			continue
		var can_up: bool = bool(r.get("upgrade_open", false))
		var up_cost: Dictionary = r.get("upgrade_cost", {})
		for res: String in up_cost:
			if float(have.get(res, 0.0)) < float(up_cost[res]):
				can_up = false
		var free: int = int(r.get("upgrade_free", 0))
		for i in range(mini(ups.size(), BATCH_SIZES.size())):
			(ups[i] as Button).disabled = not can_up or free < int(BATCH_SIZES[i])

## Fast in-place update after a build/demolish: patch counts, construction badges, the demolish
## button's disabled state, and affordability — recreating no nodes.  Falls back to a full rebuild
## only when the row set or a building's availability changed (a planet/research/colony change
## reshapes the list).  This is what keeps building from stuttering every click.
## Cheap per-frame refresh of the green/red split alone.  Supply moves continuously as fuel
## drains or a mine catches up, none of which touches the roster — so this cannot ride on
## apply_counts(), which only runs when a building is raised or demolished.  `factors` is the
## world's { building name -> share of inputs met } straight out of Game._fuel_factor; anything
## absent from it consumes nothing and is always fully running.
func refresh_supply(factors: Dictionary) -> void:
	for bname: String in _rows:
		var r: Dictionary = _rows[bname]
		var bar = r.get("supply_bar", null)
		if bar == null:
			continue
		var asl: HSlider = r.get("active_slider", null)
		if asl == null:
			continue
		_apply_supply(bar, r.get("active_label", null), int(asl.value), int(asl.max_value),
			float(factors.get(bname, 1.0)))


func apply_counts(catalog: Array) -> void:
	# A level added, gone, or newly available lays the list out differently: rebuild.
	if _catalog_shape(catalog) != _shape:
		_populate(catalog)
		return
	var have_all: Dictionary = {}
	var fam_total: Dictionary = {}    # base name → standing across every level
	var fam_queued: Dictionary = {}   # base name → under construction across every level
	var fam_tiers: Dictionary = {}    # base name → this pass's entries, for a card opened later
	for building: Dictionary in catalog:
		var bname: String = str(building["name"])
		var count: int = int(building.get("count", 0))
		var base: String = str(building.get("base_name", bname))
		if not fam_tiers.has(base):
			fam_tiers[base] = []
		(fam_tiers[base] as Array).append(building)
		fam_total[base]  = int(fam_total.get(base, 0)) + count
		fam_queued[base] = int(fam_queued.get(base, 0)) + int(building.get("in_progress", 0))
		for k: String in (building.get("have", {}) as Dictionary):
			have_all[k] = building["have"][k]
		if not _rows.has(bname):
			continue      # its card has not been opened: there is nothing built to patch
		var r: Dictionary = _rows[bname]
		(r["count"] as Label).text = str(count)
		# A level's first copy finishing gives it something to switch off.  The row is made here,
		# in place: the list's shape does not change, so nothing else would ever make it.
		if count > 0 and r.get("active_slider", null) == null:
			_add_active_row(r, building, count)
		# The slider's ceiling is the standing count, so building or demolishing moves it.
		var asl: HSlider = r.get("active_slider", null)
		if asl != null:
			var act: int = clampi(int(building.get("active", count)), 0, count)
			if int(asl.max_value) != count or int(asl.value) != act:
				asl.set_block_signals(true)
				asl.max_value = count
				asl.value = act
				asl.set_block_signals(false)
			# Refresh the green/red split every pass: supply moves on its own as fuel runs
			# down or a mine catches up, with no slider event to hang it off.
			_apply_supply(r.get("supply_bar", null), r.get("active_label", null),
				act, count, float(building.get("supply", 1.0)))
		# Each batch button is gated on whether that many can actually be acted on.
		var dem: Array = r["demolish"]
		var ups: Array = r["upgrade"]
		var bld: Array = r["build"]
		var can_up: bool = bool(building.get("can_upgrade", false))
		var free: int = int(building.get("upgrade_free", count))
		r["upgrade_open"] = bool(building.get("upgrade_open", can_up))
		r["upgrade_cost"] = building.get("upgrade_cost", {})
		r["upgrade_free"] = free
		# A capped family runs out of room as it is built, and a swarm array as the swarm fills,
		# launched satellites included, so the "+" buttons have to be patched here too —
		# everything else leaves them as _populate set them.
		var cap: int = int(r.get("max_count", 0))
		var room: int = int(building.get("build_room", 1 << 24))
		var bounded: bool = cap > 0 or int(building.get("swarm_panels", 0)) > 0
		for i in range(BATCH_SIZES.size()):
			var n: int = int(BATCH_SIZES[i])
			if i < dem.size():
				(dem[i] as Button).disabled = count - n < int(r["min_count"])
			if i < ups.size():
				(ups[i] as Button).disabled = not can_up or free < n
			if bounded and i < bld.size():
				(bld[i] as Button).disabled = not bool(r.get("available", true)) \
					or not bool(r.get("buildable", true)) or n > room
		var cap_lbl: Label = r.get("cap_label", null)
		if cap > 0 and cap_lbl != null:
			cap_lbl.text = _cap_text(cap, room, count)
	for base: String in _families:
		var f: Dictionary = _families[base]
		if fam_tiers.has(base):
			var fresh: Array = fam_tiers[base]
			fresh.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return int(a.get("level", 1)) < int(b.get("level", 1)))
			f["tiers"] = fresh
		(f["total"] as Label).text = str(int(fam_total.get(base, 0)))
		var badge: Label = f["badge"]
		var q: int = int(fam_queued.get(base, 0))
		badge.text = "+%d⚙" % q
		badge.visible = q > 0
	refresh_affordability(have_all)


## The Active slider's track, drawn in two tones: green for the buildings whose inputs are
## actually being met, red for the ones switched on that cannot run.  Lives as a child of the
## slider with show_behind_parent set, so it replaces the track the theme would have drawn.
class SupplyBar extends Control:
	var running: float = 0.0     # 0..1 of the FULL width — green
	var starved: float = 0.0     # 0..1 of the FULL width — red, drawn after the green

	func set_split(run_frac: float, starve_frac: float) -> void:
		running = clampf(run_frac, 0.0, 1.0)
		starved = clampf(starve_frac, 0.0, 1.0 - running)
		queue_redraw()

	## Track height and how it sits inside the slider's full height.  Drawn as a band rather
	## than filling the control, so it reads as a slider track and leaves room for the grabber
	## to stand proud of it.
	const TRACK_H: float = 6.0

	func _draw() -> void:
		var w: float = size.x
		var y: float = (size.y - TRACK_H) * 0.5
		# Unlit remainder: standing buildings the player has deliberately switched off.
		draw_rect(Rect2(0.0, y, w, TRACK_H), UIPalette.RAISED)
		if running > 0.0:
			draw_rect(Rect2(0.0, y, w * running, TRACK_H), UIPalette.GOOD)
		if starved > 0.0:
			draw_rect(Rect2(w * running, y, w * starved, TRACK_H), UIPalette.BAD)


## Set the green/red split and annotate the count label when some are starved.  `supply` is the
## share of this type's inputs being met (Game passes it per building type).
func _apply_supply(bar: Control, lbl: Label, act: int, count: int, supply: float) -> void:
	if bar == null or count <= 0:
		return
	var authorised: float = float(act) / float(count)
	var run_frac: float = authorised * clampf(supply, 0.0, 1.0)
	(bar as SupplyBar).set_split(run_frac, authorised - run_frac)
	var running_n: int = int(floor(float(act) * clampf(supply, 0.0, 1.0)))
	if lbl == null:
		return
	if act > 0 and running_n < act:
		# Say what is actually running, and colour the readout to match the bar.
		lbl.text = "%d of %d / %d" % [running_n, act, count]
		lbl.modulate = UIPalette.BAD
		lbl.tooltip_text = "%d switched on, %d running — the rest are short of inputs" % [
			act, running_n]
	else:
		lbl.text = "%d / %d" % [act, count]
		lbl.modulate = UIPalette.VALUE
		lbl.tooltip_text = ""

## Every level's name and availability, in catalogue order: what decides the list's layout.
static func _catalog_shape(catalog: Array) -> Array:
	var out: Array = []
	for b: Dictionary in catalog:
		out.append("%s|%s" % [str(b["name"]), str(bool(b.get("available", true)))])
	return out

func _populate(catalog: Array) -> void:
	_cost_items.clear()
	_rows.clear()
	_families.clear()
	_shape = _catalog_shape(catalog)
	for child in build_list.get_children():
		child.queue_free()

	# Group twice: by category for the sections, then by BASE NAME so every level of a building
	# lands in the same card.  Dictionary keys keep insertion order, so families appear in
	# catalogue order and levels in level order.
	var by_cat: Dictionary = {}
	for building in catalog:
		var cat: String = str(building.get("category", "other"))
		var base: String = str(building.get("base_name", building["name"]))
		if not by_cat.has(cat):
			by_cat[cat] = {}
		var fams: Dictionary = by_cat[cat]
		if not fams.has(base):
			fams[base] = []
		(fams[base] as Array).append(building)

	var cats: Array = []
	for c: String in BuildingData.CATEGORY_ORDER:
		if by_cat.has(c):
			cats.append(c)
	for c: String in by_cat:
		if c not in BuildingData.CATEGORY_ORDER:
			cats.append(c)

	for cat: String in cats:
		var fams2: Dictionary = by_cat[cat]
		_add_category_header(cat, fams2.size())   # count families, not individual levels
		for base: String in fams2:
			var tiers: Array = fams2[base]
			tiers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return int(a.get("level", 1)) < int(b.get("level", 1)))
			_add_building_card(base, tiers)
	# The card that was open before the rebuild, if this world still lists it.
	_set_open(_open_card)

## Open one card and shut every other — or, with "", shut them all.
func _set_open(base_name: String) -> void:
	_open_card = base_name if _families.has(base_name) else ""
	for b: String in _families:
		var f: Dictionary = _families[b]
		var open: bool = b == _open_card
		if open:
			_fill_card(b)
		(f["body"] as Control).visible = open
		(f["toggle"] as Button).text = ("▼  " if open else "▶  ") + b
	_send_focus()

## Tell Game what the panel is pointing at, if that has changed.
func _send_focus() -> void:
	var focus: String = _open_card if is_visible_in_tree() else ""
	var key: String = "%s|%s" % [current_planet, focus]
	if key == _focus_sent:
		return
	_focus_sent = key
	focus_changed.emit(current_planet, focus)

## Section heading above each group of buildings.
func _add_category_header(cat: String, count: int) -> void:
	var header := Label.new()
	header.text = "%s  (%d)" % [
		str(BuildingData.CATEGORY_LABELS.get(cat, cat.capitalize())), count]
	header.add_theme_font_size_override("font_size", 12)
	header.add_theme_color_override("font_color",
		BuildingData.CATEGORY_COLORS.get(cat, UIPalette.TEXT))
	build_list.add_child(header)

## One building FAMILY as a single collapsible card: the header carries the base name and the
## total standing across every level, and the body lists each level in turn with its own output,
## cost, and controls.  Grouping them keeps the catalogue the same length it was before levels
## existed, and puts a building's whole upgrade path in one place.
func _add_building_card(base_name: String, tiers: Array) -> void:
	var total: int = 0
	var queued: int = 0
	var any_live: bool = false
	for t: Dictionary in tiers:
		total  += int(t.get("count", 0))
		queued += int(t.get("in_progress", 0))
		if bool(t.get("available", true)) or int(t.get("count", 0)) > 0:
			any_live = true

	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 0)

	# Header: expander + name, then the construction badge and the family total.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)

	var toggle := Button.new()
	toggle.flat = true
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle.text = "▶  " + base_name
	if not any_live:
		toggle.modulate = UIPalette.DISABLED
	header.add_child(toggle)

	var badge := Label.new()
	badge.text = "+%d⚙" % queued
	badge.add_theme_font_size_override("font_size", 11)
	badge.modulate = UIPalette.WARN
	badge.tooltip_text = "Under construction (limited by this world's manufacturing capacity)"
	badge.visible = queued > 0
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(badge)

	var total_label := Label.new()
	total_label.text                 = str(total)
	total_label.custom_minimum_size  = Vector2(28, 0)
	total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	total_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	total_label.add_theme_font_size_override("font_size", 13)
	total_label.tooltip_text = "Total standing across all levels"
	header.add_child(total_label)
	card.add_child(header)

	# Body: one block per level, collapsed by default — and EMPTY until the card is first opened.
	# Building every level of every card up front was about 3 200 controls for a list that opens
	# with all of them folded away, and it was most of what opening this tab cost.
	var body := MarginContainer.new()
	body.add_theme_constant_override("margin_left", 16)
	body.add_theme_constant_override("margin_bottom", 6)
	body.visible = false
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 2)
	body.add_child(detail)
	card.add_child(body)

	toggle.pressed.connect(func() -> void:
		_set_open("" if body.visible else base_name))

	_families[base_name] = {"total": total_label, "badge": badge, "detail": detail,
		"tiers": tiers, "built": false, "body": body, "toggle": toggle}
	build_list.add_child(card)

## Build a card's levels, the first time it is opened, from the latest catalogue entries
## apply_counts has handed the family — so they come up current, not as the list was built.
func _fill_card(base_name: String) -> void:
	var f: Dictionary = _families.get(base_name, {})
	if f.is_empty() or bool(f["built"]):
		return
	f["built"] = true
	var detail: VBoxContainer = f["detail"]
	var tiers: Array = f["tiers"]
	for i in range(tiers.size()):
		if i > 0:
			var sep := HSeparator.new()
			sep.modulate = Color(1.0, 1.0, 1.0, 0.12)
			detail.add_child(sep)
		_add_tier_block(detail, tiers[i] as Dictionary, tiers.size() > 1)

## One level inside a family card: its heading and count, what it produces, what it costs, and
## the controls to build, demolish, or retrofit it.
func _add_tier_block(parent: VBoxContainer, building: Dictionary, show_level: bool) -> void:
	var bname:     String = str(building["name"])
	var available: bool = building.get("available", true)
	var count:     int  = building.get("count", 0)
	var buildable: bool = building.get("buildable", true)
	var min_count: int  = building.get("min_count", 0)
	var max_count: int  = building.get("max_count", 0)
	# How many more of this family the world will take — Game.BUILD_ROOM_UNLIMITED for anything
	# with no cap, which is everything but the Shkadov Mirror and the swarm's arrays.
	var room:      int  = int(building.get("build_room", 1 << 24))
	var dimmed:    bool = not available and count == 0

	# Level heading + this level's own count.  A single-level building skips the heading, but the
	# count label is still created (hidden) so apply_counts can patch every row uniformly.
	var count_label := Label.new()
	if show_level:
		var head := HBoxContainer.new()
		var lvl := Label.new()
		lvl.text = "Level %d" % int(building.get("level", 1))
		lvl.add_theme_font_size_override("font_size", 11)
		lvl.modulate = UIPalette.TITLE if not dimmed else UIPalette.DISABLED
		lvl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(lvl)
		count_label.text = str(count)
		count_label.add_theme_font_size_override("font_size", 11)
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count_label.custom_minimum_size = Vector2(28, 0)
		head.add_child(count_label)
		parent.add_child(head)
	else:
		count_label.visible = false
		parent.add_child(count_label)

	var prod_text := _format_production(building.get("production", {}))
	if prod_text != "":
		parent.add_child(_detail_label(prod_text,
			LINE_MAKES if not dimmed else UIPalette.DISABLED))

	# Fuel draw - this plant only runs while the world can feed it.
	var fuel_text := _format_consumption(building.get("consumption", {}))
	if fuel_text != "":
		var fuel_label := _detail_label(fuel_text,
			LINE_BURNS if not dimmed else UIPalette.DISABLED)
		fuel_label.tooltip_text = "Burns fuel from this world's inventory; a plant that can't be fed throttles."
		parent.add_child(fuel_label)

	# Special infrastructure effects (e.g. Space Elevator launch discounts).
	var eff_text := _format_effects(building)
	if eff_text != "":
		parent.add_child(_detail_label(eff_text,
			LINE_DOES if not dimmed else UIPalette.DISABLED))

	# A structure there can only be one of says so.  Without this the row is a line of greyed-out
	# "+" buttons, which reads as "you cannot afford this" when it means "you already have it".
	var cap_label: Label = null
	if max_count > 0:
		cap_label = _detail_label(_cap_text(max_count, room, count), UIPalette.TEXT)
		parent.add_child(cap_label)

	# Storage contribution (storage buildings only).
	var stor: Dictionary = building.get("storage", {})
	if not stor.is_empty():
		parent.add_child(_detail_label(_format_storage(stor), LINE_HOLDS))

	# Cost, or the research still standing in the way.
	if available:
		var cost: Dictionary = building.get("cost", {})
		var have: Dictionary = building.get("have", {})
		var cost_box := HBoxContainer.new()
		cost_box.add_theme_constant_override("separation", 8)
		# One label per cost item so resources the player can't afford dim individually.
		for key: String in cost:
			var amount: float = float(cost[key])
			if amount <= 0.0:
				continue
			var affordable: bool = float(have.get(key, 0.0)) >= amount
			var item := Label.new()
			item.text = Units.format_cost_component(key, amount)
			item.add_theme_font_size_override("font_size", 11)
			item.modulate = COST_OK if affordable else COST_SHORT
			cost_box.add_child(item)
			_cost_items.append({"label": item, "key": key, "amount": amount})
		parent.add_child(cost_box)
	elif count == 0:
		var req_id: String = building.get("requires", "")
		parent.add_child(_detail_label(
			"Requires: " + req_id.replace("_", " ").capitalize(), UIPalette.DISABLED))

	# Running cost — nothing operates for free, so this is what each switched-on copy draws.
	var upkeep: float = float(building.get("upkeep", 0.0))
	if upkeep > 0.0:
		var up_lbl := _detail_label("Draws %s/day to run" % Units.format_si(upkeep, "J"),
			LINE_DRAWS if not dimmed else UIPalette.DISABLED)
		up_lbl.tooltip_text = "Maintenance power, drawn while the building is switched on"
		parent.add_child(up_lbl)

	# Build / demolish / upgrade, each in batches of BATCH_SIZES — at single-building scale you
	# raise infrastructure by the hundred, so one-at-a-time clicking is not a real option.
	var demolish_btns: Array = []
	var batch_size := Vector2(_batch_width(), BATCH_BUTTON_H)
	var build_btns: Array = []
	var upgrade_btns: Array = []

	var build_row := HBoxContainer.new()
	build_row.add_theme_constant_override("separation", 4)
	var build_lbl := Label.new()
	build_lbl.text = "Build"
	build_lbl.add_theme_font_size_override("font_size", 10)
	build_lbl.custom_minimum_size = Vector2(52, 0)
	build_lbl.modulate = UIPalette.TEXT
	build_row.add_child(build_lbl)
	for n: int in BATCH_SIZES:
		var b := Button.new()
		b.text = "+%d" % n
		b.custom_minimum_size = batch_size
		b.disabled = not available or not buildable or n > room
		b.pressed.connect(_on_build_pressed.bind(bname, n))
		UISound.mark(b, UISound.SELECT)
		build_row.add_child(b)
		build_btns.append(b)
	parent.add_child(build_row)

	var dem_row := HBoxContainer.new()
	dem_row.add_theme_constant_override("separation", 4)
	var dem_lbl := Label.new()
	dem_lbl.text = "Demolish"
	dem_lbl.add_theme_font_size_override("font_size", 10)
	dem_lbl.custom_minimum_size = Vector2(52, 0)
	dem_lbl.modulate = UIPalette.TEXT
	dem_row.add_child(dem_lbl)
	for n: int in BATCH_SIZES:
		var b := Button.new()
		b.text = "−%d" % n
		b.custom_minimum_size = batch_size
		b.disabled = count - n < min_count
		b.pressed.connect(_on_demolish_pressed.bind(bname, n))
		UISound.mark(b, UISound.SELECT)
		dem_row.add_child(b)
		demolish_btns.append(b)
	parent.add_child(dem_row)

	# Retrofit into the next level, charged at the difference in materials.  Shown whenever a
	# higher level exists so the upgrade path is discoverable before it is affordable.
	var next_level: String = str(building.get("next_level", ""))
	if next_level != "":
		var up_row := HBoxContainer.new()
		up_row.add_theme_constant_override("separation", 4)
		var up_lbl := Label.new()
		up_lbl.text = "Upgrade"
		up_lbl.add_theme_font_size_override("font_size", 10)
		up_lbl.custom_minimum_size = Vector2(52, 0)
		up_lbl.modulate = UIPalette.TEXT
		up_row.add_child(up_lbl)
		var up_cost: Dictionary = building.get("upgrade_cost", {})
		var tip: String = "Retrofit into %s. Each costs the difference: %s" % [
			str(building.get("upgrade_label", next_level)), Units.format_cost(up_cost)] 			if not up_cost.is_empty() else "Retrofit into the next level"
		for n: int in BATCH_SIZES:
			var b := Button.new()
			b.text = "↑%d" % n
			b.custom_minimum_size = batch_size
			b.disabled = not bool(building.get("can_upgrade", false)) \
				or int(building.get("upgrade_free", count)) < n
			b.tooltip_text = tip
			b.pressed.connect(_on_upgrade_pressed.bind(bname, n))
			UISound.mark(b, UISound.SELECT)
			up_row.add_child(b)
			upgrade_btns.append(b)
		parent.add_child(up_row)

	var r: Dictionary = {
		"count": count_label, "demolish": demolish_btns, "build": build_btns,
		"available": available, "min_count": min_count, "upgrade": upgrade_btns,
		"active_slider": null, "active_label": null,
		"supply_bar": null, "max_count": max_count, "cap_label": cap_label,
		"buildable": buildable, "name": bname, "parent": parent, "build_row": build_row,
		"upgrade_open": bool(building.get("upgrade_open", building.get("can_upgrade", false))),
		"upgrade_cost": building.get("upgrade_cost", {}),
		"upgrade_free": int(building.get("upgrade_free", count)),
	}
	_rows[bname] = r
	if count > 0:
		_add_active_row(r, building, count)


## Active-count slider: how many of the standing copies are actually running.  Idling a building
## stops its output AND its running cost, which is the lever when the grid is short.
##
## Only a level with something standing has one, and it goes directly above the Build row —
## made with the block when copies already stand, or by apply_counts when the first one does.
func _add_active_row(r: Dictionary, building: Dictionary, count: int) -> void:
	var parent: Control = r.get("parent", null)
	var build_row: Control = r.get("build_row", null)
	if parent == null or build_row == null:
		return
	var bname: String = str(r.get("name", building.get("name", "")))
	var act: int = clampi(int(building.get("active", count)), 0, count)
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	var act_name := Label.new()
	act_name.text = "Active"
	act_name.add_theme_font_size_override("font_size", 10)
	act_name.custom_minimum_size = Vector2(52, 0)
	act_name.modulate = UIPalette.TEXT
	act_row.add_child(act_name)
	var active_slider := HSlider.new()
	active_slider.min_value = 0
	active_slider.max_value = count
	active_slider.step = 1
	active_slider.value = act
	active_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_child(active_slider)
	var active_lbl := Label.new()
	active_lbl.text = "%d / %d" % [act, count]
	active_lbl.add_theme_font_size_override("font_size", 10)
	active_lbl.custom_minimum_size = Vector2(72, 0)
	active_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	active_lbl.modulate = UIPalette.VALUE
	act_row.add_child(active_lbl)
	parent.add_child(act_row)
	parent.move_child(act_row, build_row.get_index())

	# The supply split IS the slider's track.  The bar is a child of the slider drawn
	# BEHIND it (show_behind_parent), and the slider's own track styleboxes are blanked so
	# the colour shows through — the grabber still draws on top and stays draggable.  So
	# green/red is not a second readout under the control; it is the control.
	active_slider.add_theme_stylebox_override("slider", StyleBoxEmpty.new())
	active_slider.add_theme_stylebox_override("grabber_area", StyleBoxEmpty.new())
	active_slider.add_theme_stylebox_override("grabber_area_highlight", StyleBoxEmpty.new())
	var bar := SupplyBar.new()
	bar.show_behind_parent = true
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	active_slider.add_child(bar)
	_apply_supply(bar, active_lbl, act, count, float(building.get("supply", 1.0)))

	# The ceiling is read off the slider rather than captured: apply_counts moves it as copies are
	# built and demolished, and this closure outlives the count it was made with.
	active_slider.value_changed.connect(func(v: float) -> void:
		_apply_supply(bar, active_lbl, int(v), int(active_slider.max_value),
			float(building.get("supply", 1.0)))
		active_changed.emit(current_planet, bname, int(v)))

	r["active_slider"] = active_slider
	r["active_label"] = active_lbl
	r["supply_bar"] = bar


func _detail_label(text: String, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.modulate = col
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl

func _format_cost(cost: Dictionary) -> String:
	return Units.format_cost(cost)

## Compact output string shown under the building name: compute in FLOP/s and power in watts,
## which are rates, and mined matter per game-day, which is what the simulation adds each day.
##   {"compute": 80.0}            → "80 FLOP/s"
##   {"energy": 1800.0}           → "1.8 KiloWatts"
##   {"minerals": 500.0}          → "500 Grams/day"
## Returns "" for buildings with no direct production (domes, storage).
func _format_production(prod: Dictionary) -> String:
	var parts: Array = []
	for key: String in ["compute", "energy", "minerals"]:
		if prod.has(key) and float(prod[key]) > 0.0:
			parts.append(Units.format_rate(key, float(prod[key])))
	# Foodstuffs are produced by name rather than as a pooled resource, so they need listing
	# individually — without this every farm reads as producing nothing at all.
	for key: String in prod:
		if key in ["compute", "energy", "minerals"]:
			continue
		var rate: float = float(prod[key])
		if rate > 0.0:
			parts.append("%s %s/day" % [Units.format_si(rate, "g"), key])
	return "  ".join(parts)

## Fuel a building burns per game-day, e.g. {"Coal": 1.5} → "Burns 1.5 g Coal/day".
## Returns "" for buildings that need no fuel (solar, nuclear, fusion, the Biomass Burner).
func _format_consumption(burn: Dictionary) -> String:
	var parts: Array = []
	for key: String in burn:
		var amount: float = float(burn[key])
		if amount <= 0.0:
			continue
		# Energy is not a mass — a farm drawing 3.5e12 J/day must not read as "3.5 TG".
		if key == "energy":
			parts.append("%s/day" % Units.format_si(amount, "J"))
		else:
			parts.append("%s %s/day" % [Units.format_si(amount, "g"), key])
	if parts.is_empty():
		return ""
	return "Consumes " + "  ".join(parts)

## Compact description of special infrastructure effects shown in teal under the
## building's production line.  Currently covers launch cost/time discounts (the
## Space Elevator).  Returns "" when the building has no such effect.
func _format_effects(building: Dictionary) -> String:
	var parts: Array = []
	if building.has("launch_cost_mult"):
		var cpct: int = int(round((1.0 - float(building["launch_cost_mult"])) * 100.0))
		if cpct != 0:
			parts.append("Launch cost −%d%%" % cpct)
	if building.has("launch_duration_mult"):
		var dpct: int = int(round((1.0 - float(building["launch_duration_mult"])) * 100.0))
		if dpct != 0:
			parts.append("Launch time −%d%%" % dpct)
	if building.has("detection") and float(building["detection"]) > 0.0:
		parts.append("Signature detection +%d" % int(round(float(building["detection"]))))
	# Capacity a building adds to one of its world's work pools.  This is what a Factory or a
	# Farm actually IS — the building produces nothing on its own, it raises the ceiling on what
	# the Production panel's lines can draw — and until now the panel never said so.
	for cap: Array in [["mc_capacity", "Factory"], ["farm_capacity", "Arable"],
			["ranch_capacity", "Pasture"]]:
		var key: String = str(cap[0])
		if building.has(key) and float(building[key]) > 0.0:
			parts.append("%s capacity +%s work/day" % [
				str(cap[1]), Units.format_si(float(building[key]), "")])
	if building.has("radiator_capacity") and float(building["radiator_capacity"]) > 0.0:
		parts.append("Heat radiating +%s" % Units.format_si(float(building["radiator_capacity"]), "W"))
	if building.has("beam_send") and float(building["beam_send"]) > 0.0:
		parts.append("Power transmit +%s" % Units.format_si(float(building["beam_send"]), "W"))
	if building.has("beam_recv") and float(building["beam_recv"]) > 0.0:
		parts.append("Power receive +%s" % Units.format_si(float(building["beam_recv"]), "W"))
	if building.has("atmo_rate") and float(building["atmo_rate"]) > 0.0:
		parts.append("Condenses %s/day from the atmosphere"
			% Units.format_si(float(building["atmo_rate"]), "g"))
	# The share of the star's sky a Shkadov mirror subtends, which is the whole of its physics
	# (StarModel.shkadov_thrust_n) and the whole of what levelling it up buys.
	if building.has("mirror_coverage") and float(building["mirror_coverage"]) > 0.0:
		parts.append("Covers %.2f%% of the star's sky"
			% (float(building["mirror_coverage"]) * 100.0))
	if building.has("habitat") and float(building["habitat"]) > 0.0:
		parts.append("Houses %s people" % Units.format_si(float(building["habitat"]), ""))
	if building.has("shelter") and float(building["shelter"]) > 0.0:
		parts.append("Shelters %s through nuclear war and impacts"
			% Units.format_si(float(building["shelter"]), ""))
	return "  ".join(parts)

## What a capped family's row says about its one slot: that there is one, that this is the copy
## filling it, or — on the tiers that are not standing — that the way to a bigger one is the
## retrofit button and not the build button.
func _cap_text(cap: int, room: int, count: int) -> String:
	var only: String = "Only one can stand" if cap == 1 else "Only %d can stand" % cap
	if room > 0:
		return only
	if count > 0:
		return only + " — this one does"
	return only + ", and one already does: retrofit it instead"

## Compact storage-capacity string shown in green next to storage buildings.
##   {"minerals": 1e6, "energy": 1e6} → "+1.0 Mg  +1.0 MJ"
func _format_storage(stor: Dictionary) -> String:
	var parts: Array = []
	if stor.has("minerals"):
		parts.append("+%s" % Units.format_si(float(stor["minerals"]), "g"))
	if stor.has("energy"):
		parts.append("+%s" % Units.format_si(float(stor["energy"]), "J"))
	return "  ".join(parts)

## How wide every batch button is: wide enough for the widest label any of them carries, "+10000"
## and its demolish and upgrade twins, so the columns line up down a card and across every card.
## A fixed width used to be a floor that "+100" grew past, so no two columns matched.  Measured
## with the button's own theme font, so it follows the theme rather than a guessed pixel count.
func _batch_width() -> float:
	var font: Font = get_theme_font("font", "Button")
	var size_px: int = get_theme_font_size("font_size", "Button")
	var top: int = int(BATCH_SIZES[BATCH_SIZES.size() - 1])
	var widest: float = 0.0
	for prefix: String in ["+", "−", "↑"]:
		widest = maxf(widest, font.get_string_size("%s%d" % [prefix, top],
			HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x)
	var box: StyleBox = get_theme_stylebox("normal", "Button")
	var pad: float = box.get_minimum_size().x if box != null else 8.0
	return ceilf(widest + pad + 6.0)

func _on_build_pressed(building_name: String, count: int) -> void:
	build_requested.emit(current_planet, building_name, count)

func _on_demolish_pressed(building_name: String, count: int) -> void:
	demolish_requested.emit(current_planet, building_name, count)

func _on_upgrade_pressed(building_name: String, count: int) -> void:
	upgrade_requested.emit(current_planet, building_name, count)
