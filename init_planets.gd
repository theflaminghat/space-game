extends Node3D

## Procedural orbital decoration attached to WorldRoot/Planets — the node that
## parents every planet — so it shares the planets' orbit-centered local space and
## their log-scaled distance convention (r_vis = ln(a_AU + 1) · DysonSwarm.ORBIT_RADIUS_MULT).
##
## It creates the asteroid belt and the Kuiper belt (an AsteroidBelt and a KuiperBelt — selectable,
## buildable worlds with their own classes, see asteroid_belt.gd and kuiper_belt.gd) and draws the
## Dyson swarm: solar collectors hugging the Sun on the rings of a Walker star (DysonSwarm), one
## MultiMesh, advanced on Keplerian-rate orbits and mirroring Planet visibility/pause.  Each
## collector is one array the player has launched to the Sun or built there — so the swarm
## literally grows around the star, ring by ring, and closes as its arrays are levelled up.

# ── Dyson swarm ──────────────────────────────────────────────────────────────
## A shell of flat solar collectors close to the Sun, inside Mercury's orbit: the rings of a Walker
## star, all through one axis in the ecliptic, each at its own radius.  Where the rings are, which
## fills first and how big a panel of each level is are DysonSwarm's, which Game prices the swarm
## by too.  Collectors fill one ring completely before the next, the ecliptic ring last, and the
## biggest panels take the first slots, so as arrays are levelled up the rings close one by one.
const PANEL_W:    float = 0.30   # what the panel model is normalised to (game units)
const PANEL_THIN: float = 0.002  # the fallback box's thickness (the model brings its own)
## Each collector is this model: a square of solar tiles on a dark frame, a gold blanket behind.
## It faces the star along +X, so its outward axis is -X; merged and turned as the Blender lane
## models are (Planet._merge_model), and drawn in its own materials.
const PANEL_MODEL: String = "res://dyson_swarm_panel.glb"
const PANEL_MODEL_SPEC: Dictionary = {"up": Vector3.LEFT}

## Per-lane capacities and the cumulative start index of each lane (built in _build_swarm).
var _lane_cap:    PackedInt32Array = PackedInt32Array()
var _lane_start:  PackedInt32Array = PackedInt32Array()
## For each collector index, which evenly-spaced slot (0..cap) it occupies.  The fill order
## bisects the largest gap each step, so any number of deployed panels is spread as evenly
## as possible around the ring (and the full ring is perfectly uniform).
var _slot_seq:    PackedInt32Array = PackedInt32Array()
var _swarm_max:   int = 0                                 # total collector slots
const SWARM_POLL_SEC: float = 0.5   # how often to re-read the deployed-satellite count

# ── Dyson swarm state ──────────────────────────────────────────────────────────
var _swarm_mm:  MultiMesh = null
var _swarm_mmi: MultiMeshInstance3D = null
var _sw_lane:   PackedInt32Array   = PackedInt32Array()   # lane index per collector
var _sw_phase:  PackedFloat32Array = PackedFloat32Array() # FIXED base slot phase (rad)
var _lane_rvis:   PackedFloat32Array = PackedFloat32Array()  # visual radius per lane
var _lane_motion: PackedFloat32Array = PackedFloat32Array()  # mean motion (rad/day) per lane
## Shared accumulated rotation per lane.  Every collector in a lane orbits by this same
## angle on top of its fixed slot, so the ring stays perfectly evenly spaced no matter
## when each panel was revealed (advancing per-panel independently desynchronised them).
var _lane_angle:  PackedFloat32Array = PackedFloat32Array()
var _lane_basis:  Array[Basis] = []                          # the lane's ring, see DysonSwarm
var _panel_scale: float = 1.0   # takes the panel mesh to PANEL_W across (see _panel_mesh)
## The panel mesh's width along the ring, once at _panel_scale: what a panel's face is scaled from.
var _panel_face:  float = PANEL_W
## Each collector's width as a share of a closed ring's (DysonSwarm.side_fraction of its level), and
## the panels of each level the swarm was last drawn with.
var _sw_frac:     PackedFloat32Array = PackedFloat32Array()
var _sw_levels:   PackedInt32Array   = PackedInt32Array()
## Per lane: the share of a closed ring its widest panel is, which its blur ring is as tall as, and
## the share its ring was last built at.
var _lane_frac:   PackedFloat32Array = PackedFloat32Array()
var _ring_frac:   PackedFloat32Array = PackedFloat32Array()
## Per lane: whether its collectors are drawn one by one (1) or as its blur ring (0), how many
## identical panels its pattern repeats as for the wagon-wheel test (_lane_pattern_count), its ring
## once built, and the Sun's size it was built at.  See _sync_lanes.
var _lane_drawn:   PackedByteArray = PackedByteArray()
var _lane_pattern: PackedInt32Array = PackedInt32Array()
var _lane_rings:   Array = []
var _ring_sun_f:   PackedFloat32Array = PackedFloat32Array()
var _swarm_poll_accum: float = 0.0
## What the swarm's shade was last worked out for (_push_swarm_shade): the Sun's size and where the
## swarm's centre was.  A count or level change is announced by _refresh_swarm_count.
var _shade_sun_f: float = -1.0
var _shade_at: Vector3 = Vector3(INF, INF, INF)


func _ready() -> void:
	# The shade is a static, and outlives the run before this one.
	SwarmShade.clear()
	_build_sunlight()
	# The belts are worlds of their own; they sit alongside the planets under this node.
	add_child(AsteroidBelt.new())
	add_child(KuiperBelt.new())
	_build_swarm()
	SolarSystem.active_changed.connect(_sync_visibility)
	SolarSystem.paused_changed.connect(_sync_visibility)
	_sync_visibility()


## ── The sun lights the system from its SURFACE ────────────────────────────────
##
## One OmniLight3D at the sun's centre is a point source, and a point source lights exactly half
## of everything: a hard terminator at 90 degrees, identical whether you are at Neptune or
## hanging just outside the photosphere. That is wrong in the place this game spends its late
## hours — a Dyson collector sits at about 2.4 units from a sun whose own radius is 2.35, so the
## star fills most of its sky and should be lighting it from well past the horizon.
##
## Godot has no sphere area light for diffuse. OmniLight3D.light_size only widens the penumbra
## of SHADOWS, and shadows are off here (an omni shadow at this range is a system-sized cubemap).
## So the extent is built out of lights: six of them on the photosphere, on the octahedral axes,
## each carrying a sixth of the energy.
##
## What that buys, and it is the whole point: a surface far away sees all six from effectively
## one direction and is lit exactly as before, while a surface near the terminator sees only
## some of them and fades instead of cutting off. Close in, the wrap is dramatic — which is
## correct, because angular size is what matters and the sun's angular size is what changes.
const SUN_LIGHT_COUNT: int = 6

## Build the shell, sized from the sun's own mesh so the two cannot disagree.
func _build_sunlight() -> void:
	var sun: MeshInstance3D = get_node_or_null("sun") as MeshInstance3D
	if sun == null:
		return
	var sphere := sun.mesh as SphereMesh
	var radius: float = (sphere.radius if sphere != null else 0.5) * sun.scale.x

	# The scene's single central light is what this replaces. Taken as the template first, so
	# its range, attenuation and colour stay in one place — the scene file — rather than being
	# restated here.
	var template: OmniLight3D = null
	var world: Node = get_parent()
	if world != null:
		for n: Node in world.get_children():
			if n is OmniLight3D:
				template = n as OmniLight3D
				break
	if template == null:
		return

	# Octahedral axes: evenly spread, no preferred plane, and six is enough to close the gap at
	# the terminator without lighting the system six times over.
	var axes: Array[Vector3] = [
		Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK,
	]
	for a: Vector3 in axes:
		var l := OmniLight3D.new()
		l.light_energy = template.light_energy / float(SUN_LIGHT_COUNT)
		l.light_color = template.light_color
		# What this lamp gives under today's Sun; the star scales it by its own colour and output
		# (Planet._sync_sunlight).
		l.set_meta("base_energy", l.light_energy)
		l.set_meta("base_color", l.light_color)
		l.omni_range = template.omni_range
		l.omni_attenuation = template.omni_attenuation
		l.shadow_enabled = false
		# Children of the sun, so they are wherever it is.
		sun.add_child(l)
		# The sun's own scale is inherited, so the offset is in MESH units, not world ones.
		l.position = a * (radius / maxf(sun.scale.x, 0.0001))
	# The centre light has been replaced by the shell; leaving it would be a seventh source.
	template.queue_free()
	# The star last painted itself before the lamps existed, so give them its current light now.
	if sun.has_method("_update_sun_appearance"):
		sun.call("_update_sun_appearance", SolarSystem.current_year)


# ── Per-frame orbital motion ───────────────────────────────────────────────────

func _process(delta: float) -> void:
	# Re-read the panel count on a throttle (cheap, but not every frame) — and BEFORE the guards
	# below, so it happens whether or not anything is moving.  It used to sit after them, which
	# meant a paused game never re-read it: demolish an array with the clock stopped, which is
	# when anybody is in the build panel, and its panel stayed in the sky until time ran again.
	# Planet._update_infra already refreshes its lanes' counts this way, for the same reason.
	_swarm_poll_accum += delta
	var recounted: bool = false
	if _swarm_poll_accum >= SWARM_POLL_SEC:
		_swarm_poll_accum = 0.0
		recounted = _refresh_swarm_count()
	# Every frame, as a lane crosses its own limit when the speed moves between two rungs, which
	# announces nothing.
	var resmeared: bool = _sync_lanes()
	_sync_swarm_shade(recounted)

	if not SolarSystem.solar_system_active \
			or SolarSystem.ui_paused or SolarSystem.paused \
			or SolarSystem.seconds_per_day <= 0.0:
		# Nothing turns while stopped, but a panel that has just been revealed has never been
		# placed and would sit at the swarm's centre until it was, and a lane that has just
		# turned into its ring, or back, has to be taken off the screen or put on it.
		if recounted or resmeared:
			_update_swarm_transforms()
		return

	var delta_days: float = delta / SolarSystem.seconds_per_day

	# Advance the whole lane by one shared angle (not each visible panel separately, which
	# desynchronised panels revealed at different times and wrecked the even spacing).
	for lane in range(_lane_angle.size()):
		_lane_angle[lane] = fposmod(_lane_angle[lane] + _lane_motion[lane] * delta_days, TAU)
	_update_swarm_transforms()


# ── Visibility (mirrors Planet._sync_visibility) ───────────────────────────────

## Draw each lane of the swarm as its collectors or as its ring (_sync_lanes), when the speed
## crosses the system's cutoff or the clock stops or starts.
func _sync_visibility() -> void:
	if _swarm_mmi:
		# Make sure a freshly-paused (or just-loaded) swarm shows the right count
		# and is positioned, even though _process is suspended while paused.
		var recounted: bool = _refresh_swarm_count()
		_sync_lanes()
		_update_swarm_transforms()
		_sync_swarm_shade(recounted)


# ── The swarm's shade ─────────────────────────────────────────────────────────

## How much of its band lane `lane`'s collectors cover now (DysonSwarm.lane_coverage): what its
## blur ring hides of what is behind it, and what light it stops.  The same whether the lane is
## drawn as its collectors or as its ring: a closed ring is closed going round or standing still,
## and the panels of one that is not go round faster than its shade could be seen to move.
func _lane_coverage(lane: int) -> float:
	var start: int = _lane_start[lane]
	var n: int = clampi(_swarm_mm.visible_instance_count - start, 0, _lane_cap[lane])
	var fracs: Array = []
	for i in range(start, start + n):
		fracs.append(_sw_frac[i])
	return DysonSwarm.lane_coverage(fracs)

## Work the shade out again when the panels, the Sun's size or the swarm's place has changed.
func _sync_swarm_shade(recounted: bool) -> void:
	if _swarm_mm == null:
		return
	var sun_f: float = _sun_visual_mult()
	if recounted or sun_f != _shade_sun_f or global_position != _shade_at:
		_push_swarm_shade(sun_f)

## Give SwarmShade the swarm's rings as they are: each lane with a panel on it, its plane's normal
## and its coverage, its band's width and its radius, in world space about the swarm's centre.
func _push_swarm_shade(sun_f: float) -> void:
	_shade_sun_f = sun_f
	_shade_at = global_position
	var gb: Basis = global_transform.basis
	var gscale: float = gb.get_scale().x
	var rings := PackedVector4Array()
	var bands := PackedVector2Array()
	for lane in range(DysonSwarm.PLANES):
		var c: float = _lane_coverage(lane)
		if c <= 0.0:
			continue
		var n: Vector3 = (gb * _lane_basis[lane].y).normalized()
		rings.append(Vector4(n.x, n.y, n.z, c))
		bands.append(Vector2(DysonSwarm.band_sine(_lane_frac[lane]),
			_lane_rvis[lane] * sun_f * gscale))
	SwarmShade.set_rings(global_position, rings, bands)


## Draw each lane of collectors one by one, or as the ring they smear into once its orbit is too
## fast to follow (SolarSystem.orbit_followable).  True when a lane changed over.
##
## The swarm's lanes are the densest hardware in the system and go round fastest: eleven to
## twenty-one days, three to five seconds at the base rate, with up to sixty-five identical panels
## on one.  A full lane's panels are a fifteenth of a turn apart, and a frame carries them half of
## that by 2x — past which the eye pairs each panel with the one behind it, and the shell crawls
## backward, stands still or shivers while it is going round.  So a full lane gives way at 2x (the
## outermost at 5x), a lane only a few panels into its fill at 20x, and past that every lane is a
## ring.  Stopped, every lane is drawn.
##
## Past ORBIT_BLUR_ABOVE_MULT the whole swarm used to be hidden.  The Sun is drawn at every speed,
## and so are the rings round it now, the swarm's with its lanes'.
func _sync_lanes() -> bool:
	if _swarm_mm == null:
		return false
	var stopped: bool = SolarSystem.paused or SolarSystem.ui_paused
	var vis: int = _swarm_mm.visible_instance_count
	var sun_f: float = -1.0
	var changed: bool = false
	var any_drawn: bool = false
	for lane in range(DysonSwarm.PLANES):
		var n: int = clampi(vis - _lane_start[lane], 0, _lane_cap[lane])
		var drawn: bool = stopped or n <= 0 or SolarSystem.orbit_followable(
			TAU / maxf(_lane_motion[lane], 1.0e-12), _lane_pattern[lane])
		if drawn != (_lane_drawn[lane] == 1):
			_lane_drawn[lane] = 1 if drawn else 0
			changed = true
		any_drawn = any_drawn or (drawn and n > 0)
		var ring: MeshInstance3D = _lane_rings[lane]
		if not drawn:
			if sun_f < 0.0:
				sun_f = _sun_visual_mult()
			ring = _swarm_lane_ring(lane, sun_f)
		if ring != null:
			ring.visible = not drawn
	_swarm_mmi.visible = any_drawn
	return changed


## Lane `lane`'s blur ring, sized for a Sun drawn `sun_f` times its base size: the band its
## collectors sweep out (Planet.swept_profile) — a panel faces the star, a few thousandths thick and
## square, so a ring of them going round too fast to see is a flat band as tall as its widest
## panel, wrapped round the star like a hoop, not a tube.  In the collectors' own colours
## (Planet.swept_look): inside, what they turn to the star, their cells' blue on a dark frame, as
## glossy as the cells; outside, the gold of their blankets.  It hides as much of what is behind it
## as they cover of it (_lane_coverage), so a closed ring hides everything, and it is not in the
## swarm's shade, being what casts it.  Built the first time it is wanted and scaled with the star
## from there, uniformly about its centre, which widens the band with the radius as it widens the
## panels; rebuilt once that is five per cent out, as the Sun swells toward a red giant, or when its
## widest panel changes size.
func _swarm_lane_ring(lane: int, sun_f: float) -> MeshInstance3D:
	var ring: MeshInstance3D = _lane_rings[lane]
	if ring != null and absf(sun_f / _ring_sun_f[lane] - 1.0) <= 0.05 \
			and is_equal_approx(_ring_frac[lane], _lane_frac[lane]):
		ring.scale = Vector3.ONE * (sun_f / _ring_sun_f[lane])
		Planet.set_blur_coverage(ring, _lane_coverage(lane))
		Planet.sort_blur_ring(ring)
		return ring
	var lb: Basis = _lane_basis[lane]
	var rv: float = _lane_rvis[lane] * sun_f
	var pts := PackedVector3Array()
	for k in range(Planet.SATELLITE_RING_SEGS + 1):
		var th: float = TAU * float(k) / float(Planet.SATELLITE_RING_SEGS)
		pts.append(lb * Vector3(rv * cos(th), 0.0, rv * sin(th)))
	if ring == null:
		ring = MeshInstance3D.new()
		ring.name = "SwarmLaneBlur%d" % lane
		ring.material_override = Planet.blur_ring_material(false)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		_lane_rings[lane] = ring
	# A collector stood at the lane's start, in the lane's own frame: out along +X, the lane in XZ.
	var stand: Basis = _panel_basis(Vector3.RIGHT, Vector3.BACK,
		_lane_frac[lane] * DysonSwarm.closed_side(rv))
	var look: Dictionary = Planet.swept_look(_swarm_mm.mesh, stand, rv)
	ring.mesh = Planet.blur_sweep_mesh(pts, lb.y, look.get("loops", []), look)
	ring.scale = Vector3.ONE
	# Its two halves sorted apart, the faces turned out and the faces turned in, so the twenty-six
	# rings round the one centre are drawn back to front where they cross (Planet.pair_blur_ring).
	Planet.pair_blur_ring(ring, rv)
	Planet.set_blur_coverage(ring, _lane_coverage(lane))
	_ring_sun_f[lane] = sun_f
	_ring_frac[lane] = _lane_frac[lane]
	return ring


## How many identical panels lane `lane` repeats as with its first `n` slots filled, for the
## wagon-wheel test: its slot count over the narrowest gap between two of them, as that is where
## the eye first pairs a panel with its neighbour.  A full lane repeats at every slot; a part-filled
## one is spread as evenly as its fill order allows (_even_order), which leaves some gaps half the
## others.
func _lane_pattern_count(lane: int, n: int) -> int:
	if n <= 1:
		return 1
	var cap: int = _lane_cap[lane]
	var slots := PackedInt32Array()
	for f in range(n):
		slots.append(_slot_seq[_lane_start[lane] + f])
	slots.sort()
	var gap: int = cap - slots[n - 1] + slots[0]
	for k in range(1, n):
		gap = mini(gap, slots[k] - slots[k - 1])
	return ceili(float(cap) / float(maxi(gap, 1)))


# ── Dyson swarm ────────────────────────────────────────────────────────────────

func _build_swarm() -> void:
	# Per-lane geometry, all of it DysonSwarm's: radius, mean motion, the ring's plane, and the
	# same number of slots on every ring.
	_swarm_max = 0
	for lane in range(DysonSwarm.PLANES):
		_lane_rvis.append(DysonSwarm.lane_rvis(lane))
		_lane_motion.append(DysonSwarm.lane_motion(lane))
		_lane_angle.append(0.0)
		_lane_basis.append(DysonSwarm.lane_basis(lane))
		_lane_cap.append(DysonSwarm.PER_PLANE)
		_lane_drawn.append(1)
		_lane_pattern.append(1)
		_lane_rings.append(null)
		_ring_sun_f.append(1.0)
		_lane_frac.append(0.0)
		_ring_frac.append(-1.0)
		_lane_start.append(_swarm_max)
		_swarm_max += DysonSwarm.PER_PLANE

	# One shared panel mesh; a single MultiMesh → one draw call per material.
	var panel: Mesh = _panel_mesh()
	var pa: AABB = panel.get_aabb()
	_panel_scale = PANEL_W / maxf(maxf(pa.size.x, pa.size.z), 0.0001)
	_panel_face = maxf(pa.size.x * _panel_scale, 0.0001)

	_swarm_mm = MultiMesh.new()
	_swarm_mm.transform_format = MultiMesh.TRANSFORM_3D
	_swarm_mm.mesh = panel
	_swarm_mm.instance_count = _swarm_max
	_swarm_mm.visible_instance_count = 0   # nothing until collectors are deployed

	_swarm_mmi = MultiMeshInstance3D.new()
	_swarm_mmi.name = "DysonSwarm"
	_swarm_mmi.multimesh = _swarm_mm
	_swarm_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Size the culling box for the swarm at its LARGEST — the outer lane scaled by the Sun's
	# peak red-giant size (visual_mult ≈ 16) — so it never culls as the lanes grow.
	var ext: float = log(DysonSwarm.OUTER_AU + 1.0) * DysonSwarm.ORBIT_RADIUS_MULT * 16.0 + 4.0
	_swarm_mmi.custom_aabb = AABB(
		Vector3(-ext, -ext, -ext), Vector3(ext * 2.0, ext * 2.0, ext * 2.0))
	add_child(_swarm_mmi)

	# Slots laid out lane-major (lane 0's slots first, then lane 1's …).  Because
	# visible_instance_count reveals instances in index order, collectors fill one lane
	# completely before the next; within a lane the bisection order (_even_order) spreads
	# the fill so a partly-filled ring still looks evenly distributed, never bunched.
	_sw_lane.resize(_swarm_max)
	_sw_phase.resize(_swarm_max)
	_sw_frac.resize(_swarm_max)
	_slot_seq.resize(_swarm_max)
	var idx: int = 0
	for lane in range(DysonSwarm.PLANES):
		var cap: int = _lane_cap[lane]
		var order: PackedInt32Array = _even_order(cap)
		for fill in range(cap):
			_sw_lane[idx] = lane
			_slot_seq[idx] = order[fill]
			_sw_phase[idx] = _slot_phase(lane, fill)
			idx += 1

	_refresh_swarm_count()
	_update_swarm_transforms()

## A fill order over `n` evenly-spaced slots that keeps every prefix as uniform as
## possible: each new slot lands in the middle of the currently-largest gap.  So three
## panels sit ~120° apart, four ~90°, and so on — never clustered.
func _even_order(n: int) -> PackedInt32Array:
	var order := PackedInt32Array()
	if n <= 0:
		return order
	var used := PackedByteArray()
	used.resize(n)
	order.append(0)
	used[0] = 1
	var occ := [0]                       # occupied slots, kept sorted
	while order.size() < n:
		var m: int = occ.size()
		var best_gap: int = -1
		var best_mid: int = -1
		for j in range(m):
			var a: int = occ[j]
			var b: int = occ[(j + 1) % m] + (n if j + 1 == m else 0)
			var gap: int = b - a
			if gap > best_gap:
				@warning_ignore("integer_division")
				var mid: int = ((a + b) / 2) % n
				if used[mid] == 0:
					best_gap = gap
					best_mid = mid
		if best_mid < 0:                 # all midpoints taken — take any free slot
			for s in range(n):
				if used[s] == 0:
					best_mid = s
					break
		order.append(best_mid)
		used[best_mid] = 1
		occ.append(best_mid)
		occ.sort()
	return order

## Base orbital phase (rad) of the `fill`-th collector to enter `lane` — its assigned
## evenly-spaced slot, with the Walker phasing of its ring (DysonSwarm.slot_phase), so panels never
## overlap (one per TAU/cap arc) and any partial count is spread evenly around the ring.
func _slot_phase(lane: int, fill: int) -> float:
	return DysonSwarm.slot_phase(lane, _slot_seq[_lane_start[lane] + fill])

## World position of collector `index` at its base phase — the spot a rocket flies to
## before it transforms into a deployed panel.  Unrevealed slots hold this static
## position (they don't orbit until they become visible).
## `days` looks that many game-days ahead instead of at now.  A lane turns by a constant angle
## per game-day, so where a slot WILL be is one multiplication away - which is what a carrier
## needs to be aimed at the berth it will find rather than steered at the one it can see.  (The
## Sun's swelling is not predicted: over a flight it is nothing, and over the millennia where it
## is not, the lane radius is the least of what has changed.)
func swarm_slot_world_pos(index: int, days: float = 0.0) -> Vector3:
	if index < 0 or index >= _swarm_max:
		return global_position
	var lane: int = DysonSwarm.lane_of_index(index)
	var fill: int = index - _lane_start[lane]
	var rv: float = _lane_rvis[lane] * _sun_visual_mult()   # track the growing Sun
	var th: float = _slot_phase(lane, fill) + _lane_angle[lane] + _lane_motion[lane] * days
	return to_global(_lane_basis[lane] * Vector3(rv * cos(th), 0.0, rv * sin(th)))

## The collector mesh: PANEL_MODEL turned so +Y points away from the star (its tiles facing
## it) and lying across X and Z, or — if the model is missing or not yet imported — a flat
## blue box, so a fresh checkout still draws a swarm.
func _panel_mesh() -> Mesh:
	if ResourceLoader.exists(PANEL_MODEL):
		var packed := load(PANEL_MODEL) as PackedScene
		if packed != null:
			var root: Node = packed.instantiate()
			var mesh: Mesh = Planet._merge_model(root, PANEL_MODEL_SPEC)
			root.free()
			if mesh != null:
				return mesh
	push_warning("init_planets.gd: no swarm panel model (%s) — drawing boxes." % PANEL_MODEL)
	var box := BoxMesh.new()
	box.size = Vector3(PANEL_W, PANEL_THIN, PANEL_W)
	box.material = _make_panel_material()
	return box

## Reposition every visible collector at its current orbital phase, oriented so the
## panel faces the Sun (its tiles toward it, its thin axis radial).
func _update_swarm_transforms() -> void:
	if _swarm_mm == null:
		return
	# The whole swarm scales with the Sun: as it swells toward a red giant the lanes grow with
	# it, so the collectors keep orbiting OUTSIDE the photosphere instead of vanishing inside it.
	var sun_f: float = _sun_visual_mult()
	var vis: int = _swarm_mm.visible_instance_count
	for i in range(vis):
		var lane: int = _sw_lane[i]
		# A lane drawn as its ring holds its panels at nothing (_sync_lanes): one MultiMesh draws
		# every lane, so they are hidden one by one rather than by the node.
		if _lane_drawn[lane] == 0:
			_swarm_mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			continue
		_swarm_mm.set_instance_transform(i, _panel_transform(i, sun_f))

## Where collector `i` is now and how it stands, for a Sun drawn `sun_f` times its base size.  Its
## own function so a test can read it: a headless run keeps no MultiMesh transforms.
##
## Oriented so its width runs ALONG the ring (the orbit tangent) and its thin axis points at the
## Sun, and sized by its level: at the top level its along-track footprint is exactly its slot, so a
## full ring of them is closed.  Grown with the ring as the Sun swells, so a closed ring stays
## closed.
func _panel_transform(i: int, sun_f: float) -> Transform3D:
	var lane: int = _sw_lane[i]
	var rv: float = _lane_rvis[lane] * sun_f
	var th: float = _sw_phase[i] + _lane_angle[lane]   # fixed slot + shared lane rotation
	var lb: Basis = _lane_basis[lane]
	var radial:  Vector3 = lb * Vector3(cos(th), 0.0, sin(th))
	var tangent: Vector3 = lb * Vector3(-sin(th), 0.0, cos(th))
	return Transform3D(_panel_basis(radial, tangent, _sw_frac[i] * DysonSwarm.closed_side(rv)),
		radial * rv)

## How a collector stands where its lane's direction out from the star is `radial` and along the
## lane is `tangent`: width along the ring, thin axis at the star, its face `side` across.  Only the
## face is scaled to its level: the thickness stays the model's, a few thousandths, so the rings can
## sit close.  The lane's blur ring stands one the same way to find the band it sweeps out
## (_swarm_lane_ring).
##
## tangent x radial, so Basis(tangent, radial, across) is right-handed — see the note in
## Planet._update_infra.  Nothing visible changes here: a collector is a flat panel and mirroring
## one about its own plane gave the same quad in the same place — until the panel became a model
## with tiles on one face and a blanket on the other.
func _panel_basis(radial: Vector3, tangent: Vector3, side: float) -> Basis:
	var across: Vector3 = tangent.cross(radial).normalized()
	var face: float = _panel_scale * side / _panel_face
	return Basis(tangent * face, radial * _panel_scale, across * face)

## Current visual size multiple of the Sun (1.0 today, up to 16× at the red-giant tip), read
## exactly as the Sun's own appearance is (Planet._update_sun_appearance), so the swarm grows in
## lock-step with the star it orbits.
##
## By the STAR's age and mass, through StarModel — not the calendar year looked up in the stage
## table.  The table is keyed by stellar age, and a Sun lightened or held young by husbandry is
## younger than the calendar: read by the year, a Sun still drawn at 1× put the lanes past
## Jupiter, and the deployment craft flew out to them.
func _sun_visual_mult() -> float:
	var look: Dictionary = StarModel.appearance_at(
		SolarSystem.stellar_age(), SolarSystem.star_mass_msun)
	# Floor at 1.0 — the swarm grows with the swelling Sun but never contracts below the lanes
	# it was built at (so it doesn't collapse into an overlapping knot around the white dwarf).
	return maxf(1.0, float(look["visual_mult"]))

## Show one collector per panel in the swarm, launched or built, each at its level's size.  True
## when the count or any panel's level changed.
func _refresh_swarm_count() -> bool:
	if _swarm_mm == null:
		return false
	var levels: PackedInt32Array = _deployed_levels()
	var n: int = 0
	for k: int in levels:
		n += k
	n = clampi(n, 0, _swarm_max)
	if n == _swarm_mm.visible_instance_count and levels == _sw_levels:
		return false
	_sw_levels = levels
	_swarm_mm.visible_instance_count = n
	# The biggest panels take the first slots (DysonSwarm.level_of_index), so each lane's widest
	# panel is its first.
	for i in range(n):
		_sw_frac[i] = DysonSwarm.side_fraction(DysonSwarm.level_of_index(i, levels))
	for lane in range(DysonSwarm.PLANES):
		var start: int = _lane_start[lane]
		_lane_frac[lane] = _sw_frac[start] if start < n else 0.0
		_lane_pattern[lane] = _lane_pattern_count(lane,
			clampi(n - start, 0, _lane_cap[lane]))
	return true

## Total collector slots across all lanes (queried by Game for the swarm cap).
func get_swarm_max() -> int:
	return _swarm_max

## The swarm's panels by level, entry 0 level I (read from Game): Solar Satellites that have
## arrived at the Sun, which are level I, plus Swarm Collector Arrays built in solar orbit at
## whatever level they stand.  Game.swarm_panel_levels() is the one accessor that counts both; an
## older Game without it gives a count, all of it level I.
func _deployed_levels() -> PackedInt32Array:
	var game := get_tree().current_scene
	if game != null and game.has_method("swarm_panel_levels"):
		return game.swarm_panel_levels()
	var out := PackedInt32Array([0])
	if game != null:
		var n: Variant = game.get("solar_satellites_deployed")
		out[0] = int(n) if n != null else 0
	return out

## The fallback box's material.
func _make_panel_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.22, 0.42)        # dark blue photovoltaic
	mat.metallic     = 0.7
	mat.roughness    = 0.3
	# No emission: a collector is lit by the star it is collecting from, and its back is dark.
	mat.cull_mode    = BaseMaterial3D.CULL_DISABLED   # thin panels visible both sides
	return mat
