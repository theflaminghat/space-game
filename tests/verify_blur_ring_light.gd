extends SceneTree

## A planet's motion-blur ring is lit by the Sun, and only its near surface is seen.
##
## ── What was asked ──
##
## The blur rings should be dark where they face away from the Sun, and the player should see only
## the parts of a ring they have a line of sight to: facing the Sun with a ring in between, only
## its dark side — and the other way round.
##
## ── What it was ──
##
## The ring was an unlit tube drawn from both sides at 0.06 opacity each: the same flat tint all
## round, and from any angle the far wall of the tube showed through the near one. Edge-on, the
## far stretch of the ring showed through the near stretch as well.
##
## ── What is asserted ──
##
## Rendering can't be looked at headless, so this pins what makes it look right (checked by eye
## in windowed shots when it was made):
##   LIT. The ring's colour is lit, Lambert, by the Sun's lamps, which reach it: the blur ring
##   shader, in the swarm's shade, and giving no light of its own.  Its highlight is its surfaces'
##   own (roughness, metallic), carried in UV — a planet's tube as matte as the planet.
##   NORMALS OUT. Each vertex's normal points out of the tube, so the half facing the Sun is the
##   half whose normals point at it, and is the half the lamps light.
##   ONE SURFACE. Every triangle is wound with its front outward (Godot's fronts run clockwise:
##   the winding's cross product points into the surface), and both passes cull back faces.
##   NOTHING BEHIND A CLOSED RING, EVERY CROSSING OF THE REST. Ahead of the colour pass is a
##   depth-only pass — writes depth, adds no colour — at a lower priority than the colour pass, so
##   every ring's depth is down before any ring's colour; and it writes only where the ring is
##   closed (its coverage, ALPHA's start, is 1), while the colour pass writes none.  So a closed
##   ring hides what is behind it, and rings that let light through stack: each crossing takes its
##   own share, rather than the nearest hiding the rest.  No other material in the scene sorts at
##   or after it, so nothing else is hidden by it.
##   HOW MUCH. The ring hides what the planet takes up of its orbit, a few thousandths
##   (Planet.tube_coverage): the node's transparency, kept by the shader rather than overwritten.
##   ITS COLOUR. Every vertex is the planet's own colour, linear: its map's mean, or
##   PLANET_BLUR_COLORS' where that can't be read.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()


func _all_geometry(n: Node, out: Array) -> void:
	if n is GeometryInstance3D:
		out.append(n)
	for c: Node in n.get_children():
		_all_geometry(c, out)


func _materials_of(gi: GeometryInstance3D) -> Array:
	var mats: Array = []
	if gi.material_override != null:
		mats.append(gi.material_override)
	if gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
		var mesh: Mesh = (gi as MeshInstance3D).mesh
		for i in range(mesh.get_surface_count()):
			if (gi as MeshInstance3D).get_surface_override_material(i) != null:
				mats.append((gi as MeshInstance3D).get_surface_override_material(i))
			if mesh.surface_get_material(i) != null:
				mats.append(mesh.surface_get_material(i))
	var chained: Array = []
	for m: Material in mats:
		var cur: Material = m
		while cur != null:
			chained.append(cur)
			cur = cur.next_pass
	return chained


## The render_mode line of a shader's code.
func _render_mode(code: String) -> String:
	for line: String in code.split("\n"):
		if line.strip_edges().begins_with("render_mode"):
			return line
	return ""


func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var planets: Node3D = g.get_node("WorldRoot/Planets")
	var P: Script = load("res://planet.gd")
	var sun: Node3D = g._body_node("sun")
	var lamps: Array = []
	for c: Node in sun.get_children():
		if c is OmniLight3D:
			lamps.append(c)
	check(lamps.size() == 6, "the Sun's six lamps are there: %d" % lamps.size())

	var rings: Array = []
	for n: Node in planets.get_children():
		if str(n.name).ends_with("_blur_torus"):
			rings.append(n)
	check(rings.size() >= 8, "every planet has its ring: %d" % rings.size())

	for r: MeshInstance3D in rings:
		var nm: String = str(r.name)
		var mesh: ArrayMesh = r.mesh as ArrayMesh
		var depth: ShaderMaterial = mesh.surface_get_material(0) as ShaderMaterial
		var color: ShaderMaterial = depth.next_pass as ShaderMaterial if depth != null else null
		check(depth != null and color != null, "%s: a depth pass and a colour pass" % nm)
		if depth == null or color == null:
			continue

		# ── LIT ──
		var code: String = color.shader.code if color.shader != null else ""
		var mode: String = _render_mode(code)
		check(color.shader == P.BLUR_RING_SHADER, "%s: the blur ring shader" % nm)
		check(not mode.contains("unshaded"), "%s: lit, not unshaded" % nm)
		check(mode.contains("diffuse_lambert") and code.contains("ROUGHNESS = UV.x")
			and code.contains("METALLIC = UV.y"),
			"%s: plain diffuse, and the highlight its finish gives: %s" % [nm, mode])
		var uvs: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		var not_matte: int = 0
		for f: Vector2 in uvs:
			if not f.is_equal_approx(P.MATTE):
				not_matte += 1
		check(uvs.size() > 0 and not_matte == 0, "%s: as matte as the planet: %d of %d not" % [
			nm, not_matte, uvs.size()])
		check(not code.contains("EMISSION"), "%s: gives no light of its own" % nm)
		check(bool(color.get_shader_parameter("in_swarm_shade")), "%s: in the swarm's shade" % nm)
		for l: OmniLight3D in lamps:
			check((l.light_cull_mask & r.layers) != 0, "%s: in reach of %s" % [nm, str(l.name)])
			check(l.omni_range > 1000.0, "%s: the lamps reach the outermost orbit" % nm)

		# ── HOW MUCH ──
		var tube_r: float = maxf(r.get_parent().get_node(nm.trim_suffix("_blur_torus"))._body_visual_radius, 0.01)
		var verts0: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var orbit_r: float = 0.0
		for v: Vector3 in verts0:
			orbit_r += Vector2(v.x, v.z).length() / float(verts0.size())
		var cov: float = P.blur_coverage(r)
		check(absf(cov - P.tube_coverage(tube_r, orbit_r)) < 0.05 * cov + 1.0e-4 and cov < 0.02 and cov > 0.0,
			"%s: hides what the planet takes up of its orbit: %.4f, its radius %.3f on %.2f" % [
				nm, cov, tube_r, orbit_r])
		check(code.contains("ALPHA *=") and not code.contains("ALPHA = "),
			"%s: the shader keeps the node's transparency as its alpha" % nm)

		# ── ITS COLOUR ──
		var body: Node = r.get_parent().get_node(nm.trim_suffix("_blur_torus"))
		var want: Color = body._blur_color()
		var cols: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var off_colour: int = 0
		for c: Color in cols:
			# Vertex colours are stored 8-bit.
			if absf(c.r - want.r) > 1.5 / 255.0 or absf(c.g - want.g) > 1.5 / 255.0 \
					or absf(c.b - want.b) > 1.5 / 255.0:
				off_colour += 1
		check(cols.size() == verts0.size() and off_colour == 0,
			"%s: every vertex the planet's colour %s: %d of %d off" % [nm, str(want), off_colour, cols.size()])
		var smat := body.material_override as ShaderMaterial
		var tex: Variant = smat.get_shader_parameter("albedo_tex") if smat != null else null
		var from_map: bool = tex is Texture2D and P.texture_mean_color(tex, Color(-1, -1, -1)).r >= 0.0
		var expect: Color = P.surface_color(smat) if from_map else \
			(P.PLANET_BLUR_COLORS.get(String(body.name).to_lower(), Color(0.7, 0.7, 0.75)) as Color).srgb_to_linear()
		check(want.is_equal_approx(expect),
			"%s: its map's mean, linear, or the colour on file (%s): %s vs %s" % [
				nm, "map" if from_map else "on file", str(want), str(expect)])

		# ── ONE SURFACE ──
		var dcode: String = depth.shader.code if depth.shader != null else ""
		var dmode: String = _render_mode(dcode)
		check(mode.contains("cull_back") and dmode.contains("cull_back"),
			"%s: both passes draw front faces only" % nm)

		# ── NOTHING BEHIND A CLOSED RING, EVERY CROSSING OF THE REST ──
		check(depth.shader == P.BLUR_DEPTH_SHADER and dmode.contains("depth_draw_always"),
			"%s: the first pass writes depth" % nm)
		check(dcode.contains("ALPHA = 0.0") and dmode.contains("blend_mix") and dmode.contains("unshaded"),
			"%s: and adds no colour" % nm)
		check(dcode.contains("if (ALPHA < 0.999)") and dcode.contains("discard"),
			"%s: and only where the ring is closed, its coverage being ALPHA's start" % nm)
		check(mode.contains("depth_draw_never"),
			"%s: the colour pass writes no depth, so a ring that lets light through hides no other: %s" % [nm, mode])
		check(depth.render_priority == P.BLUR_DEPTH_PRIORITY
			and color.render_priority == P.BLUR_DEPTH_PRIORITY + 1,
			"%s: every depth pass sorts before every colour pass: %d, %d" % [
				nm, depth.render_priority, color.render_priority])
		check(not mode.contains("depth_test_disabled"),
			"%s: the colour pass is depth-tested, so it lands on a closed ring and not behind one" % nm)

		# ── TWO HALVES, SORTED APART ──
		# Every ring round the Sun is at the Sun's distance, so they used to tie: the halves turned
		# out and turned in are sorted a radius nearer and a radius further.
		var far: MeshInstance3D = r.get_node_or_null(P.BLUR_FAR_NAME)
		check(far != null and far.mesh == r.mesh and far.material_override == r.material_override
			and is_equal_approx(far.transparency, r.transparency),
			"%s: a second draw of the same ring, as much of it" % nm)
		if far != null:
			check(is_equal_approx(float(r.get_instance_shader_parameter("blur_half")), 1.0)
				and is_equal_approx(float(far.get_instance_shader_parameter("blur_half")), -1.0),
				"%s: the faces turned out in one, the faces turned in in the other" % nm)
			check(absf(r.sorting_offset - orbit_r) < 0.02 * orbit_r
				and absf(far.sorting_offset + orbit_r) < 0.02 * orbit_r,
				"%s: the near half sorted its radius nearer, the far half its radius further: %+.3f, %+.3f on %.3f" % [
					nm, r.sorting_offset, far.sorting_offset, orbit_r])
		check(code.contains("blur_half.gdshaderinc") and code.contains("if (!in_blur_half())")
			and dcode.contains("blur_half.gdshaderinc") and dcode.contains("if (!in_blur_half())"),
			"%s: both passes draw only their half" % nm)

		# ── NORMALS OUT, and the winding with them ──
		var arrs: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL] if arrs[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		# An indexed ring, laid out as one triangle per three corners like an unindexed one.
		if arrs[Mesh.ARRAY_INDEX] != null and norms.size() == verts.size():
			var tv := PackedVector3Array()
			var tn := PackedVector3Array()
			for k: int in (arrs[Mesh.ARRAY_INDEX] as PackedInt32Array):
				tv.append(verts[k])
				tn.append(norms[k])
			verts = tv
			norms = tn
		check(norms.size() == verts.size() and verts.size() > 0,
			"%s: a normal for every vertex: %d of %d" % [nm, norms.size(), verts.size()])
		if norms.size() != verts.size():
			continue
		# Where "out" is comes from the geometry, not the normals under test: each cross-section of
		# the tube lies in the plane through the Sun's axis at one angle round it, so the vertices
		# sharing an angle are one ring, and their centroid is the orbit's point at its middle.
		var sun_local: Vector3 = r.to_local(sun.global_position)
		var seen: Dictionary = {}
		var sums: Dictionary = {}
		for v: Vector3 in verts:
			var vk: Vector3i = Vector3i((v * 1.0e4).round())
			if seen.has(vk):
				continue
			seen[vk] = true
			var az: int = roundi(atan2(v.x, v.z) * 1.0e4)
			var acc: Array = sums.get(az, [Vector3.ZERO, 0])
			sums[az] = [(acc[0] as Vector3) + v, int(acc[1]) + 1]
		var out_of: Callable = func(v: Vector3) -> Vector3:
			var acc: Array = sums[roundi(atan2(v.x, v.z) * 1.0e4)]
			return v - (acc[0] as Vector3) / float(acc[1])
		var bad_wind: int = 0
		var bad_out: int = 0
		var sunward_lit: int = 0
		var sunward: int = 0
		for t in range(0, verts.size(), 3):
			var a: Vector3 = verts[t]
			var b: Vector3 = verts[t + 1]
			var c: Vector3 = verts[t + 2]
			var o: Vector3 = out_of.call(a) + out_of.call(b) + out_of.call(c)
			if (b - a).cross(c - a).dot(o) >= 0.0:
				bad_wind += 1
		for i in range(verts.size()):
			var v: Vector3 = verts[i]
			var n: Vector3 = norms[i]
			var o: Vector3 = (out_of.call(v) as Vector3).normalized()
			if absf(n.length() - 1.0) > 0.01 or n.dot(o) < 0.99:
				bad_out += 1
				continue
			# The inner side: out of the tube, towards the Sun.
			var to_sun: Vector3 = (sun_local - v).normalized()
			if o.dot(to_sun) > 0.5:
				sunward += 1
				if n.dot(to_sun) > 0.5:
					sunward_lit += 1
		check(bad_wind == 0, "%s: every triangle's front faces out: %d of %d wound in" % [
			nm, bad_wind, verts.size() / 3])
		check(bad_out == 0, "%s: every normal points out of the tube: %d wrong" % [nm, bad_out])
		check(sunward > 0 and sunward_lit == sunward,
			"%s: the inner side's normals face the Sun, so it is the side the lamps light: %d of %d"
				% [nm, sunward_lit, sunward])

	# ── NEAREST ONLY, for everything else ──
	# The depth the rings write is a wall to anything sorted after them; nothing else may be.
	var all: Array = []
	_all_geometry(g, all)
	var late: Array = []
	for gi: GeometryInstance3D in all:
		if str(gi.name).ends_with("_blur_torus") or (str(gi.name) == P.BLUR_FAR_NAME
				and str(gi.get_parent().name).ends_with("_blur_torus")):
			continue
		for m: Material in _materials_of(gi):
			if m.render_priority >= P.BLUR_DEPTH_PRIORITY:
				late.append(str(gi.get_path()))
	check(late.is_empty(), "nothing else sorts with or after the rings: %s" % str(late))

	print("FAILS: %d" % fails)
	quit()
