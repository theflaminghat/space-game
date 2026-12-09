extends SceneTree

## The star map's refresh costs what its readouts need, and runs when the map needs it.
##
## ── What was reported ──
##
## The star map lagged while the game ran, worse the later the game, and ran smoothly paused.
##
## ── What it was ──
##
## Paused, nothing is pushed to the map, so it only draws. Running, Game.refresh_star_map() ran
## four times a second on the UI throttle — and again from every arrival check, strike and finished
## laser, the arrival checks on every tick whether anything had arrived or not: at ten thousand
## times speed, one and a half rebuilds a frame. Each was about 100 ms at five thousand colonies:
##   53 ms  _player_colony_intel(): every colony's infrastructure, for an info box that shows one
##   25 ms  held_region_map_cells(): the region tile of every colony, looked up afresh each year
##   21 ms  _push_observation_range(): every colony's reach, three catalogue calls apiece
##    5 ms  the cluster alien pass searched all sixteen thousand clusters for the wanted few
## Measured on a run grown to year 2600 (4 937 colonies, 779 flights): 46 ms a frame at 1x
## against 25 paused, and 275 ms at 10 000x; after, 33 ms and 68 ms (45 ms with the map shut).
##
## ── What is asserted ──
##
## Each cheaper path gives what the full one gave:
##   ONE STAR'S INTEL. The map is sent the selected colony's readout alone, equal to its entry in
##   the full one; nothing for no selection or a star that is not ours; a new selection is sent at
##   once.
##   THE RANGE. The observation range kept between calls equals the whole pass over every colony
##   — at the start, with colonies founded since, and once a colony fields another telescope.
##   THE TILES. Tile presence from cached region ids equals the old pass over every inhabited world
##   and every cluster in the patch.
##   THE CLUSTER ALIENS. The same clusters, with the same shares, as the old search.
## And the work is done when it is wanted:
##   MARKED, NOT REBUILT. A simulation event marks the map stale without rebuilding it; the stale
##   map is rebuilt once when the clock stops, and the player's own orders still rebuild at once.
##   TERRITORY. A refresh with nothing moved leaves the front's and the regions' versions alone,
##   so _draw_territory keeps its projected marks; a real change still bumps them.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()


## The observation range as the old pass worked it out, over every colony.
func _full_range(g: Node) -> float:
	var r: float = maxf(200.0, g._telescope_power() * 250.0)
	for cs in g.colonized_stars:
		var cd: float = g._star_distance_ly(str(cs))
		var scopes: int = int(g._colony_infra_at(str(cs))["telescopes"])
		r = maxf(r, maxf(cd * 2.0, cd + float(scopes) * g.COLONY_TELESCOPE_REACH_LY))
	return r


func _kept_range(g: Node) -> float:
	return maxf(maxf(200.0, g._telescope_power() * 250.0), g._obs_colony_reach)


## Tile presence as the old pass worked it out.
func _full_presence(g: Node, SM: Script) -> Dictionary:
	var out: Dictionary = {}
	for w: String in g._inhabited_worlds():
		var wp: Vector3 = g._star_pos(w) if g._col_star_set.has(w) else \
			root.get_node("SolarSystem").sol_position()
		var wid: String = g._region_id(wp)
		out[wid] = maxf(float(out.get(wid, 0.0)), 0.35)
	for c: Dictionary in SM.star_clusters():
		var cf: float = clampf(float(g.cluster_colonized.get(str(c["name"]), 0.0)), 0.0, 1.0)
		if bool(c.get("is_home", false)):
			cf = 1.0
		if cf <= 0.0:
			continue
		var cid: String = g._region_id(c["pos"] as Vector3)
		out[cid] = maxf(float(out.get(cid, 0.0)), cf)
	return out


func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var SM: Script = load("res://StarMapPanel.gd")
	g.sidebar.show_star_map()
	var m: Control = g.sidebar.star_map
	for _i in range(5): await process_frame

	# Three hundred colonies, a third of them old enough to have fielded telescopes.
	var stars: Array = []
	for s in SM.all_stars():
		var nm: String = str((s as Dictionary)["name"])
		if nm != "Sol" and not g._star_occupied(nm):
			stars.append(nm)
	stars = stars.slice(5, 305)
	for i in range(200):
		g._colonize_star(str(stars[i]))
		if i % 3 == 0:
			g._colony_year[str(stars[i])] = float(g.year) - 1.2e5 - 1000.0 * float(i)
	check(g.colonized_stars.size() >= 200, "two hundred colonies: %d" % g.colonized_stars.size())
	var colony: String = str(stars[3])
	var other: String = str(stars[250])   # not settled
	g.refresh_star_map()

	# ── ONE STAR'S INTEL ──
	m._selected = -1
	m._selected_cluster = -1
	g.refresh_star_map()
	check(m._colony_intel.is_empty(), "nothing selected, no colony readout is built: %d entries"
		% m._colony_intel.size())
	check(m.focus_star(colony), "a colony can be selected")
	await process_frame
	var full: Dictionary = g._player_colony_intel()
	check(m._colony_intel.size() == 1 and m._colony_intel.has(colony),
		"selecting a colony sends its readout, at once: %s" % str(m._colony_intel.keys()))
	g.refresh_star_map()
	check(m._colony_intel.size() == 1 and m._colony_intel.get(colony) == full.get(colony),
		"and a refresh sends that one alone, equal to its entry in the full readout")
	check(full.size() == g.believed_colonies().size(),
		"the full readout still covers every colony: %d of %d" % [full.size(), g.believed_colonies().size()])
	check(m.focus_star(other), "a star that is not ours can be selected")
	await process_frame
	check(m._colony_intel.is_empty(), "and no readout is sent for it")

	# ── THE RANGE ──
	g._push_observation_range()
	check(is_equal_approx(_kept_range(g), _full_range(g)),
		"the kept range is the whole pass's: %.1f vs %.1f" % [_kept_range(g), _full_range(g)])
	# Colonies founded since, including the farthest yet, are added without a whole pass.
	var far: String = ""
	var far_d: float = 0.0
	for i in range(200, 300):
		var d: float = g._star_distance_ly(str(stars[i]))
		if d > far_d:
			far_d = d
			far = str(stars[i])
	for i in range(200, 300):
		g._colonize_star(str(stars[i]))
	var counted_before: int = g._obs_counted.size()
	g._push_observation_range()
	check(g._obs_counted.size() == counted_before + 100 or g._obs_counted.size() == g.colonized_stars.size(),
		"the hundred new colonies are counted: %d -> %d" % [counted_before, g._obs_counted.size()])
	check(is_equal_approx(_kept_range(g), _full_range(g)),
		"with them in, it is still the whole pass's: %.1f vs %.1f (farthest %s at %.0f ly)" % [
			_kept_range(g), _full_range(g), far, far_d])
	# A colony on the brink of another telescope gets it when the year comes round — one with
	# more telescopes than any other, so the one it gains moves the range.
	var brink: String = str(stars[0])
	g._colony_year[brink] = float(g.year) - 20.0 * g.COLONY_TELESCOPE_YEARS + 0.5
	g._obs_next_year = -INF   # the year moved under it: a whole pass, as a loaded save gets
	g._push_observation_range()
	var before: float = _kept_range(g)
	g.year += 1
	g._push_observation_range()
	check(is_equal_approx(_kept_range(g), _full_range(g)),
		"a year on, with a telescope more, it is still the whole pass's: %.1f vs %.1f" % [
			_kept_range(g), _full_range(g)])
	check(_kept_range(g) > before, "and it grew by that telescope: %.1f -> %.1f" % [before, _kept_range(g)])
	g.year -= 1

	# ── THE TILES ──
	var clusters: Array = SM.star_clusters()
	var some_cluster: String = ""
	for c: Dictionary in clusters:
		if not bool(c.get("is_home", false)):
			some_cluster = str(c["name"])
			break
	g.cluster_colonized[some_cluster] = 0.6
	g.cluster_colonized["No Such Cluster"] = 0.9   # outside the patch: the old pass never saw it
	g._tile_presence_year = -1
	g._refresh_tile_presence()
	var want: Dictionary = _full_presence(g, SM)
	check(g._tile_presence == want, "tile presence is the old pass's: %d tiles vs %d" % [
		g._tile_presence.size(), want.size()])

	# ── THE CLUSTER ALIENS ──
	g.cluster_aliens[some_cluster] = 0.25
	g.refresh_star_map()
	var ref: Dictionary = {}
	var wanted: Dictionary = {}
	for fi: int in SM.focus_cluster_indices():
		wanted[str((clusters[fi] as Dictionary)["name"])] = true
	for nm in g.cluster_colonized:
		wanted[str(nm)] = true
	for nm in g.cluster_aliens:
		wanted[str(nm)] = true
	if m.selected_star() != "":
		wanted[m.selected_star()] = true
	for c: Dictionary in clusters:
		var nm: String = str(c["name"])
		if bool(c.get("is_home", false)) or not wanted.has(nm):
			continue
		ref[nm] = g.cluster_alien_share(nm)
	var same: bool = ref.size() == m._cluster_alien.size()
	for k in ref:
		same = same and is_equal_approx(float(ref[k]), float(m._cluster_alien.get(k, -1.0)))
	check(same and m._cluster_alien.has(some_cluster),
		"the map gets the old search's clusters and shares: %d vs %d" % [m._cluster_alien.size(), ref.size()])
	check(not m._cluster_alien.has("No Such Cluster"), "and nothing outside the patch")
	g.cluster_colonized.erase("No Such Cluster")

	# ── MARKED, NOT REBUILT ──
	# A refresh overwrites the readout; a marker left in it says whether one ran.
	ss.paused = false
	ss.ui_paused = false
	g.refresh_star_map()
	m._colony_intel = {"marker": {}}
	# A probe still on its way, so the check runs to its end with nothing arriving — the case
	# that rebuilt the map on every tick.
	g.probe_missions.append({"target": other, "start_year": float(g.year),
		"end_year": float(g.year) + 1000.0})
	g._check_probe_arrivals()
	check(m._colony_intel.has("marker"), "an arrival check marks the map, it does not rebuild it")
	check(g._star_map_stale, "it is marked stale")
	ss.paused = true
	await process_frame
	check(not m._colony_intel.has("marker") and not g._star_map_stale,
		"the clock stopped, the stale map is rebuilt")
	m._colony_intel = {"marker": {}}
	for _i in range(3): await process_frame
	check(m._colony_intel.has("marker"), "once: a paused map that is not stale is left alone")
	g.refresh_star_map()
	check(not m._colony_intel.has("marker"), "and a direct refresh, as an order gives, rebuilds at once")
	ss.paused = false
	g.probe_missions.clear()

	# ── TERRITORY ──
	g.refresh_star_map()
	var fv: int = m._front_version
	var hv: int = m._held_regions_version
	g.refresh_star_map()
	g.refresh_star_map()
	check(m._front_version == fv and m._held_regions_version == hv,
		"refreshes with nothing moved leave the territory versions: front %d -> %d, regions %d -> %d"
			% [fv, m._front_version, hv, m._held_regions_version])
	var cells: Array = (m._held_regions as Array).duplicate(true)
	cells.append([Vector3(12345.0, 0.0, 0.0), 0.5])
	m.set_held_regions(cells)
	check(m._held_regions_version == hv + 1, "a real change still bumps it")

	print("FAILS: %d" % fails)
	quit()
