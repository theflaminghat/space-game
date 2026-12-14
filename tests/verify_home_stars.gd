extends SceneTree
## Sol's home cluster holds the real stars around the Sun; everything outside it is generated.
##
## ── What was asked ──
##
## Make the stars of the cluster the player starts in the real ones, from an astronomical
## dataset, and keep procedural generation for the stars outside it.  The data is the HYG
## database (Hipparcos, Yale Bright Star, Gliese), cut down by tools/build_home_stars.py to
## data/home_stars.csv.
##
## ── What is checked ──
##
## THE FILE. It loads, tens of thousands of rows, as a file Godot keeps as it is rather than
## importing it as a translation table.
## A NEW GAME's home field is the real sky: no invented names, every star inside the home cell,
## a full sky no more crowded than the invented field, the names unique across the whole catalogue, and each
## star in its spectral letter's colour (the hot ones and white dwarfs blue-white).
## The nearest stars the curated list does not have are there (UV Ceti, 61 Cygni B, Sirius B),
## where the catalogue puts them; the ones it does have are not there twice.
## THINNING keeps the brightest: every row the cell holds but the map leaves out needs more
## density than any star it draws, and is on average lighter (dimmer) than the ones drawn; named
## stars and everything within 20 ly are always drawn.  Checked at a save's old cluster density:
## today's home cell is small enough that the catalogue does not fill it, and nothing is thinned.
## EVOLUTION. Each star is where its spectrum says: white dwarfs are white dwarfs and nothing
## else is a remnant, no star is caught in a planetary nebula or past its supernova, and the
## giants in the catalogue are giants.
## SAVES. A new game's save says "real" and reloads the same field; a save from before the real
## sky loads with its invented stars, the ones its colonies were named in.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _field_names(SM) -> Array:
	return SM._home_field.map(func(s: Dictionary) -> String: return str(s["name"]))

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var SM = load("res://StarMapPanel.gd")
	var SE = load("res://stellar_evolution.gd")

	# ── The file ──
	var rows: Array = SM._home_catalogue()
	check(rows.size() > 30000, "the catalogue loads: %d rows" % rows.size())
	var imp: String = FileAccess.get_file_as_string("res://data/home_stars.csv.import")
	check(imp.contains("importer=\"keep\""), "kept as a file, not imported as translations")

	# ── A new game ──
	check(SM.home_sky_real(), "a new game has the real sky")
	SM.all_stars_full()
	var field: Array = SM._home_field
	var names: Array = _field_names(SM)
	check(not names.any(func(n: String) -> bool: return n.begins_with("procedural")),
		"no invented star in the home cell")
	var outside: int = 0
	for s: Dictionary in field:
		var p: Vector3 = s["pos"]
		if not SM.in_sol_cell(p, p.length()):
			outside += 1
	check(outside == 0, "every one of them inside the home cell: %d outside" % outside)
	check(field.size() > 1500 and field.size() < SM.PROC_STAR_COUNT * 1.3,
		"a full sky, and no more crowded than the invented field: %d" % field.size())
	var seen: Dictionary = {}
	var dup: Array = []
	for s: Dictionary in SM.all_stars_full():
		var n: String = str(s["name"])
		if seen.has(n):
			dup.append(n)
		seen[n] = true
	check(dup.is_empty(), "every name in the catalogue is unique: %s" % str(dup.slice(0, 5)))

	var curated: Dictionary = {}
	for c: Dictionary in SM.STARS:
		curated[str(c["name"])] = c
	var by_name: Dictionary = {}
	for s: Dictionary in field:
		by_name[str(s["name"])] = s
	# Neighbours the curated list does not have, all within 20 ly and so always drawn.
	for want: Array in [["Gliese 65A", "M", 8.7], ["61 Cygni B", "K", 11.4], ["Gliese 244B", "D", 8.6]]:
		var s: Dictionary = by_name.get(want[0], {})
		check(not s.is_empty() and str(s["spectral"]) == want[1] and absf(float(s["dist"]) - float(want[2])) < 0.3,
			"%s is there, a %s star %s ly out: %s" % [want[0], want[1], want[2], str(s)])
	var cyg: Dictionary = by_name.get("61 Cygni B", {})
	if not cyg.is_empty():
		check((cyg["pos"] as Vector3).distance_to(curated["61 Cygni"]["pos"]) < 0.2,
			"61 Cygni B sits beside the curated 61 Cygni")
	for twin: String in ["Rigil Kentaurus", "Toliman", "Proxima Centauri", "Sirius", "Tau Ceti", "Ran", "Vega", "Arcturus"]:
		check(not by_name.has(twin), "%s is the curated star's, not a second copy" % twin)

	# Colours by letter, the hot stars and white dwarfs blue-white as the curated ones are.
	var off_colour: int = 0
	for s: Dictionary in field:
		if s["color"] != SM.spectral_color(str(s["spectral"])):
			off_colour += 1
	check(off_colour == 0, "every star drawn in its letter's colour: %d not" % off_colour)
	for hot: String in ["O", "B", "D"]:
		var c: Color = SM.spectral_color(hot)
		check(c.b > c.r, "%s stars are blue-white: %s" % [hot, c])
	check(SM.spectral_color("B") == curated["Regulus"]["color"], "B as the curated Regulus is")
	check(SM.spectral_color("M") == curated["Proxima Centauri"]["color"], "M as Proxima is")

	# ── Thinning keeps the brightest ──
	# In a save's old, larger home cell, where the catalogue holds more than the map draws.
	SM.set_cluster_count(SM.CLUSTER_COUNT_V1)
	SM.set_galaxy_seed(g.galaxy_seed)
	SM.all_stars_full()
	var thin: Dictionary = {}
	for s: Dictionary in SM._home_field:
		thin[str(s["name"])] = true
	var density: float = float(SM.PROC_STAR_COUNT) / SM._home_volume
	var drawn_need: float = 0.0
	var left_need: float = INF
	var always_left: int = 0
	var mass_drawn: Array = [0.0, 0]
	var mass_left: Array = [0.0, 0]
	for row: Array in rows:
		var p: Vector3 = row[1]
		var r: float = p.length()
		if r > SM._sol_cell_r_out or not SM.in_sol_cell(p, r):
			continue
		var drawn: bool = thin.has(str(row[0]))
		if bool(row[6]):
			if not drawn:
				always_left += 1
		elif drawn:
			drawn_need = maxf(drawn_need, float(row[5]))
			mass_drawn[0] += float(row[3])
			mass_drawn[1] += 1
		else:
			left_need = minf(left_need, float(row[5]))
			mass_left[0] += float(row[3])
			mass_left[1] += 1
	check(always_left == 0, "named stars and the nearest are always drawn: %d left out" % always_left)
	# Two exoplanet hosts with IAU names, 46 and 50 ly out: too dim for their shells' cut, drawn
	# because they are named.
	for host: String in ["Helvetios", "Chalawan"]:
		check(thin.has(host), "%s is drawn for its name" % host)
	check(drawn_need <= density and left_need > density,
		"what is left out needs more density than anything drawn: drawn up to %s, left from %s, cell %s" % [drawn_need, left_need, density])
	# Mass stands in for brightness, which the file does not carry: the stars drawn are the
	# brighter, heavier ones of the shells they share with those left out.
	var md: float = mass_drawn[0] / maxf(mass_drawn[1], 1)
	var ml: float = mass_left[0] / maxf(mass_left[1], 1)
	check(mass_left[1] > 0 and md > ml * 1.2, "the brightest are the ones drawn: %.2f M☉ drawn against %.2f left out" % [md, ml])
	SM.set_cluster_count(SM.CLUSTER_COUNT)
	SM.set_galaxy_seed(g.galaxy_seed)
	SM.all_stars_full()
	check(_field_names(SM) == names, "back at today's density, the same field: %d" % SM._home_field.size())
	field = SM._home_field                 # the old array was cleared in place along with the galaxy

	# ── Evolution ──
	var wrong: Array = []
	var giants: int = 0
	for s: Dictionary in field:
		var st: Dictionary = SE.state(float(s["mass"]), float(s["age"]) * 1.0e9, s["color"])
		var ph: String = str(st["phase"])
		if str(s["spectral"]) == "D":
			if ph != "White dwarf":
				wrong.append("%s %s" % [s["name"], ph])
		elif bool(st["remnant"]) or ph == "Planetary nebula":
			wrong.append("%s %s" % [s["name"], ph])
		if ph == "Red giant" or ph == "Supergiant":
			giants += 1
	check(wrong.is_empty(), "every star in the phase its spectrum says: %s" % str(wrong.slice(0, 5)))
	check(giants > 100, "the catalogue's giants are giants: %d" % giants)
	# Read off the catalogue rather than the field: whether these lie inside the home cell
	# depends on the galaxy seed, and Canopus, 310 ly out, never does any more.
	var row_of: Dictionary = {}
	for row: Array in rows:
		row_of[str(row[0])] = row
	# Dubhe's catalogued type is its companion's F dwarf; the star the light comes from is a K giant.
	check(row_of.has("Dubhe") and str(row_of["Dubhe"][2]) == "K",
		"Dubhe is a K star, not its companion's F: %s" % str((row_of.get("Dubhe", ["", 0, "-"]) as Array)[2]))
	for named: String in ["Dubhe", "Canopus", "Achernar"]:
		var row: Array = row_of.get(named, [])
		check(not row.is_empty(), "%s is in the catalogue" % named)
		if not row.is_empty():
			var st: Dictionary = SE.state(float(row[3]), float(row[4]) * 1.0e9, SM.spectral_color(str(row[2])))
			var want: String = "Main sequence" if named == "Achernar" else ("Supergiant" if named == "Canopus" else "Red giant")
			check(str(st["phase"]) == want, "%s is a %s: %s" % [named, want, st["phase"]])

	# ── Saves ──
	var path: String = "user://saves/home_stars.json"
	g.save_game(path)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(data is Dictionary and str(data.get("home_sky", "")) == "real", "a new game's save says so")
	g.load_game(path)
	SM.all_stars_full()
	check(SM.home_sky_real() and _field_names(SM) == names, "and reloads into the same field")

	var old: Dictionary = (data as Dictionary).duplicate(true)
	old.erase("home_sky")
	var old_path: String = "user://saves/home_stars_old.json"
	var f := FileAccess.open(old_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	g.load_game(old_path)
	SM.all_stars_full()
	var old_names: Array = _field_names(SM)
	check(not SM.home_sky_real() and not old_names.is_empty()
		and old_names.all(func(n: String) -> bool: return n.begins_with("procedural")),
		"a save from before the real sky keeps its invented stars: %s" % str(old_names.slice(0, 3)))
	g.save_game(old_path)
	var resaved: Variant = JSON.parse_string(FileAccess.get_file_as_string(old_path))
	check(resaved is Dictionary and str(resaved.get("home_sky", "")) == "procedural", "and saves again as such")
	g.load_game(path)
	SM.all_stars_full()
	check(SM.home_sky_real() and _field_names(SM) == names, "the real one loads back after it")

	print("FAILS: %d" % fails)
	quit()
