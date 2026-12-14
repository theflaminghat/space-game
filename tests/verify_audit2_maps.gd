extends SceneTree

## The star map acts on what it shows: a launch goes where its dialog says, a click lands only on
## what is drawn, in the frame it is drawn in, the Seed button follows the rules Game applies, and
## a track whose head is far off the panel draws no polygon there.
##
## ── What was wrong ──
##
## DIALOG TARGET. The launch dialog fired at whatever star was selected when Confirm was pressed.
## A timeline card focuses a star while the dialog is up — the backdrop only covers the map — so a
## dialog titled Barnard's Star sent its probe, colony ship, missiles, berserkers or laser pulse to
## Wolf 359.
##
## PICKING. A click tested only the layer filter, not the STAR_RENDER_MAX_LY cutoff or the zoom
## band that decide what the star pass draws: at zoom 2 a click where Deneb projects (2 600 ly,
## never drawn) selected it, and with the frame on the Galactic Centre, where no catalogue star is
## drawn, a click at the Sun's spot selected one. Right-click reframing had the same hole.
##
## SOL'S FRAME. _draw synced the frame to Sol at its END, with no redraw queued after, so the
## first frame drawn after Sol jumped (a load, or a move while paused) was built around where Sol
## had been and stayed that way, while a click already picked around where Sol is. focus_star
## aimed the view from the stale frame too.
##
## SEED BUTTON. At our own colony it kept whatever state the previous selection left, and every
## refresh's set_vn_stock re-enabled it from the stock alone; pressing it did nothing. At an
## inhabited system it was shut, though Game flies recon and relay probes there.
##
## TRACKS. A laser pulse is two polygons at its head, drawn wherever the head projected; tens of
## thousands of pixels out Godot's triangulation fails and logs an error every frame. The
## berserker dashes and the missile trajectory were walked and drawn whole, off-panel or not.
##
## ── What is asserted ──
##
## DIALOG TARGET. For each of the five launch dialogs, opened on Barnard's Star, a timeline focus
## on Wolf 359 leaves the title on Barnard's Star and Confirm fires there. A dialog whose target
## becomes our colony closes and fires at nothing.
##
## PICKING. Framed on a cluster 2 000 ly out, which puts the whole home cluster past the cutoff,
## at zoom 2 a click and a right-click where one of its stars projects neither select it nor
## reframe on it; made a colony, so drawn past the cutoff, the same click selects it. With the
## frame on the Galactic Centre the star pass keeps no catalogue star and a click at the Sun's
## spot selects none.
##
## SOL'S FRAME. Paused, Sol moved 300 ly and one redraw queued: the star pass is built around
## where Sol is, and a click on a star where the pass drew it selects that star. A focus straight
## after a jump puts the star on screen-right, as focus_star promises, in the frame then drawn.
##
## SEED BUTTON. Open at an empty star with probes in stock, shut at our colony and through a stock
## refresh; open at an inhabited system, whose dialog greys exactly the missions that claim the
## system (DoctrineData.mission_claims, Game's own test) and moves a claiming one left selected
## to the default; all missions open at an empty star.
##
## TRACKS. At zoom 80, laser pulses, berserkers and missiles aimed at stars whose heads project
## ≥ 60 000 px out, over a sweep of view angles, log no triangulation failure — through the real
## draw, caught with an OS logger.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

## Counts the engine's "triangulation failed" errors while it is installed.
class TriangulationLog extends Logger:
	var count: int = 0
	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String,
			_editor_notify: bool, _error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		if (code + rationale).contains("triangulation"):
			count += 1
	func _log_message(_message: String, _error: bool) -> void:
		pass

func _initialize() -> void:
	_run.call_deferred()

## Where a world position projects on the panel in the map's current frame.
func _screen_of(sm, pos: Vector3) -> Vector2:
	var center: Vector2 = sm.size * 0.5
	return sm._project(sm._rel(pos), sm._view_basis(), center, sm._fit_scale(center))

func _inside(sm, p: Vector2, margin: float) -> bool:
	return p.x > margin and p.y > margin and p.x < sm.size.x - margin and p.y < sm.size.y - margin

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var sm = g.sidebar.star_map
	var SM = load("res://StarMapPanel.gd")
	var DD = load("res://doctrine.gd")
	g.sidebar.show_star_map()
	ss.paused = true
	for _i in range(6): await process_frame
	check(sm.size.x > 300.0 and sm.size.y > 300.0, "the map has a real size: %s" % str(sm.size))
	var gx: Vector3 = SM.galactic_basis()[0]

	# ── The dialog fires at the star it names ──
	var fired: Array = []
	sm.probe_requested.connect(func(n: String, _g: float, _a: float) -> void: fired.append(n))
	sm.colonize_requested.connect(func(n: String, _g: float, _a: float) -> void: fired.append(n))
	sm.missile_requested.connect(func(n: String, _g: float, _a: float, _c: int) -> void: fired.append(n))
	sm.berserker_requested.connect(func(n: String, _g: float, _a: float, _c: int) -> void: fired.append(n))
	sm.laser_requested.connect(func(n: String, _p: float) -> void: fired.append(n))
	var vn_fired: Array = []
	sm.vn_probe_requested.connect(func(n: String, _g: float, _a: float, m: String, _d: String) -> void:
		vn_fired.append([n, m]))
	for kind: String in ["probe", "colonize", "missile", "berserker", "laser"]:
		fired.clear()
		check(sm.focus_star("Barnard's Star"), "%s: Barnard's Star selected" % kind)
		sm._open_action_dialog(kind)
		check(sm._dialog_backdrop.visible, "%s: the dialog opened" % kind)
		g._on_timeline_star_focus("Wolf 359")
		check(sm.selected_star() == "Wolf 359", "%s: a timeline card moved the selection: '%s'" % [
			kind, sm.selected_star()])
		check(str(sm._dlg_title.text).contains("Barnard's Star"),
			"%s: the dialog still names Barnard's Star: '%s'" % [kind, str(sm._dlg_title.text)])
		sm._on_dialog_confirm()
		check(fired == ["Barnard's Star"], "%s: Confirm fires at the star the dialog names: %s" % [
			kind, str(fired)])
	fired.clear()
	sm.focus_star("Barnard's Star")
	sm._open_action_dialog("probe")
	sm.focus_star("Wolf 359")
	sm.set_interstellar_state({"Barnard's Star": true}, [], 0.0)
	check(not sm._dialog_backdrop.visible, "a dialog whose target has become ours closes")
	sm._on_dialog_confirm()
	check(fired.is_empty(), "and fires at nothing: %s" % str(fired))
	sm.set_interstellar_state({}, [], 0.0)

	# ── The Seed button follows Game's rules ──
	sm.set_vn_stock(3)
	sm.focus_star("Barnard's Star")
	check(not sm._vn_btn.disabled, "with probes in stock, Seed is open at an empty star")
	sm.set_interstellar_state({"Wolf 359": true}, [], 0.0)
	check(sm.focus_star("Wolf 359"), "our colony at Wolf 359 selected")
	check(sm._vn_btn.disabled, "and Seed is shut there")
	sm.set_vn_stock(4)
	check(sm._vn_btn.disabled, "and stays shut through a stock refresh")
	sm.set_interstellar_state({}, [], 0.0)
	sm.set_alien_intel({"Wolf 359": {"alignment": "peaceful"}})
	sm.focus_star("Wolf 359")
	check(not sm._vn_btn.disabled,
		"an inhabited system can be seeded: Game flies recon and relay probes there")
	var opt: OptionButton = sm._dlg_mission_row.get_meta("opt")
	var claim_i: int = -1
	for i in range(DD.PROBE_MISSIONS.size()):
		if DD.mission_claims(str((DD.PROBE_MISSIONS[i] as Dictionary)["id"])):
			claim_i = i
	check(claim_i >= 0, "there is a mission that claims its target")
	opt.select(claim_i)                       # left selected from an earlier dialog
	sm._open_action_dialog("vnprobe")
	check(sm._dialog_backdrop.visible, "the Seed dialog opens on the inhabited system")
	for i in range(DD.PROBE_MISSIONS.size()):
		var mid: String = str((DD.PROBE_MISSIONS[i] as Dictionary)["id"])
		check(opt.is_item_disabled(i) == DD.mission_claims(mid),
			"%s is %s there" % [mid, "greyed" if DD.mission_claims(mid) else "offered"])
	check(not DD.mission_claims(sm._selected_mission()),
		"a claiming mission left selected gives way: '%s'" % sm._selected_mission())
	vn_fired.clear()
	sm._on_dialog_confirm()
	check(vn_fired.size() == 1 and str(vn_fired[0][0]) == "Wolf 359"
			and not DD.mission_claims(str(vn_fired[0][1])),
		"and Confirm sends a probe Game will fly: %s" % str(vn_fired))
	sm.set_alien_intel({})
	sm.focus_star("Barnard's Star")
	sm._open_action_dialog("vnprobe")
	var all_open: bool = true
	for i in range(DD.PROBE_MISSIONS.size()):
		all_open = all_open and not opt.is_item_disabled(i)
	check(all_open, "at an empty star every mission is offered")
	sm._close_action_dialog()

	# ── A click lands only on what is drawn ──
	# The cutoff is measured from the frame, and every star resolved at the start of a run is in
	# the home cluster, a few hundred light-years across.  So the frame goes on a cluster about
	# 2 000 ly out, which puts all of them past the cutoff, and the star clicked is the one that
	# projects furthest from the Sun's spot, clear of the Sun and of the home cluster's glyph.
	var far_cl: Dictionary = {}
	for c: Dictionary in SM.star_clusters():
		var dc: float = (c["pos"] as Vector3).length()
		if dc > 1900.0 and dc < 2300.0:
			far_cl = c
			break
	check(not far_cl.is_empty(), "there is a cluster about 2 000 ly out to frame on")
	sm._ref_name = str(far_cl.get("name", "Sol"))
	sm._ref_pos = far_cl.get("pos", Vector3.ZERO)
	sm._zoom = 2.0
	sm.queue_redraw()
	await process_frame
	sm._try_select(Vector2(-1000.0, -1000.0))   # empty space: nothing selected
	var sun_spot: Vector2 = _screen_of(sm, ss.sol_position())
	var far_star: String = ""
	var at: Vector2 = sun_spot
	for s: Dictionary in SM.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g.star_polity.has(nm):
			continue                                # drawn past the cutoff already
		if (s["pos"] as Vector3).distance_to(sm._ref_pos) < SM.STAR_RENDER_MAX_LY + 100.0:
			continue
		var sp: Vector2 = _screen_of(sm, s["pos"] as Vector3)
		if _inside(sm, sp, 20.0) and sp.distance_to(sun_spot) > at.distance_to(sun_spot):
			at = sp
			far_star = nm
	check(far_star != "" and at.distance_to(sun_spot) > 20.0,
		"a home-cluster star past the cutoff projects onto the panel at zoom 2: %s at %s" % [
			far_star, str(at)])
	sm._try_select(at)
	check(sm.selected_star() != far_star,
		"a click where it projects, past the render cutoff and not drawn, does not select it")
	sm._try_set_frame(at)
	check(sm._ref_name != far_star, "nor does a right-click reframe on it: '%s'" % sm._ref_name)
	sm._try_set_frame(Vector2(-1000.0, -1000.0))
	check(sm._ref_name == "Sol", "a right-click on nothing puts the frame back on Sol")
	sm._ref_name = str(far_cl.get("name", "Sol"))
	sm._ref_pos = far_cl.get("pos", Vector3.ZERO)
	sm.queue_redraw()
	await process_frame
	sm.set_interstellar_state({far_star: true}, [], 0.0)
	sm._try_select(at)
	check(sm.selected_star() == far_star,
		"made a colony it is drawn past the cutoff, and the same click selects it: '%s'" % sm.selected_star())
	sm.set_interstellar_state({}, [], 0.0)
	sm._try_select(Vector2(-1000.0, -1000.0))
	sm._zoom = 8.0
	sm._ref_pos = sm.galaxy_center()
	sm._ref_name = "Galactic Centre (Sgr A*)"
	sm.queue_redraw()
	await process_frame
	check((sm._sv_idx as PackedInt32Array).is_empty(),
		"framed on the Galactic Centre, the star pass keeps no catalogue star: %d" % (sm._sv_idx as PackedInt32Array).size())
	var sun_at: Vector2 = _screen_of(sm, ss.sol_position())
	sm._try_select(sun_at)
	check(sm._selected < 0, "so a click at the Sun's spot selects none: '%s'" % sm.selected_star())
	sm._try_set_frame(Vector2(-1000.0, -1000.0))

	# ── The frame drawn and picked is where Sol is ──
	sm._zoom = 8.0
	sm.queue_redraw()
	await process_frame
	# Up to 300 ly, but short of the home cell's wall: the field is drawn around Sol only where
	# there is a field, and nothing here regenerates the sky around a Sol that has left it.
	var jump: float = 300.0
	while jump > 40.0 and not SM.in_sol_cell(gx * (jump + 30.0), jump + 30.0):
		jump -= 10.0
	ss.star_drift_ly = gx * jump
	sm.queue_redraw()
	for _i in range(5): await process_frame
	check((sm._st_ref as Vector3).distance_to(ss.sol_position()) < 1.0,
		"the first frame drawn after Sol jumps %.0f ly is drawn around where Sol is: %s ly off" % [
			jump, str((sm._st_ref as Vector3).distance_to(ss.sol_position()))])
	var clicked: int = -1
	for e: Array in (sm._st_vis as Array):
		if int(e[0]) != sm._selected and _inside(sm, e[6] as Vector2, 40.0):
			clicked = int(e[0])
			sm._try_select(e[6] as Vector2)
			break
	check(clicked >= 0, "there is a drawn star to click")
	check(clicked < 0 or sm._selected == clicked,
		"a click on a star where it is drawn selects that star: %d vs %d" % [sm._selected, clicked])
	# A star between where Sol was and where it is, as the map's plane sees it: seen from the old
	# place it lies one way, from the new place the other, so a view aimed from the wrong one
	# puts it on the wrong side of the screen.
	var gb: Array = SM.galactic_basis()
	var old_sol: Vector3 = Vector3.ZERO
	var new_sol: Vector3 = gx * jump
	var behind: String = ""
	for s: Dictionary in SM.all_stars():
		var p: Vector3 = s["pos"]
		var a := Vector2((p - old_sol).dot(gb[0]), (p - old_sol).dot(gb[1]))
		var c := Vector2((p - new_sol).dot(gb[0]), (p - new_sol).dot(gb[1]))
		if a.normalized().dot(c.normalized()) < -0.6 and c.length() > 0.6 * (p - new_sol).length() \
				and (p - new_sol).length() > 20.0:
			behind = str(s["name"])
			break
	check(behind != "", "found a star between Sol's old and new places")
	ss.star_drift_ly = new_sol
	sm._ref_pos = old_sol                       # the frame as a freshly loaded scene has it
	check(sm.focus_star(behind), "focused %s straight after the jump" % behind)
	sm.queue_redraw()
	await process_frame
	var fp: Vector2 = _screen_of(sm, (SM.all_stars()[sm._star_index(behind)] as Dictionary)["pos"])
	check(fp.x > sm.size.x * 0.5 + 20.0 and _inside(sm, fp, 0.0),
		"and it is drawn out on screen-right, where focus_star aims it: %s on a %s panel" % [
			str(fp), str(sm.size)])
	ss.star_drift_ly = Vector3.ZERO
	sm._try_set_frame(Vector2(-1000.0, -1000.0))

	# ── Tracks far off the panel draw no polygon there ──
	var tlog := TriangulationLog.new()
	OS.add_logger(tlog)
	sm._zoom = sm.ZOOM_MAX
	var far_heads: int = 0
	var ctr: Vector2 = sm.size * 0.5
	var cand: Array = []
	for s: Dictionary in SM.all_stars():
		var dd: float = (s["pos"] as Vector3).length()
		if dd > 150.0 and dd < 800.0:
			cand.append(s)
		if cand.size() >= 400:
			break
	for step in range(24):
		sm._yaw = TAU * float(step) / 24.0
		var b = sm._view_basis()
		var sc: float = sm._fit_scale(ctr)
		var atk: Array = []
		var inc: Array = []
		for s: Dictionary in cand:
			var sp: Vector2 = sm._project(sm._rel(s["pos"]), b, ctr, sc)
			var out: float = maxf(absf(sp.x - ctr.x), absf(sp.y - ctr.y))
			if out < 6.0e4:
				continue
			far_heads += 1
			for p: float in [0.5, 0.8, 0.97]:
				atk.append({"target": str(s["name"]), "progress": p, "kind": "laser",
					"power": 4.0, "count": 2})
				atk.append({"target": str(s["name"]), "progress": p, "kind": "berserker", "count": 1})
				inc.append({"source": str(s["name"]), "target": "sol", "progress": p,
					"kind": "laser", "count": 1})
			if atk.size() >= 60:
				break
		sm.set_attacks(atk)
		sm.set_incoming(inc)
		sm.queue_redraw()
		await process_frame
	sm.set_attacks([])
	sm.set_incoming([])
	OS.remove_logger(tlog)
	check(far_heads > 0, "some tracks run ≥ 60 000 px out at zoom 80: %d" % far_heads)
	check(tlog.count == 0, "and drawing them logs no triangulation failure: %d" % tlog.count)
	sm._zoom = 8.0
	sm._yaw = 0.6

	ss.paused = false
	print("FAILS: %d" % fails)
	quit()
