extends SceneTree

## Moons and orbital hardware turn into blur rings by their own orbits, not by one speed.
##
## ── What was asked ──
##
## Render moons and orbital infrastructure as blurs at high speeds, and not past some arbitrary
## speed: look at each orbit and work out where it stops being useful to draw.
##
## ── What it was ──
##
## Every moon and every lane was drawn at every speed up to the system's cutoff (100x) and hidden
## past it. A moon goes round in three to thirteen seconds at 1x, so at 100x it was twenty laps a
## second, a dot somewhere new every frame; a full lane of sixty-four identical structures was a
## wagon wheel from 6x up. Past the cutoff a gas giant still drawn carried moons doing a lap a
## frame, and the Sun's lanes and the whole Dyson swarm vanished.
##
## ── What is asserted ──
##
##   THE RULE. An orbit is followed while a lap takes ORBIT_MIN_SECONDS of real time (the giants'
##   rule), and, carrying N identical things evenly spaced, while a frame moves them under half a
##   spacing — a lap in 2N frames.
##   MOONS. On every rung, each moon is drawn exactly when its own lap passes, else its ring is up;
##   a giant still drawn past the cutoff carries rings; stopped, every moon is drawn.
##   LANES. A lane of hardware goes by its period and its count — a full one gives way rungs before
##   a lone structure on the same lane would — its structures leaving the screen by layer while the
##   ring, and the line the build panel traces round it, stay on the lane's node. The Sun's lanes
##   show as rings past the cutoff instead of vanishing.
##   THE SWARM. Each lane goes by its own period and its pattern; a full lane is a ring rungs
##   before a sparse one, and past the cutoff the swarm is rings rather than nothing.
##   THE RINGS. Each runs along the orbit it smears, in the blur rings' materials: a moon's a tube
##   as thick as the moon; a lane's and a swarm lane's the shape their own model sweeps out going
##   round, as far in, out, up and down as the model reaches, worked out here from its vertices —
##   which for a Dyson panel is a flat band as tall as the panel, not a tube.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()


## Run at `mult` times the base rate, unstopped, and let the bodies hear of it.
func _at(ss: Node, mult: float) -> void:
	ss.paused = false
	ss.ui_paused = false
	ss.seconds_per_day = ss.TIMESCALE_BASE / mult


## The independent sum: a lap of `period_1x_s` real seconds at 1x, run at `mult`, carrying `n`.
func _followed(period_1x_s: float, mult: float, n: int) -> bool:
	return period_1x_s / mult >= maxf(0.5, 2.0 * float(maxi(n, 1)) / 60.0)


## Every vertex of `ring` lies within `tube` of the circle of radius `r` round the origin in the
## plane with normal `nrm` — within a little, for the chords.
func _hugs(ring: MeshInstance3D, r: float, nrm: Vector3, tube: float) -> bool:
	var verts: PackedVector3Array = (ring.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var n: Vector3 = nrm.normalized()
	for v: Vector3 in verts:
		var h: float = v.dot(n)
		var rho: float = (v - n * h).length()
		if Vector2(rho - r, h).length() > tube * 1.02 + r * 0.001:
			return false
	return verts.size() > 0


## How far `mesh`, stood by `basis` at (r, 0, 0) on an orbit about +Y, reaches: its least and
## greatest distance from the axis less r (x) and height along it (y).  From the vertices, not
## through the profile under test.
func _extent(mesh: Mesh, basis: Basis, r: float) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for si in range(mesh.get_surface_count()):
		for v: Vector3 in (mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			var p: Vector3 = Vector3(r, 0.0, 0.0) + basis * v
			var q := Vector2(Vector2(p.x, p.z).length() - r, p.y)
			lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y))
			hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
	return Rect2(lo, hi - lo)


## The same of a ring's own vertices, about the axis `nrm` through its centre, against radius `r`.
func _ring_extent(ring: MeshInstance3D, nrm: Vector3, r: float) -> Rect2:
	var n: Vector3 = nrm.normalized()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v: Vector3 in ((ring.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
		var h: float = v.dot(n)
		var q := Vector2((v - n * h).length() - r, h)
		lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.y))
		hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.y))
	return Rect2(lo, hi - lo)


## How many of `ring`'s triangles are wound against their normals: Godot's fronts run clockwise as
## seen from the front, so the winding's cross product should point against them.
func _wound_wrong(ring: MeshInstance3D) -> int:
	var arrs: Array = (ring.mesh as ArrayMesh).surface_get_arrays(0)
	var v: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
	var nm: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arrs[Mesh.ARRAY_INDEX]
	var bad: int = 0
	for t in range(0, idx.size(), 3):
		var a: int = idx[t]
		var b: int = idx[t + 1]
		var c: int = idx[t + 2]
		if (v[b] - v[a]).cross(v[c] - v[a]).dot(nm[a] + nm[b] + nm[c]) >= 0.0:
			bad += 1
	return bad if idx.size() > 0 else -1


## Whether two extents agree to within a twentieth of the larger's size.
func _same_extent(a: Rect2, b: Rect2) -> bool:
	var tol: float = 0.05 * maxf(maxf(a.size.x, a.size.y), maxf(b.size.x, b.size.y)) + 1.0e-4
	return a.position.distance_to(b.position) < tol and a.end.distance_to(b.end) < tol


## The depth pass, then the blur ring shader after it, and something of what is behind hidden.
func _blur_materials_ok(ring: MeshInstance3D, P: Script) -> bool:
	var depth: ShaderMaterial = ring.material_override as ShaderMaterial
	var col: ShaderMaterial = depth.next_pass as ShaderMaterial if depth != null else null
	return depth != null and col != null \
		and depth.shader == P.BLUR_DEPTH_SHADER and depth.render_priority == P.BLUR_DEPTH_PRIORITY \
		and col.render_priority == P.BLUR_DEPTH_PRIORITY + 1 \
		and col.shader == P.BLUR_RING_SHADER \
		and P.blur_coverage(ring) > 0.0


func _run() -> void:
	seed(20261212)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var P: Script = load("res://planet.gd")
	var planets: Node3D = g.get_node("WorldRoot/Planets")
	var earth: Node3D = planets.get_node("earth")
	var jupiter: Node3D = planets.get_node("jupiter")
	var sun: Node3D = planets.get_node("sun")
	var rungs: Array = []
	for t: Dictionary in g.SPEED_TIERS:
		rungs.append(float(t["mult"]))

	# ── THE RULE ──
	check(is_equal_approx(ss.frame_hz, 60.0), "no screen, 60 frames a second: %s" % str(ss.frame_hz))
	check(is_equal_approx(ss.orbit_min_seconds(1), 0.5), "one thing: the eye's half second")
	check(is_equal_approx(ss.orbit_min_seconds(15), 0.5), "fifteen: the two limits meet")
	check(is_equal_approx(ss.orbit_min_seconds(64), 64.0 * 2.0 / 60.0),
		"sixty-four: a lap in 128 frames: %.3f" % ss.orbit_min_seconds(64))
	_at(ss, 10.0)
	check(ss.orbit_followable(20.0) and not ss.orbit_followable(19.0),
		"at 10x a twenty-day lap is half a second, nineteen days is not")
	check(is_equal_approx(ss.orbit_blur_mult(20.0), 10.0), "so twenty days gives way past 10x")
	check(is_equal_approx(ss.orbit_blur_mult(-20.0), 10.0), "whichever way it goes round")
	check(ss.orbit_blur_mult(100.0, 64) < ss.orbit_blur_mult(100.0, 1),
		"a lane of sixty-four gives way before a lone structure on the same orbit")

	# ── MOONS ──
	var bodies: Array = [earth, planets.get_node("mars"), jupiter, planets.get_node("saturn")]
	var flipped: int = 0
	for mult: float in rungs:
		if mult > ss.ORBIT_BLUR_ABOVE_MULT:
			break
		_at(ss, mult)
		for b: Node3D in bodies:
			b._sync_visibility()
			for m: Dictionary in b._moons:
				var want: bool = _followed(TAU / absf(float(m["speed"])), mult, 1)
				var moon: Node3D = m["node"]
				var ring: Node3D = m.get("blur")
				check(moon.visible == want and (ring != null and ring.visible) == (not want),
					"%sx: %s drawn=%s, ring=%s (wanted %s)" % [str(mult), moon.name, str(moon.visible),
						str(ring != null and ring.visible), "drawn" if want else "a ring"])
				if mult == 1.0:
					check(want, "%s is followed at 1x" % moon.name)
				if not want:
					flipped += 1
	check(flipped > 0, "some moon becomes a ring under the cutoff")
	_at(ss, ss.ORBIT_BLUR_ABOVE_MULT)
	for b: Node3D in bodies:
		b._sync_visibility()
		for m: Dictionary in b._moons:
			check(not (m["node"] as Node3D).visible and (m["blur"] as Node3D).visible,
				"at the cutoff %s is a ring" % (m["node"] as Node).name)
	# Past the cutoff, a giant still drawn carries rings; a rocky world hides them with itself.
	_at(ss, 1000.0)
	jupiter._sync_visibility()
	earth._sync_visibility()
	check(jupiter.visible and not earth.visible, "at 1 000x Jupiter is drawn and Earth is a ring")
	for m: Dictionary in jupiter._moons:
		var ring: Node3D = m["blur"]
		check(ring.visible and ring.is_visible_in_tree() and not (m["node"] as Node3D).visible,
			"at 1 000x %s is a ring round a drawn Jupiter" % (m["node"] as Node).name)
	check(not (earth._moons[0]["blur"] as Node3D).is_visible_in_tree(),
		"and the Moon's ring goes with Earth's body")
	# Stopped, everything is drawn.
	ss.paused = true
	for b: Node3D in [earth, jupiter]:
		b._sync_visibility()
		for m: Dictionary in b._moons:
			check((m["node"] as Node3D).visible and not (m["blur"] as Node3D).visible,
				"paused at 1 000x %s is drawn" % (m["node"] as Node).name)
	ss.paused = false
	# The ring runs along the moon's orbit, as thick as the moon.
	for m: Dictionary in jupiter._moons:
		var ring: MeshInstance3D = m["blur"]
		check(ring.get_parent() == jupiter, "%s's ring is in Jupiter's frame" % ring.name)
		check(_hugs(ring, float(m["radius"]), P.infra_orbit_normal(float(m["incl"])), 0.5 * float(m["size"])),
			"%s's ring runs along its orbit" % ring.name)
		# The moon is on the circle the ring is swept round: in its plane, at its radius.
		var pos: Vector3 = (m["node"] as Node3D).position
		var nrm: Vector3 = P.infra_orbit_normal(float(m["incl"]))
		check(absf(pos.dot(nrm)) < 1.0e-4 and absf((pos - nrm * pos.dot(nrm)).length() - float(m["radius"])) < 1.0e-4,
			"and through where the moon is")
		check(_blur_materials_ok(ring, P), "%s: the blur rings' materials" % ring.name)
	# Held as the moon is while the body is taken apart.
	var io: Dictionary = jupiter._moons[0]
	jupiter._shrink = 0.5
	jupiter._hold_satellites()
	check(((io["blur"] as Node3D).scale - Vector3.ONE * 2.0).length() < 1.0e-5,
		"a shrinking giant holds its moons' rings at their size")
	jupiter._shrink = 1.0
	jupiter._hold_satellites()

	# ── LANES ──
	# Fill one of Earth's lanes, and put one structure on another.
	_at(ss, 1.0)
	var full: Dictionary = {}
	var lone: Dictionary = {}
	for lane: Dictionary in earth._infra:
		if full.is_empty():
			full = lane
		elif lone.is_empty():
			lone = lane
	var roster: Array = g.planet_buildings.get("earth", [])
	for _k in range(earth.INFRA_MAX_PER_LANE):
		roster.append(str(full["type"]))
	roster.append(str(lone["type"]))
	g.planet_buildings["earth"] = roster
	g._mark_prod_dirty("earth")
	g._recompute_production_cache()
	earth._infra_poll = 1.0
	earth._update_infra(0.0)
	var n_full: int = (full["mm"] as MultiMesh).visible_instance_count
	var n_lone: int = (lone["mm"] as MultiMesh).visible_instance_count
	check(n_full == earth.INFRA_MAX_PER_LANE and n_lone == 1,
		"a full lane and a lone structure: %d, %d" % [n_full, n_lone])
	var gave: Dictionary = {}
	for mult: float in rungs:
		if mult > ss.ORBIT_BLUR_ABOVE_MULT:
			break
		_at(ss, mult)
		earth._sync_visibility()
		for pair: Array in [[full, n_full], [lone, n_lone]]:
			var lane: Dictionary = pair[0]
			var want: bool = _followed(TAU / absf(float(lane["motion"])), mult, int(pair[1]))
			var node: GeometryInstance3D = earth._lane_node(lane)
			var ring: Node3D = lane.get("blur")
			check(P.lane_structures_drawn(lane) == want and (node.layers != 0) == want
				and node.visible and ((ring != null and ring.visible) == (not want)),
				"%sx: %d on %s drawn=%s layers=%d ring=%s (wanted %s)" % [str(mult), int(pair[1]),
					str(lane["type"]), str(P.lane_structures_drawn(lane)), node.layers,
					str(ring != null and ring.visible), "drawn" if want else "a ring"])
			if not want and not gave.has(lane["type"]):
				gave[lane["type"]] = mult
	check(rungs.find(float(gave.get(full["type"], 1.0e30))) >= 0, "the full lane gives way under the cutoff")
	# The lone structure's period is the full lane's own scaled by its rate, so compare the rungs
	# each count alone would give way at on the full lane's orbit.
	var full_period_days: float = TAU / (absf(float(full["motion"])) * ss.TIMESCALE_BASE)
	check(ss.orbit_blur_mult(full_period_days, n_full) < ss.orbit_blur_mult(full_period_days, 1),
		"sixty-four structures give way sooner than one would on the same lane")
	# The ring and the build panel's line ride the lane's node, which stays on screen.
	_at(ss, ss.ORBIT_BLUR_ABOVE_MULT)
	earth._sync_visibility()
	var fring: MeshInstance3D = full["blur"]
	check(fring.get_parent() == earth._lane_node(full), "the ring rides the lane's node")
	# Every lane's ring is the shape its own structure sweeps out, stood as the lane stands it.
	for lane: Dictionary in earth._infra:
		var mm: MultiMesh = lane["mm"]
		var r: float = float(lane["radius"])
		var ms: float = float(lane["mscale"])
		var lring: MeshInstance3D = earth._lane_blur_ring(lane) if lane.get("blur") == null else lane["blur"]
		var want: Rect2 = _extent(mm.mesh, P.infra_orientation(Vector3(r, 0, 0), Vector3.UP) * ms, r)
		var got: Rect2 = _ring_extent(lring, P.infra_orbit_normal(float(lane["incl"])), r)
		check(_same_extent(want, got),
			"%s: its ring reaches as far as the structure does: %s, against %s" % [
				str(lane["type"]), str(got), str(want)])
		check(_wound_wrong(lring) == 0, "%s: every face of its ring is wound to face out: %d not" % [
			str(lane["type"]), _wound_wrong(lring)])
	check(_blur_materials_ok(fring, P), "in the blur rings' materials")
	# Where _update_infra puts a structure on the lane is on that circle.
	var spot: Vector3 = P.moon_orbit_point(float(full["radius"]), float(full["incl"]), 0.7)
	var fn: Vector3 = P.infra_orbit_normal(float(full["incl"]))
	check(absf(spot.dot(fn)) < 1.0e-5, "the lane's structures fly in the ring's plane")
	check(earth.highlight_infra(str(full["type"])), "the build panel points at the full lane")
	var line: Node3D = full.get("ring")
	check(line != null and line.is_visible_in_tree() and fring.is_visible_in_tree(),
		"and its line is drawn round the ring")
	earth.highlight_infra("")
	# Stopped, drawn.
	ss.paused = true
	earth._sync_visibility()
	check(P.lane_structures_drawn(full) and earth._lane_node(full).layers != 0 and not fring.visible,
		"paused, the full lane's structures are back")
	ss.paused = false

	# The Sun's lanes past the cutoff: rings, where they used to vanish.
	var sroster: Array = g.planet_buildings.get("sun", [])
	var slane: Dictionary = sun._infra[0]
	for _k in range(8):
		sroster.append(str(slane["type"]))
	g.planet_buildings["sun"] = sroster
	g._mark_prod_dirty("sun")
	g._recompute_production_cache()
	sun._infra_poll = 1.0
	sun._update_infra(0.0)
	_at(ss, 1000.0)
	sun._sync_visibility()
	check((slane["mm"] as MultiMesh).visible_instance_count == 8, "eight on one of the Sun's lanes")
	check(slane.get("blur") != null and (slane["blur"] as Node3D).is_visible_in_tree()
		and sun._lane_node(slane).visible and sun._lane_node(slane).layers == 0,
		"at 1 000x the Sun's lane is a ring, not gone")
	var empty_rings: int = 0
	for lane: Dictionary in sun._infra:
		if (lane["mm"] as MultiMesh).visible_instance_count == 0 and lane.get("blur") != null \
				and (lane["blur"] as Node3D).visible:
			empty_rings += 1
	check(empty_rings == 0, "an empty lane has no ring: %d" % empty_rings)
	# Driven through the frame, as the game does it: crossing two rungs under the cutoff announces
	# nothing, so the bodies have to notice for themselves.
	_at(ss, 1.0)
	for _i in range(3): await process_frame
	_at(ss, 1.0)
	await process_frame
	var fast: bool = not _followed(TAU / absf(float(full["motion"])), 20.0, n_full)
	ss.seconds_per_day = ss.TIMESCALE_BASE / 20.0
	for _i in range(2): await process_frame
	if not (ss.paused or ss.ui_paused):
		check(P.lane_structures_drawn(full) == (not fast) and earth._moons[0]["node"].visible
			== _followed(TAU / absf(float(earth._moons[0]["speed"])), 20.0, 1),
			"moving 1x to 20x, Earth's lane and Moon follow on the next frame")

	# ── THE SWARM ──
	_at(ss, 1.0)
	var cap0: int = int(planets._lane_cap[0])
	g.planet_buildings["sun"] = (g.planet_buildings["sun"] as Array).filter(
		func(b: Variant) -> bool: return str(b) != str(g.SWARM_BUILDING))
	g.solar_satellites_deployed = cap0 + 3     # the first lane full, three into the second
	planets._process(float(planets.SWARM_POLL_SEC) + 0.01)
	var vis: int = planets._swarm_mm.visible_instance_count
	check(vis == cap0 + 3, "a full first lane and three on the second: %d" % vis)
	check(int(planets._lane_pattern[0]) == cap0, "a full lane repeats at every slot: %d" % int(planets._lane_pattern[0]))
	check(int(planets._lane_pattern[1]) < int(planets._lane_cap[1]) / 4,
		"three panels repeat far less often: %d" % int(planets._lane_pattern[1]))
	var swarm_gave: Array = [0.0, 0.0]
	for mult: float in rungs:
		if mult > ss.ORBIT_BLUR_ABOVE_MULT:
			break
		_at(ss, mult)
		planets._sync_visibility()
		for lane in range(2):
			var per_s: float = TAU / float(planets._lane_motion[lane]) * ss.TIMESCALE_BASE
			var want: bool = _followed(per_s, mult, int(planets._lane_pattern[lane]))
			var ring: Node3D = planets._lane_rings[lane]
			check((planets._lane_drawn[lane] == 1) == want and (ring != null and ring.visible) == (not want),
				"%sx: swarm lane %d drawn=%d ring=%s (wanted %s)" % [str(mult), lane,
					planets._lane_drawn[lane], str(ring != null and ring.visible), "drawn" if want else "a ring"])
			if not want and swarm_gave[lane] == 0.0:
				swarm_gave[lane] = mult
		var third: Node3D = planets._lane_rings[2]
		check(planets._lane_drawn[2] == 1 and (third == null or not third.visible),
			"%sx: an empty lane is neither" % str(mult))
	check(swarm_gave[0] > 0.0 and (swarm_gave[1] == 0.0 or swarm_gave[0] < swarm_gave[1]),
		"the full lane gives way first: %s, %s" % [str(swarm_gave[0]), str(swarm_gave[1])])
	_at(ss, 1000.0)
	planets._sync_visibility()
	check(not planets._swarm_mmi.visible and (planets._lane_rings[0] as Node3D).visible
		and (planets._lane_rings[1] as Node3D).visible, "at 1 000x the swarm is rings, not gone")
	var r0: MeshInstance3D = planets._lane_rings[0]
	var lb: Basis = planets._lane_basis[0]
	var rv0: float = float(planets._lane_rvis[0]) * planets._sun_visual_mult()
	# A collector stood at the lane's start in the lane's own frame, as the swarm stands one: as
	# wide as its level makes it (these are launched, so level I), the thickness the model's.
	var frac0: float = DysonSwarm.side_fraction(1)
	var _stand := func(rv: float) -> Basis:
		var face: float = planets._panel_scale * frac0 * DysonSwarm.closed_side(rv) / planets._panel_face
		return Basis(Vector3.BACK * face, Vector3.RIGHT * planets._panel_scale, Vector3.UP * face)
	var side0: float = frac0 * DysonSwarm.closed_side(rv0)
	var pwant: Rect2 = _extent(planets._swarm_mm.mesh, _stand.call(rv0), rv0)
	var pgot: Rect2 = _ring_extent(r0, lb.y, rv0)
	check(_same_extent(pwant, pgot),
		"the first lane's ring reaches as far as a panel does: %s, against %s" % [str(pgot), str(pwant)])
	check(pgot.size.y > 0.9 * side0 and pgot.size.x < 0.1 * pgot.size.y,
		"a flat band as tall as a panel, not a tube: %.4f tall, %.4f thick" % [pgot.size.y, pgot.size.x])
	check(_wound_wrong(r0) == 0, "every face of the band is wound to face out: %d not" % _wound_wrong(r0))
	# Back to front where the rings round the one centre cross: the far halves outermost first,
	# then the near halves innermost first (Planet.pair_blur_ring).
	var r1: MeshInstance3D = planets._lane_rings[1]
	var rv1: float = float(planets._lane_rvis[1]) * planets._sun_visual_mult()
	var f0: MeshInstance3D = r0.get_node_or_null(P.BLUR_FAR_NAME)
	var f1: MeshInstance3D = r1.get_node_or_null(P.BLUR_FAR_NAME)
	check(f0 != null and f1 != null and f0.mesh == r0.mesh and f0.material_override == r0.material_override
		and is_equal_approx(f0.transparency, r0.transparency) and f0.visible and f0.is_visible_in_tree(),
		"each swarm ring is drawn as two halves, as much of it in each")
	if f0 != null and f1 != null:
		check(absf(r0.sorting_offset - rv0) < 1.0e-3 and absf(f0.sorting_offset + rv0) < 1.0e-3
			and absf(r1.sorting_offset - rv1) < 1.0e-3 and absf(f1.sorting_offset + rv1) < 1.0e-3,
			"sorted a radius nearer and a radius further: %+.4f %+.4f on %.4f, %+.4f %+.4f on %.4f" % [
				r0.sorting_offset, f0.sorting_offset, rv0, r1.sorting_offset, f1.sorting_offset, rv1])
	# The band's face toward the star is lit by it: its normals there point in, at the star.
	var ba: Array = (r0.mesh as ArrayMesh).surface_get_arrays(0)
	var inward: int = 0
	var inner: int = 0
	var lbn: Vector3 = lb.y.normalized()
	for k in range((ba[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()):
		var bv: Vector3 = ba[Mesh.ARRAY_VERTEX][k]
		var flat: Vector3 = bv - lbn * bv.dot(lbn)
		if flat.length() - rv0 < pgot.position.x + 0.25 * pgot.size.x:
			inner += 1
			if (ba[Mesh.ARRAY_NORMAL][k] as Vector3).dot(-flat.normalized()) > 0.9:
				inward += 1
	check(inner > 0 and inward >= inner / 2,
		"the band's inner face looks at the star: %d of %d inner corners" % [inward, inner])
	check(_blur_materials_ok(r0, P), "in the blur rings' materials")
	ss.paused = true
	planets._sync_visibility()
	check(planets._swarm_mmi.visible and not (planets._lane_rings[0] as Node3D).visible,
		"paused, the panels are back")
	ss.paused = false
	# The Sun swelling: the ring keeps to the lane.
	var built_f: float = float(planets._ring_sun_f[0])
	planets._swarm_lane_ring(0, built_f * 1.03)
	check(is_equal_approx(r0.scale.x, 1.03) and planets._lane_rings[0] == r0,
		"three per cent bigger, the ring is scaled")
	check(absf(r0.sorting_offset - 1.03 * float(planets._lane_rvis[0]) * built_f) < 1.0e-3,
		"and sorted by the radius it has now: %+.4f" % r0.sorting_offset)
	planets._swarm_lane_ring(0, built_f * 2.0)
	var big: float = float(planets._lane_rvis[0]) * built_f * 2.0
	check(is_equal_approx(r0.scale.x, 1.0) and is_equal_approx(float(planets._ring_sun_f[0]), built_f * 2.0)
		and _same_extent(_extent(planets._swarm_mm.mesh, _stand.call(big), big), _ring_extent(r0, lb.y, big)),
		"twice the size, it is rebuilt round the bigger lane, a panel tall")
	planets._swarm_lane_ring(0, built_f)

	print("FAILS: ", fails)
	quit(1 if fails > 0 else 0)
