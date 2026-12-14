extends SceneTree

## The cluster shell is a SPHERE streamed around Sol, not a single fixed field.
##
## Each hex tile generates its own clusters deterministically from its axial coordinates, and
## the shell is the sphere of CLUSTER_SHELL_LY about the seed of Sol's own cluster, cut from the
## tiles it reaches.  It used to be every cluster in the seven tiles about Sol's — a rounded
## hexagon from above and a slab edge-on.  When the Shkadov thruster carries Sol into another
## cluster the sphere re-centres on that one's seed.  Within it, Sol's own cell and the cells
## bordering it are carved and drawn in full, and everything else is a point.
##
## Three things make this affordable and all are load-bearing: only the focus is carved (carving
## the whole patch measured 9.8 s per crossing), the focus is carved against the seeds near it
## and not the whole shell (100 ms of every crossing), and the in-cell case of set_cluster_origin
## is one distance test (it runs on every tick the thruster moves).

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var sm = g.sidebar.star_map
	var ss: Node = root.get_node("SolarSystem")

	# ── The tile grid agrees with the one Game addresses its regions on ──
	var sol_t: Vector2i = sm.tile_of(Vector3.ZERO)
	check("%d,%d" % [sol_t.x, sol_t.y] == g._region_id(Vector3.ZERO),
		"the panel and Game agree on which tile Sol is in")
	check(sm.tile_center(sol_t).length() < 1.0,
		"and Sol sits at its centre: %s" % str(sm.tile_center(sol_t).length()))
	var mismatches: int = 0
	for i in range(200):
		var q := Vector3(randf_range(-9000.0, 9000.0), randf_range(-9000.0, 9000.0),
			randf_range(-2500.0, 2500.0))
		var a: Vector2i = sm.tile_of(q)
		if "%d,%d" % [a.x, a.y] != g._region_id(q):
			mismatches += 1
	check(mismatches == 0, "and on every tile across the grid: %d mismatches" % mismatches)
	check(sm.tile_neighbours(sol_t).size() == 6, "a tile has six neighbours")
	var gb: Array = sm._galactic_basis()
	var gx: Vector3 = gb[0]
	var gy: Vector3 = gb[1]
	var gz: Vector3 = gb[2]

	# ── Which tiles a sphere reaches ──
	# Sol is at its tile's centre: the walls are the inradius away, the corners HEX_SIZE.
	var home_set: Array = [sol_t]
	var seven: Array = ([sol_t] as Array) + sm.tile_neighbours(sol_t)
	seven.sort()
	check(sm.tiles_within(Vector3.ZERO, sm.HEX_INRADIUS - 50.0) == home_set,
		"a sphere short of the walls reaches only its own tile")
	check(sm.tiles_within(Vector3.ZERO, sm.HEX_INRADIUS + 50.0) == seven,
		"one just past them reaches all six that share a wall")
	var corner: Vector3 = gx * sm.HEX_SIZE
	check((sm.tiles_within(corner, 10.0) as Array).size() == 3,
		"a corner is shared by three: %d" % (sm.tiles_within(corner, 10.0) as Array).size())
	check((sm.tiles_within(gz * (sm.HEX_HEIGHT_LY * 0.5 + 100.0), 50.0) as Array).is_empty(),
		"and nothing above the slab is in reach of a sphere that does not touch it")

	# ── The shell is a sphere about the home seed ──
	var all: Array = sm.star_clusters()
	var R: float = sm.CLUSTER_SHELL_LY
	check(is_equal_approx(R, sm.HEX_HEIGHT_LY * 0.5),
		"the shell is the largest sphere the slab holds: %.0f ly" % R)
	check(sm.shell_centre() == Vector3.ZERO, "and at the start it is centred on the home seed")
	check(sm.loaded_tiles() == seven,
		"which reaches Sol's tile and its six neighbours: %s" % str(sm.loaded_tiles()))
	var outside: int = 0
	for c: Dictionary in all:
		if (c["pos"] as Vector3).length() > R + 1.0e-3:
			outside += 1
	check(outside == 0, "no cluster lies outside it: %d" % outside)
	# Every cluster the held tiles have inside the sphere is in it — none is dropped.
	var inside_tiles: int = 0
	for t: Vector2i in sm.loaded_tiles():
		for c: Dictionary in (sm.tile_clusters(t) as Array):
			if (c["pos"] as Vector3).length() <= R:
				inside_tiles += 1
	check(inside_tiles == all.size(),
		"and every cluster inside it is: %d of %d" % [all.size(), inside_tiles])
	# Round: as far out along the plane as across it.  The old patch reached 4 300 ly or more in
	# the plane and 3 000 out of it.
	for d: Vector3 in [gx, -gx, gy, -gy, gz, -gz]:
		var reach: float = 0.0
		for c: Dictionary in all:
			var p: Vector3 = c["pos"]
			if p.normalized().dot(d) > 0.95:
				reach = maxf(reach, p.length())
		check(reach > 0.92 * R and reach <= R,
			"it reaches the sphere along %s: %.0f ly" % [str(d.snapped(Vector3.ONE * 0.01)), reach])
	# As many clusters as the seed density puts in the sphere — and the density is what made
	# them smaller: CLUSTER_COUNT a tile, 4.5 times the old 1 200.
	var tile_vol: float = 1.5 * sm.SQRT3 * sm.HEX_SIZE * sm.HEX_SIZE * sm.HEX_HEIGHT_LY
	var expect: float = float(sm.CLUSTER_COUNT) * (4.0 / 3.0 * PI * R * R * R) / tile_vol
	check(absf(float(all.size()) - expect) < 0.05 * expect,
		"%d clusters in the sphere, against %.0f from the density" % [all.size(), expect])
	check(float(sm.CLUSTER_COUNT) >= 4.5 * 1200.0, "four and a half times the old density")

	# Names are tile-addressed: a bare index means nothing once there is more than one tile.
	for c: Dictionary in [all[1], all[all.size() - 1]]:
		check(str(c["name"]).contains(":"),
			"a cluster is addressed by tile: '%s'" % str(c["name"]))

	# ── A landmark beyond the shell has no cluster to belong to ──
	check(not sm.cluster_containing(gx * (R - 200.0)).is_empty(),
		"a point inside the shell is in a cluster")
	check(sm.cluster_containing(gx * (R + 600.0)).is_empty(),
		"one past it is not, though its tile is loaded")

	# ── Generation is deterministic per tile ──
	var before_names: Array = []
	for c: Dictionary in all:
		before_names.append(str(c["name"]))
	var nb: Vector2i = sm.tile_neighbours(sol_t)[0]
	sm.set_cluster_origin(sm.tile_center(nb))          # leave, re-centring and evicting
	sm.set_cluster_origin(Vector3.ZERO)                # and come back
	var after: Array = sm.star_clusters()
	check(after.size() == all.size(), "returning rebuilds the same number of clusters")
	var same: bool = true
	for i in range(after.size()):
		if str((after[i] as Dictionary)["name"]) != str(before_names[i]):
			same = false
			break
	check(same, "and the identical ones, in the same order — a tile regenerates exactly as it was")
	all = after

	# ── Sol's own cluster, and the ones bordering it ──
	check(sm.sol_cluster_index() >= 0, "Sol is inside a cluster")
	check(bool((sm.star_clusters()[sm.sol_cluster_index()] as Dictionary).get("is_home", false)),
		"which at the start of a run is the home cluster")
	var focus: PackedInt32Array = sm.focus_cluster_indices()
	check(focus.size() >= 4, "it has bordering clusters: %d" % focus.size())
	check(focus.size() < all.size() / 10,
		"and they are a neighbourhood, not the whole shell: %d of %d" % [focus.size(), all.size()])
	check(focus.has(sm.sol_cluster_index()), "the focus includes Sol's own cluster")
	for i: int in focus:
		check(not (sm.cluster_cell_faces(i) as Array).is_empty(),
			"every focus cluster has a carved cell")
	# Nothing outside the focus is carved — that is what keeps a crossing affordable.
	var carved_outside: int = 0
	for i in range(all.size()):
		if not focus.has(i) and not (sm.cluster_cell_faces(i) as Array).is_empty():
			carved_outside += 1
	check(carved_outside == 0, "and nothing outside it is: %d" % carved_outside)

	# ── Crossing a cluster border swaps the focus ──
	var old_focus: Array = []
	for i: int in focus:
		old_focus.append(str((sm.star_clusters()[i] as Dictionary)["name"]))
	# Step onto a cluster that is NOT currently bordering, and the neighbourhood must change.
	var far_idx: int = -1
	for i in range(all.size()):
		if not focus.has(i):
			far_idx = i
			break
	check(far_idx >= 0, "there is a cluster outside the current focus to move to")
	var far: Dictionary = sm.star_clusters()[far_idx]
	sm.set_cluster_origin(far["pos"] as Vector3)
	check(str((sm.star_clusters()[sm.sol_cluster_index()] as Dictionary)["name"]) == str(far["name"]),
		"Sol is now in that cluster")
	check(sm.shell_centre() == far["pos"], "and the shell is re-centred on its seed")
	var off: int = 0
	for c: Dictionary in sm.star_clusters():
		if (c["pos"] as Vector3).distance_to(far["pos"] as Vector3) > R + 1.0e-3:
			off += 1
	check(off == 0, "every cluster in the shell is within its radius of the new centre: %d" % off)
	var new_focus: Array = []
	for i: int in sm.focus_cluster_indices():
		new_focus.append(str((sm.star_clusters()[i] as Dictionary)["name"]))
	check(new_focus.size() >= 4, "it has its own bordering clusters: %d" % new_focus.size())
	var kept: int = 0
	for n in new_focus:
		if old_focus.has(n):
			kept += 1
	check(kept < new_focus.size(),
		"and they are not the old ones: %d of %d carried over" % [kept, new_focus.size()])

	# ── The focus is carved against the seeds near it, and comes out exactly as from all ──
	var cl_now: Array = sm.star_clusters()
	var gp: Array = []
	for c: Dictionary in cl_now:
		gp.append(c["pos"])
	var worst: float = 0.0
	var rivals_differ: int = 0
	for i: int in sm.focus_cluster_indices():
		var full: Array = sm._carve_cell(gp, i, gp.size(),
			sm._nearest_rivals(gp, i, gp.size(), sm.CELL_RIVALS_K))
		var vf: float = sm._faces_volume(full[0])
		worst = maxf(worst, absf(vf - sm._faces_volume(sm.cluster_cell_faces(i))) / vf)
		var ra: Array = Array(full[1])
		ra.sort()
		var rb: Array = Array(sm._cell_rivals[i])
		rb.sort()
		if ra != rb:
			rivals_differ += 1
	check(worst < 1.0e-9, "every focus cell has the volume the whole shell gives it: %s" % str(worst))
	check(rivals_differ == 0, "and the same bounding rivals: %d differ" % rivals_differ)

	# ── Moving across tiles swaps the loaded tiles ──
	var old_tiles: Array = sm.loaded_tiles()
	var away: Vector3 = sm.tile_center(nb)
	sm.set_cluster_origin(away)
	var now_tiles: Array = sm.loaded_tiles()
	check(sm.loaded_tile() == sm.tile_of(sm.shell_centre()), "the shell is centred in the tile Sol entered")
	check(now_tiles == sm.tiles_within(away, R + sm.SHELL_SLACK_LY),
		"the tiles held are the ones within the shell and its slack of Sol: %d" % now_tiles.size())
	var dropped: int = 0
	for t: Vector2i in old_tiles:
		if not now_tiles.has(t):
			dropped += 1
			check(not sm._tile_cache.has(t), "%s is no longer reached and is evicted" % str(t))
	check(dropped > 0, "some tiles stop being reached: %d" % dropped)
	var added: int = 0
	for t: Vector2i in now_tiles:
		if not old_tiles.has(t):
			added += 1
	check(added > 0, "and new ones are generated: %d" % added)

	# ── Out of the disc there is nothing ──
	sm.set_cluster_origin(gz * (sm.HEX_HEIGHT_LY * 0.5 + R + sm.SHELL_SLACK_LY + 500.0))
	check(sm.star_clusters().is_empty(), "far above the disc the shell is empty")
	check(sm.sol_cluster_index() == -1, "and Sol is in no cluster, not one left over from before")
	var pv: int = sm.patch_version()
	for i in range(50):
		sm.set_cluster_origin(gz * (sm.HEX_HEIGHT_LY * 0.5 + R + sm.SHELL_SLACK_LY + 500.0 + float(i)))
	check(sm.patch_version() == pv, "and it is not rebuilt on every tick while it stays empty")
	sm.set_cluster_origin(Vector3.ZERO)
	check(sm.star_clusters().size() == all.size(), "back in the disc it is whole again")

	# ── The in-cell path is free, because it runs on every tick ──
	sm.set_cluster_origin(Vector3.ZERO)
	var centre: Vector3 = (sm.star_clusters()[sm.sol_cluster_index()] as Dictionary)["pos"]
	var t0: int = Time.get_ticks_msec()
	for i in range(20000):
		sm.set_cluster_origin(centre + Vector3(float(i) * 1.0e-4, 0.0, 0.0))
	var ms: int = Time.get_ticks_msec() - t0
	check(ms < 400, "20 000 in-cell updates stay cheap: %d ms" % ms)

	# ── Game drives it from Sol's real position ──
	ss.reset_star()
	ss.set_star_mirror_coverage(1.0)
	# Along the galactic plane, so Sol stays in the disc the clusters fill.
	ss.aim_star_thrust(gx, "stream")
	ss.star_thrust_mult = 1.0e9          # the console cheat, so the star actually goes somewhere
	# By name: an index is only good for one shell, and the shell re-centres as Sol crosses.
	var start_cluster: String = str((sm.star_clusters()[sm.sol_cluster_index()] as Dictionary)["name"])
	for _y in range(40):
		g._run_star_thrust(365.25 * 2.0e8)
	check(ss.star_drift_dist_ly > 0.0, "the thruster moved Sol: %s ly" % str(ss.star_drift_dist_ly))
	var sol_now: Vector3 = ss.sol_position()
	var held: Dictionary = sm.star_clusters()[sm.sol_cluster_index()]
	var nearest_d: float = INF
	for c: Dictionary in sm.star_clusters():
		nearest_d = minf(nearest_d, (c["pos"] as Vector3).distance_to(sol_now))
	check(is_equal_approx((held["pos"] as Vector3).distance_to(sol_now), nearest_d),
		"Sol's cluster is the one whose seed is nearest where Sol now is")
	check(sm.shell_centre() == held["pos"], "and the shell is centred on it")
	if ss.star_drift_dist_ly > sm.sol_cell_reach_ly():
		check(str(held["name"]) != start_cluster,
			"and it has left its starting cluster: %.0f ly out" % ss.star_drift_dist_ly)
	ss.reset_star()

	print("FAILS: %d" % fails)
	quit()
