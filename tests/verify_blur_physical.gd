extends SceneTree

## Blur rings go by what is going round: its colours, how much of the orbit it covers, and the light
## it gets — and a closed ring of the Dyson swarm stops the star's light behind it.
##
## ── What was asked ──
##
## "For high speed blurs, rework them to actually go off luminosity, color, and coverage when
## rendering. For example a full dyson swarm ring should cast a complete shadow, and it should be
## mostly light blue on the inside."
##
## ── What it was ──
##
## Every ring was one hand-picked tint, greyed and darkened, at 0.30 opacity, whatever was on it: a
## lone moon hid as much as a closed ring of panels, and nothing cast any shade.
##
## ── What is asserted ──
##
##   COLOUR BY FACING. Planet.swept_look averages a model's own surface colours over the faces
##   turned toward the orbit's centre, away from it, and along the axis; its outward normals are
##   Godot's (checked against a BoxMesh's own).  The swarm panel is its cells' blue inside and its
##   blanket's dark outside, and a ring is built in those colours, vertex by vertex.
##   EXTENT. How long a thing is along the track: a box its length, a sphere a little under its
##   width, a panel its side.
##   COVERAGE. A round body hides its mean chord's share of its orbit; a lane its structures' share,
##   following their count; a swarm lane its panels' (DysonSwarm.lane_coverage), so a closed one
##   hides everything.  Held as the node's transparency.
##   THE SHADE. SwarmShade has every lane with panels on it, in world space.  Its transmission is 1
##   inside the swarm and with no swarm; behind a closed swarm, 0 in every direction; behind a lane
##   of level I panels, what gets past them; and in the ecliptic, at right angles to the swarm's
##   axis, only the ecliptic ring stands in the way — until it closes, and the shade is complete.
##   WHO IS IN IT. The planets, the moons, the gas giants' rings, the belts' rocks and the planets'
##   blur rings are kept in step with it; the swarm's own rings are not in it.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## A mesh of two square faces at `x`, a unit across in Y and Z: one turned toward -X in `inner`'s
## material, one toward +X in `outer`'s.
func _two_faces(inner: Color, outer: Color) -> ArrayMesh:
	var am := ArrayMesh.new()
	for side in [-1.0, 1.0]:
		var v := PackedVector3Array()
		var a := Vector3(0.0, -0.5, -0.5)
		var b := Vector3(0.0, 0.5, -0.5)
		var c := Vector3(0.0, 0.5, 0.5)
		var d := Vector3(0.0, -0.5, 0.5)
		# (c - a) x (b - a) points out of a front face (Godot's fronts run clockwise).
		if side < 0.0:
			v.append_array([a, b, c, a, c, d])     # out along -X
		else:
			v.append_array([a, c, b, a, d, c])     # out along +X
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var m := StandardMaterial3D.new()
		m.albedo_color = inner if side < 0.0 else outer
		am.surface_set_material(am.get_surface_count() - 1, m)
	return am

func _close(a: Color, b: Color, tol: float = 0.01) -> bool:
	return absf(a.r - b.r) < tol and absf(a.g - b.g) < tol and absf(a.b - b.b) < tol

func _lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

func _set_swarm(g: Node, planets: Node, n1: int, n3: int) -> void:
	g.solar_satellites_deployed = n1
	var sun: Array = []
	for i in range(n3):
		sun.append(g.SWARM_BUILDING + " III")
	g.planet_buildings["sun"] = sun
	g._prod_dirty = true
	planets._sync_visibility()

func _run() -> void:
	seed(20261213)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var P: Script = load("res://planet.gd")
	var planets: Node3D = g.get_node("WorldRoot/Planets")
	var S: int = DysonSwarm.PER_PLANE

	# ── COLOUR BY FACING ──
	# The winding read as Godot's: a BoxMesh's own normals agree with it, triangle by triangle.
	var box := BoxMesh.new()
	var arrs: Array = box.get_mesh_arrays()
	var bv: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
	var bn: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
	var bi: PackedInt32Array = arrs[Mesh.ARRAY_INDEX]
	var against: int = 0
	for t in range(0, bi.size(), 3):
		var cr: Vector3 = (bv[bi[t + 2]] - bv[bi[t]]).cross(bv[bi[t + 1]] - bv[bi[t]])
		if cr.dot(bn[bi[t]]) <= 0.0:
			against += 1
	check(against == 0, "(c - a) x (b - a) points out of every face of a BoxMesh: %d against" % against)
	var red := Color(0.9, 0.1, 0.1)
	var green := Color(0.1, 0.8, 0.2)
	var look2: Dictionary = P.swept_look(_two_faces(red, green), Basis.IDENTITY, 5.0)
	check(_close(look2.get("inner", Color.BLACK), red.srgb_to_linear())
		and _close(look2.get("outer", Color.BLACK), green.srgb_to_linear()),
		"the face toward the centre is the inside's colour and the one away the outside's, linear: %s / %s"
			% [str(look2.get("inner")), str(look2.get("outer"))])
	check(_close(look2.get("axial", Color.BLACK),
			(red.srgb_to_linear() + green.srgb_to_linear()) * 0.5),
		"with nothing facing along the axis, its colour is the whole thing's mean: %s" % str(look2.get("axial")))
	check(look2.get("inner_finish", Vector2.ZERO) == P.MATTE, "a material with nothing said, matte")

	# The swarm's panel: its cells inside, its blanket outside.
	var sw_mesh: Mesh = planets._swarm_mm.mesh
	var rv: float = planets._lane_rvis[0]
	var side: float = DysonSwarm.closed_side(rv)
	var stand: Basis = planets._panel_basis(Vector3.RIGHT, Vector3.BACK, side)
	var plook: Dictionary = P.swept_look(sw_mesh, stand, rv)
	var pin: Color = plook.get("inner", Color.BLACK)
	var pout: Color = plook.get("outer", Color.BLACK)
	print("  panel inside %s, outside %s, extent %.4f of a %.4f side" % [
		str(pin), str(pout), float(plook.get("extent", 0.0)), side])
	check(pin.b > pin.r and pin.b > pin.g, "the inside of a swarm ring is its cells' blue: %s" % str(pin))
	check(pout.r > pout.g and pout.g > pout.b, "the outside its gold back: %s" % str(pout))
	var fin_in: Vector2 = plook.get("inner_finish", Vector2(-1, -1))
	var fin_out: Vector2 = plook.get("outer_finish", Vector2(-1, -1))
	check(absf(fin_in.x - 0.3) < 0.03 and fin_in.y < 0.15,
		"the cells' finish, glossy and mostly not metal (a frame round them), so the ring catches the light as they do: %s" % str(fin_in))
	check(fin_out.y > 0.4, "the gold back's, metal: %s" % str(fin_out))

	# ── EXTENT ──
	var long_box := BoxMesh.new()
	long_box.size = Vector3(0.01, 0.2, 0.5)            # thin out, 0.2 tall, 0.5 along the track
	var e_box: float = float(P.swept_look(long_box, Basis.IDENTITY, 20.0).get("extent", 0.0))
	check(absf(e_box - 0.5) < 0.01, "a box is its length along the track: %.4f" % e_box)
	var ball := SphereMesh.new()
	ball.radius = 0.3
	ball.height = 0.6
	var e_ball: float = float(P.swept_look(ball, Basis.IDENTITY, 20.0).get("extent", 0.0))
	check(e_ball > 0.9 * PI * 0.3 / 2.0 and e_ball < 0.6, "a ball a little under its width: %.4f" % e_ball)
	check(absf(float(plook.get("extent", 0.0)) - side) < 0.05 * side,
		"a top-level panel its side: %.4f vs %.4f" % [float(plook.get("extent", 0.0)), side])

	# ── COVERAGE: the arithmetic ──
	check(is_equal_approx(P.tube_coverage(0.5, 20.0), 0.5 / 80.0), "a ball's ring: radius over 4 orbits")
	check(is_equal_approx(P.sweep_coverage(10, 0.2, 5.0), 2.0 / (TAU * 5.0)), "a lane's: count x extent over the orbit")
	check(P.sweep_coverage(1000, 1.0, 1.0) == 1.0, "and never past all of it")
	var s1: float = DysonSwarm.side_fraction(1)
	var full_top: Array = []
	var full_one: Array = []
	for i in range(S):
		full_top.append(1.0)
		full_one.append(s1)
	check(is_equal_approx(DysonSwarm.lane_coverage(full_top), 1.0), "a closed lane covers all its band")
	check(is_equal_approx(DysonSwarm.lane_coverage(full_one), s1),
		"a full lane of level I its panels' share: %.3f" % DysonSwarm.lane_coverage(full_one))
	check(DysonSwarm.lane_coverage([]) == 0.0, "an empty one nothing")
	var mixed: Array = [1.0, 1.0, s1, s1, s1]
	check(is_equal_approx(DysonSwarm.lane_coverage(mixed), (2.0 + 3.0 * s1 * s1) / float(S)),
		"a mixed one, each panel its share of the band's length over its share of its height")
	check(is_equal_approx(DysonSwarm.band_sine(1.0), sin(PI / float(S))),
		"a closed band spans half a slot either side: %.5f" % DysonSwarm.band_sine(1.0))

	# ── THE SHADE, with no swarm ──
	_set_swarm(g, planets, 0, 0)
	check(SwarmShade.ring_count() == 0, "no swarm, no rings: %d" % SwarmShade.ring_count())
	var earth: Node3D = planets.get_node("earth")
	check(SwarmShade.transmission(earth.global_position) == 1.0, "and all the light")

	# ── Level I, every lane ──
	_set_swarm(g, planets, DysonSwarm.max_panels(), 0)
	check(SwarmShade.ring_count() == DysonSwarm.PLANES, "every lane with panels is a ring: %d" % SwarmShade.ring_count())
	var u: Dictionary = SwarmShade.uniforms()
	var gb: Basis = planets.global_transform.basis
	var bad_ring: int = 0
	for k in range(SwarmShade.ring_count()):
		var r4: Vector4 = (u["swarm_ring"] as PackedVector4Array)[k]
		var b2: Vector2 = (u["swarm_band"] as PackedVector2Array)[k]
		var n: Vector3 = (gb * planets._lane_basis[k].y).normalized()
		if not Vector3(r4.x, r4.y, r4.z).is_equal_approx(n) or absf(r4.w - s1) > 1.0e-4 \
				or absf(b2.x - DysonSwarm.band_sine(s1)) > 1.0e-5 \
				or absf(b2.y - planets._lane_rvis[k] * planets._sun_visual_mult()) > 1.0e-4:
			bad_ring += 1
	check(bad_ring == 0, "each its lane's plane, coverage, band and radius: %d wrong" % bad_ring)
	check(u["swarm_center"] == planets.global_position, "about the swarm's centre")
	# A direction in the ecliptic at right angles to the swarm's axis is in the ecliptic ring alone.
	var axis: Vector3 = gb * Vector3.RIGHT
	var up: Vector3 = (gb * Vector3.UP).normalized()
	var across: Vector3 = axis.cross(up).normalized()
	var c0: Vector3 = planets.global_position
	var far: float = 40.0
	check(absf(SwarmShade.transmission(c0 + across * far) - (1.0 - s1)) < 1.0e-4,
		"at right angles to the axis, in the ecliptic: what gets past one lane of level I: %.4f"
			% SwarmShade.transmission(c0 + across * far))
	var inner_r: float = planets._lane_rvis[0] * planets._sun_visual_mult()
	for k in range(DysonSwarm.PLANES):
		inner_r = minf(inner_r, planets._lane_rvis[k] * planets._sun_visual_mult())
	check(SwarmShade.transmission(c0 + axis * (0.9 * inner_r)) == 1.0,
		"inside the swarm, nothing is in its shade")

	# ── Every lane closed but the ecliptic's ──
	_set_swarm(g, planets, S, S * (DysonSwarm.PLANES - 1))
	check(absf(SwarmShade.transmission(c0 + across * far) - (1.0 - s1)) < 1.0e-4,
		"the ecliptic ring still level I: the planets' light at right angles to the axis is what gets past it: %.4f"
			% SwarmShade.transmission(c0 + across * far))
	var near_axis: Vector3 = (axis * cos(0.15) + across * sin(0.15)).normalized()
	check(SwarmShade.transmission(c0 + near_axis * far) == 0.0,
		"near the axis, where every ring crosses, closed rings stop it: %.4f"
			% SwarmShade.transmission(c0 + near_axis * far))

	# ── All closed ──
	_set_swarm(g, planets, 0, DysonSwarm.max_panels())
	check(SwarmShade.transmission(c0 + across * far) == 0.0,
		"the ecliptic ring closed, its shade is complete: %.4f" % SwarmShade.transmission(c0 + across * far))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lit: int = 0
	for _i in range(4000):
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		if SwarmShade.transmission(c0 + d * 12.0) > 0.0:
			lit += 1
	check(lit == 0, "a closed swarm stops the light in every direction: %d of 4000 lit" % lit)
	var lit_planets: Array = []
	for nm: String in ["mercury", "venus", "earth", "mars", "jupiter", "saturn", "uranus", "neptune"]:
		if SwarmShade.transmission((planets.get_node(nm) as Node3D).global_position) > 0.0:
			lit_planets.append(nm)
	check(lit_planets.is_empty(), "and every planet is in its shade: %s lit" % str(lit_planets))

	# ── COVERAGE: the swarm's rings ──
	var sun_f: float = planets._sun_visual_mult()
	var ring0: MeshInstance3D = planets._swarm_lane_ring(0, sun_f)
	check(is_equal_approx(P.blur_coverage(ring0), 1.0), "a closed lane's ring hides everything: %.3f" % P.blur_coverage(ring0))
	var col0: ShaderMaterial = (ring0.material_override as StandardMaterial3D).next_pass as ShaderMaterial
	check(col0 != null and not bool(col0.get_shader_parameter("in_swarm_shade")),
		"and is not in the shade it casts")
	var rc: PackedColorArray = ring0.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var rn: PackedVector3Array = ring0.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var rvv: PackedVector3Array = ring0.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var top_look: Dictionary = P.swept_look(sw_mesh, planets._panel_basis(Vector3.RIGHT, Vector3.BACK,
		DysonSwarm.closed_side(planets._lane_rvis[0] * sun_f)), planets._lane_rvis[0] * sun_f)
	var ruv: PackedVector2Array = ring0.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var inward_ok: int = 0
	var inward: int = 0
	for i in range(rc.size()):
		if rn[i].dot(-rvv[i].normalized()) > 0.99:
			inward += 1
			if _close(rc[i], top_look["inner"], 1.5 / 255.0) \
					and ruv[i].is_equal_approx(top_look["inner_finish"]):   # vertex colours are 8-bit
				inward_ok += 1
	check(inward > 0 and inward_ok == inward,
		"its face toward the star is the panels' inside colour and finish: %d of %d" % [inward_ok, inward])
	_set_swarm(g, planets, DysonSwarm.max_panels(), 0)
	ring0 = planets._swarm_lane_ring(0, sun_f)
	check(absf(P.blur_coverage(ring0) - s1) < 0.005, "a lane of level I hides its share: %.3f" % P.blur_coverage(ring0))
	# A ring kept as it was (its panels' size unchanged) still follows its lane's count: twenty
	# panels fewer, taken from the lanes filled last.
	for k in range(DysonSwarm.PLANES):
		planets._swarm_lane_ring(k, sun_f)
	_set_swarm(g, planets, DysonSwarm.max_panels() - 20, 0)
	var off_count: int = 0
	var thinnest: float = 1.0
	for k in range(DysonSwarm.PLANES):
		var rk: MeshInstance3D = planets._swarm_lane_ring(k, sun_f)
		thinnest = minf(thinnest, P.blur_coverage(rk))
		if absf(P.blur_coverage(rk) - planets._lane_coverage(k)) > 1.0e-4:
			off_count += 1
	check(off_count == 0 and thinnest < s1 - 0.1,
		"each ring hides what its lane now holds: %d off, the thinnest %.3f" % [off_count, thinnest])

	# ── COVERAGE: a lane's ring follows its count ──
	if (earth._infra as Array).is_empty():
		earth._create_infra_lanes()
	var lane: Dictionary = earth._infra[0]
	var mm: MultiMesh = lane["mm"]
	mm.visible_instance_count = 6
	var lring: MeshInstance3D = earth._lane_blur_ring(lane)
	var ext: float = float(lane["blur_extent"])
	var lr: float = earth._lane_radius(lane)
	check(ext > 0.0 and absf(P.blur_coverage(lring) - P.sweep_coverage(6, ext, lr)) < 0.005,
		"a lane of 6 hides their share of its length: %.4f, extent %.4f on %.3f" % [P.blur_coverage(lring), ext, lr])
	mm.visible_instance_count = 30
	earth._sync_infra_visibility()
	check(absf(P.blur_coverage(lring) - P.sweep_coverage(30, ext, lr)) < 0.005,
		"and 30 theirs, as the lane fills: %.4f" % P.blur_coverage(lring))
	var lcol: PackedColorArray = lring.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	check(lcol.size() > 0, "in its model's own colours, vertex by vertex")

	# ── WHO IS IN IT ──
	var tracked: Array = []
	tracked.append(["earth's surface", earth.material_override])
	for m: Dictionary in earth._moons:
		tracked.append(["the moon " + str((m["node"] as Node).name),
			(m["node"] as MeshInstance3D).get_surface_override_material(0)])
	var saturn: Node = planets.get_node("saturn")
	if saturn._rings != null:
		tracked.append(["saturn's rings", (saturn._rings.mesh as ArrayMesh).surface_get_material(0)])
	tracked.append(["the planets' blur rings", (P.blur_ring_material(true) as StandardMaterial3D).next_pass])
	for b: Node in planets.get_children():
		if b.get_script() == load("res://asteroid_belt.gd") and not (b._multimeshes as Array).is_empty():
			for c: Node in b.find_children("*", "MultiMeshInstance3D", true, false):
				if c.material_override is ShaderMaterial \
						and (c.material_override as ShaderMaterial).shader.resource_path == "res://rock_surface.gdshader":
					tracked.append([str(b.name) + "'s rocks", c.material_override])
					break
	var out_of_step: Array = []
	for t: Array in tracked:
		var m := t[1] as ShaderMaterial
		var n_rings: Variant = m.get_shader_parameter("swarm_ring_count") if m != null else null
		if not (n_rings is int) or int(n_rings) != SwarmShade.ring_count():
			out_of_step.append(t[0])
	check(tracked.size() >= 5 and out_of_step.is_empty(),
		"kept in step with the shade (%d rings): %d tracked, out of step %s" % [
			SwarmShade.ring_count(), tracked.size(), str(out_of_step)])
	print("  tracked: %s" % str(tracked.map(func(t: Array) -> String: return str(t[0]))))

	print("FAILS: %d" % fails)
	quit()
