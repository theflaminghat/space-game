extends SceneTree
## Every weapon is fired from one button, and each counted weapon has a default salvo that every
## use of it follows.
##
## ── What was asked ──
##
## The star map's action panel had a button per weapon.  They are combined into one Fire weapon
## button that opens a panel to choose which.  In a weapon's own dialog the player sets a default
## number to send at any system, and that default is used for every use of that weapon.
##
## ── What is checked ──
##
## ONE BUTTON. The action panel holds the Fire weapon button and none of the three weapons; they
## are rows of the chooser it opens, which sits centred on the map, as does the dialog.  It is shut at a colony of ours, says "research" before any
## weapon is researched and "none ready" when nothing is stocked or built, and is open as soon as
## one weapon is.  It opens the chooser, titled with the system, over the same backdrop as the
## dialog, which a click outside closes.  A row opens that weapon's dialog at the chooser's own
## target, even if the selection has moved since.
## THE DEFAULT. A counted weapon's dialog starts from its default, capped at the stock on hand.
## Setting it there tells Game, moves this launch to it, and the next dialog starts from it; it is
## kept per weapon, and the laser has none.  Confirm sends the number chosen.
## EVERY USE. The contact doctrine sends the missile default both when answering and when striking
## first.  The defaults survive a save and load, and a save without them loads one of each.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _free_stars(g: Node, sm, hi: float, n: int) -> Array:
	var out: Array = []
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g._col_star_set.has(nm) or g.is_cluster(nm) \
				or g.star_polity.has(nm) or bool(s.get("civ", false)):
			continue
		var d: float = g._star_distance_ly(nm)
		if d > 3.0 and d < hi:
			out.append(nm)
		if out.size() >= n:
			break
	return out

func _is_under(node: Node, parent: Node) -> bool:
	return node != null and parent != null and parent.is_ancestor_of(node)

func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var rt: Node = root.get_node("ResearchTree")
	var SM = load("res://StarMapPanel.gd")
	var sm = g.sidebar.star_map
	g.sidebar.show_star_map()
	ss.paused = true
	for _i in range(6): await process_frame
	var stars: Array = _free_stars(g, SM, 40.0, 4)
	check(stars.size() >= 4, "there are free stars nearby: %d" % stars.size())
	if stars.size() < 4:
		print("FAILS: %d" % fails); quit(); return
	var tgt: String = str(stars[0])

	# ── One button in the panel; the weapons are in the chooser ──
	check(_is_under(sm._fire_btn, sm._launch_ui), "the Fire weapon button is in the action panel")
	for b: Button in [sm._missile_btn, sm._berserker_btn, sm._laser_btn]:
		check(not _is_under(b, sm._launch_ui) and _is_under(b, sm._weapon_picker),
			"'%s' is a row of the chooser, not a button of the panel" % b.text)
	check(sm.focus_star(tgt), "a free star can be focused")
	sm.set_weapon_caps(false, false, false)
	sm.set_arsenal(0, 0)
	check(sm._fire_btn.disabled and sm._fire_btn.text.contains("research"),
		"nothing researched: shut, and says so: '%s'" % sm._fire_btn.text)
	sm.set_weapon_caps(false, true, true)
	check(sm._fire_btn.disabled and sm._fire_btn.text.contains("none ready"),
		"researched but nothing stocked or built: '%s'" % sm._fire_btn.text)
	sm.set_weapon_caps(true, true, true)
	check(not sm._fire_btn.disabled, "a built laser alone opens it")
	sm.set_weapon_caps(false, true, true)
	sm.set_arsenal(10, 4)
	check(not sm._fire_btn.disabled, "so does a stock of missiles")
	sm._fire_btn.pressed.emit()
	check(sm._dialog_backdrop.visible and sm._weapon_picker.visible and not sm._action_dialog.visible,
		"it opens the chooser, not a dialog")
	check(sm._picker_title.text.contains(tgt), "titled with the system: '%s'" % sm._picker_title.text)
	check(not sm._missile_btn.disabled and sm._missile_btn.text.contains("10 in stock"),
		"missiles are offered with their stock: '%s'" % sm._missile_btn.text)
	check(sm._laser_btn.disabled, "the laser is not, with none built: '%s'" % sm._laser_btn.text)
	for _i in range(3): await process_frame
	var mid: Vector2 = sm._dialog_backdrop.get_global_rect().get_center()
	var pk: Rect2 = sm._weapon_picker.get_global_rect()
	check(pk.size.x > 0.0 and pk.get_center().distance_to(mid) < 1.0,
		"centred on the map: %s against %s" % [str(pk.get_center()), str(mid)])
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	sm._on_backdrop_input(click)
	check(not sm._dialog_backdrop.visible, "a click outside closes it")

	# ── A row opens its weapon's dialog at the chooser's own target ──
	sm.focus_star(tgt)
	sm._fire_btn.pressed.emit()
	sm.focus_star(str(stars[1]))                  # a timeline card moves the selection
	sm._missile_btn.pressed.emit()
	check(sm._action_dialog.visible and not sm._weapon_picker.visible and sm._dlg_kind == "missile",
		"choosing missiles opens the missile dialog in its place")
	check(sm._dlg_target == tgt, "aimed at the chooser's target, not the new selection: '%s'" % sm._dlg_target)
	for _i in range(3): await process_frame
	var dr: Rect2 = sm._action_dialog.get_global_rect()
	check(dr.size.x > 0.0 and dr.get_center().distance_to(sm._dialog_backdrop.get_global_rect().get_center()) < 1.0,
		"and that is centred too: %s" % str(dr.get_center()))
	check(sm._dlg_default_row.visible and sm._dlg_count_row.visible, "with a number and a default")
	check(int(sm._dlg_count.value) == 1 and int(sm._dlg_default.value) == 1,
		"both starting at one: %d / %d" % [int(sm._dlg_count.value), int(sm._dlg_default.value)])

	# ── The default is set in the dialog and kept by Game ──
	sm._dlg_default.value = 3
	check(g.weapon_default("Missile") == 3, "setting it tells Game: %d" % g.weapon_default("Missile"))
	check(int(sm._dlg_count.value) == 3, "and this launch follows it: %d" % int(sm._dlg_count.value))
	var sent: Array = []
	sm.missile_requested.connect(func(n: String, _g: float, _a: float, c: int) -> void: sent.append([n, c]))
	sm._on_dialog_confirm()
	check(sent.size() == 1 and str(sent[0][0]) == tgt and int(sent[0][1]) == 3,
		"Confirm sends three at the target: %s" % str(sent))
	g.refresh_star_map()
	sm.set_weapon_caps(false, true, true)
	sm.set_arsenal(10, 4)
	sm.focus_star(str(stars[2]))
	sm._open_action_dialog("missile")
	check(int(sm._dlg_count.value) == 3 and int(sm._dlg_default.value) == 3,
		"the next missile dialog starts from it: %d / %d" % [int(sm._dlg_count.value), int(sm._dlg_default.value)])
	sm._close_action_dialog()
	sm.set_arsenal(2, 4)
	sm._open_action_dialog("missile")
	check(int(sm._dlg_count.value) == 2 and int(sm._dlg_default.value) == 3,
		"capped at the two in stock, the default untouched: %d / %d" % [int(sm._dlg_count.value), int(sm._dlg_default.value)])
	sm._close_action_dialog()
	sm._open_action_dialog("berserker")
	check(int(sm._dlg_count.value) == 1, "berserkers keep a default of their own: %d" % int(sm._dlg_count.value))
	sm._dlg_default.value = 2
	check(g.weapon_default("Berserker") == 2 and g.weapon_default("Missile") == 3,
		"set apart from the missiles': %d / %d" % [g.weapon_default("Berserker"), g.weapon_default("Missile")])
	sm._close_action_dialog()
	sm.set_weapon_caps(true, true, true)
	sm._open_action_dialog("laser")
	check(not sm._dlg_default_row.visible and not sm._dlg_count_row.visible, "the laser has no number")
	sm._close_action_dialog()
	# A colony of ours: nothing to fire at.
	var ours: String = str(stars[3])
	g._colonize_star(ours)
	g.refresh_star_map()
	sm.set_weapon_caps(true, true, true)          # every weapon ready, so only the colony can shut it
	sm.set_arsenal(10, 4)
	sm.focus_star(ours)
	check(sm._fire_btn.disabled and sm._fire_btn.tooltip_text.contains("colony"),
		"at a colony of ours the button is shut: '%s'" % sm._fire_btn.tooltip_text)

	# ── The doctrine sends the default ──
	rt.force_unlock("relativistic_navigation")      # what a missile needs to leave at all
	g.interstellar_attacks.clear()
	g.interstellar_missions.clear()
	if not g.compound_inventory.has("earth"):
		g.compound_inventory["earth"] = {}
	g.compound_inventory["earth"]["Missile"] = 20.0
	rt.resources["energy"] = 1.0e30
	var foe: String = str(stars[1])
	g.star_factions[foe] = "aggressive"
	g.contact_doctrine = "tit_for_tat"
	g.set_weapon_default("Missile", 4)
	g._grudges = {foe: 1}
	g._apply_doctrine()
	check(float(g.compound_inventory["earth"]["Missile"]) == 16.0,
		"an answer sends the default of four: %s left" % str(g.compound_inventory["earth"]["Missile"]))
	g.interstellar_attacks.clear()
	g._grudges = {}
	var seen: String = str(stars[2])
	g.star_factions[seen] = "aggressive"
	g._detected_aliens = {seen: true}             # the one system a first strike can see
	g.contact_doctrine = "preemption"
	g.set_weapon_default("Missile", 5)
	g._apply_doctrine()
	var left: float = float(g.compound_inventory["earth"]["Missile"])
	check(left == 11.0, "a first strike sends the default of five: %s left" % str(left))
	g.interstellar_attacks.clear()
	g.contact_doctrine = "tit_for_tat"

	# ── Saved with the run ──
	g.set_weapon_default("Missile", 7)
	g.set_weapon_default("Berserker", 9)
	var path := "user://saves/verify_fire_weapon.json"
	check(g.save_game(path), "the run saves")
	g.set_weapon_default("Missile", 1)
	g.set_weapon_default("Berserker", 1)
	check(g.load_game(path), "and loads")
	check(g.weapon_default("Missile") == 7 and g.weapon_default("Berserker") == 9,
		"with its defaults: %d / %d" % [g.weapon_default("Missile"), g.weapon_default("Berserker")])
	var f := FileAccess.open(path, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	data.erase("weapon_defaults")
	var older := "user://saves/verify_fire_weapon_old.json"
	var w := FileAccess.open(older, FileAccess.WRITE)
	w.store_string(JSON.stringify(data))
	w.close()
	check(g.load_game(older), "a save from before the setting loads")
	check(g.weapon_default("Missile") == 1 and g.weapon_default("Berserker") == 1,
		"with one of each: %d / %d" % [g.weapon_default("Missile"), g.weapon_default("Berserker")])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(older))

	print("FAILS: %d" % fails)
	quit()
