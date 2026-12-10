extends SceneTree

## The build panel opens one card at a time, and an orbital structure's open card lights its lane.
##
## ── What was asked ──
##
## Selecting an infrastructure type in the build panel shuts every other card that is open; and
## when the type is orbital, the structures of that type are highlighted, light green, in orbit
## round the world the panel is building on.
##
## ── What is asserted ──
##
## ONE CARD. Opening a card shuts the one open before it, every time; opening the open one shuts
## it, leaving none.
## THE LANE. Opening an orbital structure's card washes that lane's structures light green
## (material_overlay) and traces the lane in a light blue line; every other lane is left as it
## is. A card that is not orbital here — a ground building, or a radiator field that stands on a
## rocky world's ground instead of in orbit — highlights nothing, and takes off what was lit.
## ONLY WHILE IT IS POINTED AT. Shutting the card, switching to another tab, closing the planet
## panel or going to another world takes the highlight off; coming back to the tab puts it back,
## and a rebuild of the same world (research landing) keeps the card open and the lane lit.
## THE BELT TOO. Its lanes ring the Sun rather than a body, and are drawn under a key of their
## own; the highlight finds them there.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()


func _open_cards(bp: Node) -> Array:
	var out: Array = []
	for b: String in bp._families:
		if ((bp._families[b] as Dictionary)["body"] as Control).visible:
			out.append(b)
	return out


func _press(bp: Node, base: String) -> void:
	((bp._families[base] as Dictionary)["toggle"] as Button).pressed.emit()
	await process_frame


## Lanes of `body` that are drawn highlighted, by type — washed and traced both.
func _lit(body: Node) -> Array:
	var out: Array = []
	for lane: Dictionary in body._infra:
		var node: GeometryInstance3D = body._lane_node(lane)
		var washed: bool = node != null and node.material_overlay != null
		var ring: Node3D = lane.get("ring")
		var traced: bool = ring != null and ring.visible
		if washed or traced:
			out.append(str(lane["type"]))
		if washed != traced:
			out.append("HALF-LIT " + str(lane["type"]))
	return out


func _show(g: Node, planet: String) -> void:
	g.current_planet = planet
	g._planet_tabs.visible = true
	g._planet_tabs.current_tab = g.build_panel.get_index()
	g._refresh_planet_tabs()
	for _i in range(3): await process_frame


func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var bp = g.build_panel
	var said: Array = []
	bp.focus_changed.connect(func(p: String, b: String) -> void: said.append("%s|%s" % [p, b]))
	await _show(g, "earth")
	var earth: Node = g._body_node("earth")
	check(earth != null and not earth._infra.is_empty(), "Earth is drawn with its orbital lanes")
	if earth == null or earth._infra.is_empty():
		print("FAILS: %d" % fails); quit(); return

	# Sort Earth's cards into orbital here and not.
	var lane_types: Dictionary = {}
	for lane: Dictionary in earth._infra:
		lane_types[str(lane["type"])] = true
	var orbital: Array = []
	var grounded: Array = []
	for b: String in bp._families:
		(orbital if lane_types.has(b) else grounded).append(b)
	print("%d cards: %d orbital here, %d not" % [bp._families.size(), orbital.size(), grounded.size()])
	check(orbital.size() >= 3 and grounded.size() >= 3, "both kinds are listed")
	if orbital.size() < 3 or grounded.size() < 3:
		print("FAILS: %d" % fails); quit(); return
	check(_open_cards(bp).is_empty() and _lit(earth).is_empty(), "the list opens shut, and nothing is lit")

	# ── One card at a time ──
	for b: String in [grounded[0], grounded[1], orbital[0], grounded[2], orbital[1]]:
		await _press(bp, b)
		check(_open_cards(bp) == [b], "opening %s leaves it the only card open: %s" % [b, str(_open_cards(bp))])
		var levels: VBoxContainer = (bp._families[b] as Dictionary)["detail"]
		check(levels.get_child_count() > 0, "and %s's levels are built" % b)
		check(((bp._families[b] as Dictionary)["toggle"] as Button).text.begins_with("▼"),
			"its arrow points down")
	for b: String in bp._families:
		if b != orbital[1]:
			check(((bp._families[b] as Dictionary)["toggle"] as Button).text.begins_with("▶"),
				"and every other card's points across: %s" % b)
	await _press(bp, orbital[1])
	check(_open_cards(bp).is_empty(), "opening the open one shuts it: %s" % str(_open_cards(bp)))

	# ── An orbital card lights its lane, and only its lane ──
	var o: String = orbital[0]
	said.clear()
	await _press(bp, o)
	check(said == ["earth|" + o], "the panel says what it points at: %s" % str(said))
	check(_lit(earth) == [o], "opening %s lights its lane and no other: %s" % [o, str(_lit(earth))])
	var mat: StandardMaterial3D = earth.infra_highlight_material()   # through the instance: naming Planet compiles it before the autoloads
	var c: Color = mat.albedo_color
	check(c.g > 0.9 and c.r > 0.5 and c.b > 0.5 and c.r < 0.8 and c.b < 0.8,
		"in light green: %s" % str(c))
	check(mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and c.a < 1.0,
		"a wash over the hardware, the same on the night side")
	for lane: Dictionary in earth._infra:
		if str(lane["type"]) == o:
			var ring: MeshInstance3D = lane["ring"]
			check(ring.get_parent() == earth._lane_node(lane), "the line rides the lane's own node")
			var rc: Color = (ring.material_override as StandardMaterial3D).albedo_color
			check(rc.b > 0.9 and rc.r < 0.7 and rc.g < rc.b and rc.a > 0.5,
				"in light blue, while the structures stay green: %s" % str(rc))
			var a: AABB = ring.get_aabb()
			var r: float = float(lane["radius"])
			check(absf(maxf(a.size.x, a.size.z) - 2.0 * r) < 0.02 * r,
				"and traces the lane's radius: %.3f vs %.3f" % [maxf(a.size.x, a.size.z), 2.0 * r])
	await _press(bp, orbital[1])
	check(_lit(earth) == [orbital[1]], "another orbital card moves the light: %s" % str(_lit(earth)))
	await _press(bp, grounded[0])
	check(_lit(earth).is_empty() and g._infra_focus_body == null,
		"a ground building's card lights nothing: %s" % str(_lit(earth)))
	await _press(bp, o)
	await _press(bp, o)
	check(_lit(earth).is_empty(), "and shutting the card puts the light out: %s" % str(_lit(earth)))
	# A radiator field stands on the ground of a rocky world: listed, but not orbital on Earth.
	if bp._families.has("Thermal Radiator"):
		check(not lane_types.has("Thermal Radiator"), "Earth has no lane for its radiator fields")
		await _press(bp, "Thermal Radiator")
		check(_lit(earth).is_empty(), "so their card lights nothing")

	# ── Only while the panel is pointing ──
	await _press(bp, o)
	var other_tab: int = 0 if bp.get_index() != 0 else 1
	g._planet_tabs.current_tab = other_tab
	for _i in range(2): await process_frame
	check(_lit(earth).is_empty(), "another tab takes the light off: %s" % str(_lit(earth)))
	g._planet_tabs.current_tab = bp.get_index()
	for _i in range(3): await process_frame
	check(_open_cards(bp) == [o], "coming back, the card is still open: %s" % str(_open_cards(bp)))
	check(_lit(earth) == [o], "and the lane lit again: %s" % str(_lit(earth)))
	g._planet_tabs.visible = false
	await process_frame
	check(_lit(earth).is_empty(), "closing the planet panel takes it off")
	g._planet_tabs.visible = true
	await process_frame
	check(_lit(earth) == [o], "and opening it puts it back")
	bp.set_planet("earth", g._get_catalog_for_display())   # what research landing does
	await process_frame
	check(_open_cards(bp) == [o] and _lit(earth) == [o],
		"a rebuild of the same world keeps the card open and the lane lit: %s" % str(_open_cards(bp)))

	# ── Another world ──
	await _show(g, "mars")
	check(_open_cards(bp).is_empty(), "another world's list opens shut: %s" % str(_open_cards(bp)))
	check(_lit(earth).is_empty(), "and Earth's lane goes dark")
	var mars: Node = g._body_node("mars")
	if mars != null and bp._families.has(o):
		await _press(bp, o)
		check(_lit(mars) == [o], "the same card on Mars lights Mars's lane: %s" % str(_lit(mars)))
		check(_lit(earth).is_empty(), "and not Earth's")

	# ── The belt ──
	var belt: Node = g._body_node("asteroid_belt")
	check(belt != null and not belt._infra.is_empty(), "the belt is drawn with its lanes")
	if belt != null and not belt._infra.is_empty():
		await _show(g, "asteroid_belt")
		var bo: String = ""
		for lane: Dictionary in belt._infra:
			if bp._families.has(str(lane["type"])):
				bo = str(lane["type"])
				break
		check(bo != "", "the belt lists something it has a lane for")
		if bo != "":
			await _press(bp, bo)
			check(_lit(belt) == [bo], "and its card lights the belt's lane: %s" % str(_lit(belt)))
			for lane: Dictionary in belt._infra:
				check(not lane.has("mmi"), "a belt lane is still out of Planet's way")
				break
		await _show(g, "earth")
		check(_lit(belt).is_empty(), "leaving the belt puts its light out")

	print("FAILS: %d" % fails)
	quit()
