extends SceneTree
## The Sun's surface is drawn procedurally, moves over time, and moves faster as the game does.
##
## ── What was asked ──
##
## The Sun was one flat colour.  Now its photosphere is a shader (sun_surface.gdshader): convection
## cells, spots in the mid-latitude belts, the surface turning, and the limb darkening.  It moves at
## the game's own speed, is drawn as its average when that is too fast to follow, and comes back as
## a new surface when the fast forward ends.  The cells are flat plates with hard lanes, the disc
## brighter than the star's colour.  And the cells are one continuous pattern, worked out in 3D, with
## no seams where map projections met and no copy of the pattern swapped for another; cheap still.
##
## ── What is checked ──
##
## THE MATERIAL. The Sun draws with the shader, unshaded, its one map, for the spots, bound: 256
## square, mipmapped, made once and shared, seamless across its edges.  The cells read no map.
## THE CLOCK. The surface moves at the game's own speed and is still when paused either way.  A
## frame moves the phase by delta x speed over the loop and the material carries it; the phase
## wraps inside 0..1; running frames move it and paused ones do not.  A seamless loop needs every
## motion to make whole cycles per loop, which the shader's constants do, each cell centre at its
## own whole number.
## FAST FORWARD. The cells are drawn up to 20x; from 100x, where they would renew every 0.16 s, the
## surface is drawn as its average and held, working none of it out, in the cells' mean tone.
## When the fast forward ends, by slowing down or by pausing, it comes back sharp as a different
## surface; a paused frame is sharp at any speed.
## THE CELLS. Worked out from the sphere's own 3D position: a lattice of centres, each in its own
## lattice cell, the nearest two of the 27 around found.  The same cells, worked out here in
## GDScript the shader's way: plates with hard lanes a pixel's anti-aliasing wide, the lanes thin
## (8-25% of the surface), dark and oranger, measured along the surface so they are an even width;
## the blurred tone is their measured mean.  Continuous in time: a frame moves the cells' edges a
## hair, the loop's wrap not at all, and a few seconds reshape them.  Too small to see, a few pixels
## across, they fade to that mean and are not worked out.
## THE STAR. The colour is the model's, drawn brighter and clipped per channel, so today's Sun is
## whiter than its colour and the red giants stay red; a giant's cells are bigger than today's; a
## white dwarf is smooth and spotless, and a star coming back from one has its cells and spots back.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## The value of `const <name>` in the shader source, evaluated if it is a vec2 or vec3.
func _const(code: String, name: String) -> Variant:
	var re := RegEx.new()
	re.compile("const\\s+(?:float|vec2|vec3)\\s+" + name + "\\s*=\\s*([^;]+);")
	var m := re.search(code)
	if m == null:
		return null
	var expr := Expression.new()
	if expr.parse(m.get_string(1).replace("vec2", "Vector2").replace("vec3", "Vector3")) != OK:
		return null
	return expr.execute()

func _fr(x: float) -> float:
	return x - floor(x)

func _frv(v: Vector3) -> Vector3:
	return Vector3(_fr(v.x), _fr(v.y), _fr(v.z))

## The shader's hash33, centre and cell_edge, line for line, to measure the cells it draws.
func _hash33(p: Vector3) -> Vector3:
	p = _frv(p * Vector3(0.1031, 0.1030, 0.0973))
	p += Vector3.ONE * p.dot(Vector3(p.y, p.x, p.z) + Vector3.ONE * 33.33)
	return _frv((Vector3(p.x, p.x, p.y) + Vector3(p.y, p.x, p.x)) * Vector3(p.z, p.y, p.x))

var _cycles: float
var _jitter: float
var _orbit: float

func _centre(cell: Vector3, phase: float) -> Vector3:
	var h := _hash33(cell)
	var g := _frv(Vector3(h.y, h.z, h.x) * 7.31 + Vector3(h.z, h.x, h.y) * 3.17)
	var k: float = floor(_cycles * (0.75 + 0.75 * g.x))
	var turn := _frv(Vector3.ONE * k * phase + g)
	return Vector3.ONE * 0.5 + _jitter * (h - Vector3.ONE * 0.5) \
		+ _orbit * Vector3(sin(TAU * turn.x), sin(TAU * turn.y), sin(TAU * turn.z))

func _edge(p: Vector3, n: Vector3, phase: float) -> float:
	var c := p.floor()
	var f := p - c
	var d1 := 9.0
	var d2 := 9.0
	var r1 := Vector3.ONE
	var r2 := Vector3.ONE
	for z in range(-1, 2):
		for y in range(-1, 2):
			for x in range(-1, 2):
				var o := Vector3(x, y, z)
				var r := o + _centre(c + o, phase) - f
				var d := r.dot(r)
				if d < d1:
					d2 = d1; r2 = r1; d1 = d; r1 = r
				elif d < d2:
					d2 = d; r2 = r
	var l1 := sqrt(d1)
	var l2 := sqrt(d2)
	var grow := r1 / l1 - r2 / l2
	grow -= n * grow.dot(n)
	return (l2 - l1) / maxf(grow.length(), 1.0e-3)

func _whole(x: float) -> bool:
	return absf(x - roundf(x)) < 1.0e-4

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var P = load("res://planet.gd")
	var SM = load("res://star_model.gd")
	var sun = g.get_node("WorldRoot/Planets/sun")

	# ── The material ──
	var mat: ShaderMaterial = sun.get_surface_override_material(0) as ShaderMaterial
	check(mat != null and mat == sun._sun_mat, "the Sun draws with its own shader material")
	if mat == null:
		print("FAILS: %d" % fails); quit(); return
	check(mat.shader == load("res://sun_surface.gdshader"), "the photosphere shader")
	var code: String = mat.shader.code
	check(code.contains("render_mode unshaded") and not code.contains("EMISSION"), "unshaded, with no emission")
	var spots: Texture2D = mat.get_shader_parameter("spot_tex")
	check(spots != null, "the spot map is bound")
	check(spots != null and spots == P.sun_spot_map(), "the one made once and shared")
	check(not code.contains("cell_tex") and not code.contains("flow_tex"), "and the cells read no map")
	for t: Texture2D in ([spots] if spots != null else []):
		var img: Image = t.get_image()
		check(img.get_size() == Vector2i(256, 256) and img.has_mipmaps(), "%s: 256 square and mipmapped" % t)
		# Seamless: a column at one edge matches the other edge about as well as two neighbouring
		# columns match, where a cut map differs by the whole range of the noise.
		var seam: float = 0.0
		var step: float = 0.0
		for y in range(img.get_height()):
			seam += absf(img.get_pixel(0, y).r - img.get_pixel(img.get_width() - 1, y).r)
			step += absf(img.get_pixel(100, y).r - img.get_pixel(101, y).r)
		check(seam <= step * 2.0 + 1.0, "%s: no seam at its edge: %.2f across it, %.2f between neighbours" % [t, seam, step])

	# ── The clock ──
	for m: float in [1.0, 2.0, 20.0, 1.0e9]:
		check(P.sun_churn_rate(m, false) == m, "at %sx the surface moves at %sx" % [m, m])
	check(P.sun_churn_rate(1.0e9, true) == 0.0, "and paused it is still")
	var sharp: Array = []
	var smooth: Array = []
	for tier: Dictionary in g.SPEED_TIERS:
		if P.sun_blurred(float(tier["mult"]), false):
			smooth.append(str(tier["label"]))
		else:
			sharp.append(str(tier["label"]))
		check(not P.sun_blurred(float(tier["mult"]), true), "paused at %s it is a sharp still" % tier["label"])
	check(sharp == ["1×", "2×", "5×", "20×"], "the cells are drawn up to 20x: %s" % str(sharp))
	check(smooth.size() == g.SPEED_TIERS.size() - 4 and smooth[0] == "100×",
		"and from 100x, where they would renew every 0.16 s, the average is: %s" % str(smooth))

	ss.paused = false
	ss.ui_paused = false
	ss.seconds_per_day = ss.TIMESCALE_BASE / 20.0       # 20x
	sun._advance_sun_surface(0.0)
	sun._sun_phase = 0.25
	sun._advance_sun_surface(2.0)
	var want: float = 0.25 + 2.0 * 20.0 / P.SUN_LOOP_SECONDS
	check(is_equal_approx(sun._sun_phase, want), "two seconds at 20x move it 40 s of the loop: %s vs %s" % [sun._sun_phase, want])
	check(is_equal_approx(float(mat.get_shader_parameter("phase")), sun._sun_phase), "and the material carries it")
	check(mat.get_shader_parameter("blurred") != true, "drawn in full at 20x")
	ss.paused = true
	sun._advance_sun_surface(2.0)
	check(is_equal_approx(sun._sun_phase, want), "paused, it does not move")
	ss.paused = false
	ss.ui_paused = true
	sun._advance_sun_surface(2.0)
	check(is_equal_approx(sun._sun_phase, want), "nor behind a menu")
	ss.ui_paused = false
	sun._sun_phase = 0.9999
	sun._advance_sun_surface(1.0)
	check(sun._sun_phase >= 0.0 and sun._sun_phase < 0.01, "it wraps inside the loop: %s" % sun._sun_phase)

	# Fast forward: drawn as its average and held; when it ends, a different surface.
	ss.seconds_per_day = ss.TIMESCALE_BASE / 1.0e7      # 10M x
	var held: float = sun._sun_phase
	sun._advance_sun_surface(1.0 / 60.0)
	check(mat.get_shader_parameter("blurred") == true, "at 10M x it is drawn as its average")
	sun._advance_sun_surface(5.0)
	check(sun._sun_phase == held, "and held, not spun: %s vs %s" % [sun._sun_phase, held])
	ss.seconds_per_day = ss.TIMESCALE_BASE / 5.0        # back down to 5x
	sun._advance_sun_surface(1.0 / 60.0)
	check(mat.get_shader_parameter("blurred") != true, "slowed down, it is drawn in full again")
	check(absf(sun._sun_phase - held) > 0.001 and is_equal_approx(float(mat.get_shader_parameter("phase")), sun._sun_phase),
		"as a different surface: %s after %s" % [sun._sun_phase, held])
	ss.seconds_per_day = ss.TIMESCALE_BASE / 1.0e9      # 1B x, then pause on it
	sun._advance_sun_surface(1.0 / 60.0)
	held = sun._sun_phase
	ss.paused = true
	sun._advance_sun_surface(1.0 / 60.0)
	check(mat.get_shader_parameter("blurred") != true and absf(sun._sun_phase - held) > 0.001,
		"pausing a fast forward ends it too: a sharp, new surface")
	var still: float = sun._sun_phase
	sun._advance_sun_surface(1.0)
	check(sun._sun_phase == still, "which then holds while paused")

	# ── The cells ──
	# One pattern, worked out from the sphere's own 3D position, so nothing is laid on and nothing
	# meets anything: a lattice of centres, each kept in its own lattice cell so the 27 around are
	# always enough, and nothing reset or swapped.
	var edge: Variant = _const(code, "LANE_EDGE")
	var lane: Variant = _const(code, "LANE")
	var cyc: Variant = _const(code, "CELL_CYCLES")
	var jit: Variant = _const(code, "JITTER")
	var orb: Variant = _const(code, "ORBIT")
	var fade: Variant = _const(code, "FADE")
	check(edge is float and lane is Vector3 and cyc is float and jit is float and orb is float and fade is Vector2,
		"the cells' constants are readable")
	if not (edge is float and lane is Vector3 and cyc is float and jit is float and orb is float and fade is Vector2):
		print("FAILS: %d" % fails); quit(); return
	_cycles = cyc
	_jitter = jit
	_orbit = orb
	check(code.contains("vec3 p = n * cell_scale;") and code.contains("cell_edge(p, n)"),
		"the cells are worked out in 3D from the surface's own position")
	# The GDScript cells below are measured as the shader draws them only while the shader still
	# says, line for line, what they say.
	for line: String in [
		"p = fract(p * vec3(0.1031, 0.1030, 0.0973));",
		"p += dot(p, p.yxz + 33.33);",
		"return fract((p.xxy + p.yxx) * p.zyx);",
		"vec3 h = hash33(cell);",
		"vec3 g = fract(h.yzx * 7.31 + h.zxy * 3.17);",
		"float k = floor(CELL_CYCLES * (0.75 + 0.75 * g.x));",
		"vec3 turn = fract(k * phase + g);",
		"return vec3(0.5) + JITTER * (h - 0.5) + ORBIT * sin(TAU * turn);",
		"for (int z = -1; z <= 1; z++) {",
		"for (int y = -1; y <= 1; y++) {",
		"for (int x = -1; x <= 1; x++) {",
		"vec3 r = o + centre(c + o) - f;",
		"vec3 grow = r1 / l1 - r2 / l2;",
		"grow -= n * dot(grow, n);",
		"return (l2 - l1) / max(length(grow), 1.0e-3);"]:
		check(code.contains(line), "the shader's cells are the ones measured here: %s" % line)
	check(float(jit) * 0.5 + float(orb) < 0.5, "and each centre stays in its own lattice cell: %s + %s" % [float(jit) * 0.5, orb])
	check(not code.contains("HANDOVER") and not code.contains("JUMP") and not code.contains("tri_plate"),
		"no copies handed over, no jumps, no projections of the cells to meet")
	# Plates with hard lanes, the lanes measured along the surface so they are an even width.
	check(code.contains("smoothstep(LANE_EDGE - aa, LANE_EDGE + aa, cell_edge(p, n))") and code.contains("float aa = max(px, 1.0e-4);"),
		"each cell ends in a hard edge, a pixel wide")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261210
	var dirs: Array = []
	for _i in range(3000):
		dirs.append(Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized())
	var scale: float = P.SUN_CELL_SCALE
	var lane_share := 0.0
	var mean := Vector3.ZERO
	for n: Vector3 in dirs:
		var in_lane: bool = _edge(n * scale, n, 0.3) < float(edge)
		lane_share += 1.0 if in_lane else 0.0
		mean += (lane as Vector3) if in_lane else Vector3.ONE
	lane_share /= dirs.size()
	mean /= dirs.size()
	check(lane_share > 0.08 and lane_share < 0.25, "the lanes are thin lines: %.0f%% of the surface" % (lane_share * 100.0))
	check((lane as Vector3).x < 0.7 and (lane as Vector3).z < (lane as Vector3).x,
		"and dark and oranger, so they read: %s" % str(lane))
	# Continuous in time: a frame at 1x moves the edges a hair, and the loop's wrap not at all; a
	# few seconds reshape them.
	var frame_flips := 0
	var flipped := 0
	var frame: float = 1.0 / 60.0 / P.SUN_LOOP_SECONDS
	var seconds4: float = 4.0 / P.SUN_LOOP_SECONDS
	for idx in range(600):
		var n: Vector3 = dirs[idx]
		var a: float = _edge(n * scale, n, 0.3)
		if (a < float(edge)) != (_edge(n * scale, n, 0.3 + frame) < float(edge)):
			frame_flips += 1
		if (a < float(edge)) != (_edge(n * scale, n, 0.3 + seconds4) < float(edge)):
			flipped += 1
	var frame_move := 0.0
	var wrap_move := 0.0
	for _i in range(2000):
		var cell := Vector3(rng.randi_range(-30, 30), rng.randi_range(-30, 30), rng.randi_range(-30, 30))
		frame_move = maxf(frame_move, (_centre(cell, 0.3 + frame) - _centre(cell, 0.3)).length())
		wrap_move = maxf(wrap_move, (_centre(cell, 1.0) - _centre(cell, 0.0)).length())
	check(frame_move < 0.005 and frame_flips <= 12,
		"a frame at 1x moves a centre a hair, %.4f lattice cells at most, and %d of 600 points change" % [frame_move, frame_flips])
	check(wrap_move < 1.0e-4, "and the loop's wrap, phase 1 against 0, not at all: %.6f" % wrap_move)
	check(flipped > 600 * 0.03, "while four seconds reshape them: %d of 600 points changed between cell and lane" % flipped)
	check(code.contains("float k = floor(CELL_CYCLES * (0.75 + 0.75 * g.x));") and _whole(float(cyc)),
		"each centre goes round its loop a whole number of times per loop")
	# Too small to see they fade to their mean and are not worked out at all.
	check(float(fade.x) > 0.05 and float(fade.x) < float(fade.y) and float(fade.y) < 0.5
		and code.contains("if (detail > 0.0)") and code.contains("vec3 cells = CELL_MEAN;"),
		"a cell a few pixels across fades to the mean, and then is not worked out: %s" % str(fade))

	# The average is what the cells blur into, so the disc keeps its brightness either way.
	var shader_mean: Variant = _const(code, "CELL_MEAN")
	check(shader_mean is Vector3 and ((shader_mean as Vector3) - mean).length() < 0.02,
		"its average tone is the cells' mean: %s vs %s" % [str(shader_mean), str(mean)])
	check(code.contains("if (blurred)") and code.contains("col *= surface("), "and blurred, none of it is worked out")

	# Frames: at 5x the surface moves; paused it does not.
	ss.paused = false
	ss.seconds_per_day = ss.TIMESCALE_BASE / 5.0
	for _i in range(3): await process_frame
	var before: float = sun._sun_phase
	for _i in range(10): await process_frame
	check(sun._sun_phase > before, "running frames move it: %s -> %s" % [before, sun._sun_phase])
	ss.paused = true
	for _i in range(2): await process_frame
	before = sun._sun_phase
	for _i in range(10): await process_frame
	check(sun._sun_phase == before, "paused frames do not")

	# Every motion makes whole cycles per loop, or the wrap above would show.
	var cycles: Variant = _const(code, "CELL_CYCLES")
	var turns: Variant = _const(code, "TURNS")
	var drift: Variant = _const(code, "SPOT_DRIFT")
	check(cycles != null and turns != null and drift != null, "the shader's motions are readable")
	if cycles != null and turns != null and drift != null:
		check(_whole(cycles) and _whole(turns) and _whole(drift), "whole cycles per loop: %s %s %s" % [cycles, turns, drift])
		check(float(cycles) == P.SUN_CELL_CYCLES, "and the cut-off counts the shader's cell cycles: %s vs %s" % [cycles, P.SUN_CELL_CYCLES])
		check(code.contains("vec2(3.0, 2.0) / 3.0 * SPOT_DRIFT * phase") and _whole(2.0 / 3.0 * drift),
			"the spots' drift too")

	# ── The star ──
	sun._update_sun_appearance(2026)
	var today: float = float(mat.get_shader_parameter("cell_scale"))
	check(is_equal_approx(today, P.SUN_CELL_SCALE), "today's cells: %s" % today)
	check(float(mat.get_shader_parameter("cell_contrast")) == 1.0 and float(mat.get_shader_parameter("spot_amount")) == 1.0,
		"today's Sun shows its cells and spots")
	var giant: float = 7.5e9
	sun._update_sun_appearance(int(giant))
	var look: Dictionary = SM.appearance_at(ss.stellar_age(giant), ss.star_mass_msun)
	check((mat.get_shader_parameter("base_color") as Color).is_equal_approx(
		P.sun_disc_color(look["color"], float(look["emiss_mult"]))), "the colour is the model's")
	# Drawn brighter than its colour and clipped per channel: today's Sun goes white-hot, and the
	# red giants keep their red.
	var gain: Variant = _const(code, "GAIN")
	check(gain is float and float(gain) > 1.2 and float(gain) < 2.0 and code.contains("ALBEDO = min(col * GAIN, vec3(1.0));"),
		"the disc is drawn brighter than its colour: %s" % str(gain))
	if gain is float:
		var drawn := func(c: Color) -> Color:
			var l: Color = c.srgb_to_linear()
			return Color(minf(l.r * gain, 1.0), minf(l.g * gain, 1.0), minf(l.b * gain, 1.0)).linear_to_srgb()
		var now: Color = P.sun_disc_color(SM.SUN_STAGES[0][1], float(SM.SUN_STAGES[0][3]))
		var lit: Color = drawn.call(now)
		check(lit.g > now.g + 0.03 and lit.b > now.b + 0.08 and lit.s < now.s,
			"today's Sun is brighter and whiter than its colour: %s from %s" % [lit, now])
		for i: int in [5, 9]:
			var red: Color = SM.SUN_STAGES[i][1]
			var red_lit: Color = drawn.call(red)
			check(absf(red_lit.h - red.h) < 0.01 and red_lit.s > 0.9,
				"a red giant stays red: %s from %s" % [red_lit, red])
	var big: float = float(mat.get_shader_parameter("cell_scale"))
	check(big < today and big >= P.SUN_CELL_SCALE_MIN, "a giant's cells are bigger: scale %s vs %s" % [big, today])
	var y_wd: float = 8.3e9
	while not SM.is_white_dwarf(ss.stellar_age(y_wd), ss.star_mass_msun) and y_wd < 2.0e10:
		y_wd += 1.0e8
	check(SM.is_white_dwarf(ss.stellar_age(y_wd), ss.star_mass_msun), "the Sun ends as a white dwarf")
	sun._update_sun_appearance(int(y_wd))
	check(float(mat.get_shader_parameter("cell_contrast")) == P.SUN_DWARF_CELL_CONTRAST
		and float(mat.get_shader_parameter("spot_amount")) == 0.0, "the white dwarf is smooth and spotless")
	sun._update_sun_appearance(2026)
	check(float(mat.get_shader_parameter("cell_contrast")) == 1.0 and float(mat.get_shader_parameter("spot_amount")) == 1.0,
		"and a load back to today restores them")

	print("FAILS: %d" % fails)
	quit()
