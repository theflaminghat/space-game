class_name DysonSwarm
extends RefCounted

## The Dyson swarm's geometry, in the one place both of its users read it: Game, which caps and
## prices the swarm, and init_planets.gd, which draws it.  They used to keep a copy each, marked
## KEEP IN SYNC.  Static, with no state and nothing from the scene, so a test can name it.
##
## ── A Walker star ──
## PLANES circular rings round the star, every one of them through the same axis, and that axis
## lies in the ecliptic (the X axis).  They are spaced evenly through half a turn about it, so each
## is polar to the axis and together they wrap the star from every direction, crossing only at the
## axis's two ends.  Each ring holds PER_PLANE panels evenly spaced, and each ring's slots sit half a
## slot on from the ring beside it, the Walker phasing PLANES / 2.
##
## One ring is the ecliptic itself: the one that stands between the star and the planets.  It is
## filled last (plane_order).
##
## ── A panel's level is its size ──
## Each level of the Swarm Collector Array is BuildingData.LEVEL_OUTPUT_MULT times the area of the
## one below, and collects that much more light.  The top level is exactly as wide as its slot, so
## a ring of them is closed.  With PER_PLANE a little under twice PLANES, a closed ring is wider
## than the gap to the next ring even where that gap is widest, so a swarm of top-level panels is
## a closed shell: seen from the star exactly, with a sixth to spare for the rings being at
## different radii when it is seen from anywhere else.
##
## Every ring is at its own radius, so rings in different planes never meet where they cross.  The
## step between them is ten times a panel's thickness, and more than the most a flat top-level
## panel's corners rise off its ring.  Neighbouring rings are at most two steps apart
## (radius_rank), so seen from outside, a closed shell shows no gaps between one ring and the next
## from the parallax between them.

const BUILDING: String = "Swarm Collector Array"
const PLANES: int = 26
const PER_PLANE: int = 45
## The innermost ring is as close to the Sun as collectors can sit, inside Mercury's orbit.  The
## rest are 0.023 world units further out each: as tight as the panels allow, so the shell reads
## as one sphere rather than nested hoops of different sizes.
const INNER_AU: float = 0.10
const OUTER_AU: float = 0.12
## Must match Planet's log-radius map (r_vis = ln(a_AU + 1) · this).
const ORBIT_RADIUS_MULT: float = 32.0
const EARTH_ORBIT_DAYS: float = 365.25
## The Walker phasing: ring k's slots are turned k · PHASING / max_panels() of a lap.
const PHASING: int = 13

## Collector slots in the whole swarm.
static func max_panels() -> int:
	return PLANES * PER_PLANE

## Orbital radius (AU) of lane `lane`, lanes counted in the order they fill (0 first).
static func lane_au(lane: int) -> float:
	var rank: int = radius_rank(plane_order()[clampi(lane, 0, PLANES - 1)])
	return lerpf(INNER_AU, OUTER_AU, float(rank) / float(maxi(1, PLANES - 1)))

## Where ring `k` stands among the radii, 0 innermost.  The ring at right angles to the ecliptic,
## which fills first, is innermost; then out from it in tilt both ways, alternately, so rings that
## lie next to each other are never more than two steps apart, and the ecliptic ring, which fills
## last, is outermost.  Filling by radius instead would put next-door rings at opposite ends of the
## shell, and from outside the gap between them would show.
static func radius_rank(k: int) -> int:
	@warning_ignore("integer_division")
	var d: int = k - PLANES / 2
	if d > 0:
		return 2 * d
	return -2 * d - 1 if d < 0 else 0

## The same in world units, for today's Sun.
static func lane_rvis(lane: int) -> float:
	return log(lane_au(lane) + 1.0) * ORBIT_RADIUS_MULT

## Mean motion (rad per game-day) of lane `lane`.
static func lane_motion(lane: int) -> float:
	return TAU / (EARTH_ORBIT_DAYS * pow(lane_au(lane), 1.5))

## The lane `index` (lane-major, as slots are handed out) sits in.
static func lane_of_index(index: int) -> int:
	@warning_ignore("integer_division")
	return clampi(index / PER_PLANE, 0, PLANES - 1)

## Which ring fills when, as ring numbers k (tilted k · 180° / PLANES from the ecliptic about the
## axis): entry `lane` is the ring that lane is.
##
## Spread first, then inward to the ecliptic.  Each next ring is the one furthest, in tilt, from
## every ring already placed and from the ecliptic; among equals, the one furthest from the
## ecliptic.  So the first ring stands at right angles to the planets' plane, the next two at 45°,
## then 22.5° and 67.5° either side, and then the rest close in on the ecliptic from both sides;
## the ecliptic ring, which shades the planets, is the last.
static var _order: PackedInt32Array = PackedInt32Array()
static func plane_order() -> PackedInt32Array:
	if _order.size() == PLANES:
		return _order
	_order = PackedInt32Array()
	var used: Array[int] = [0]        # the ecliptic, held back for last but already a neighbour
	while _order.size() < PLANES - 1:
		var best: int = -1
		var best_gap: int = -1
		var best_tilt: int = -1
		for k in range(1, PLANES):
			if used.has(k):
				continue
			var gap: int = PLANES
			for u: int in used:
				var d: int = absi(k - u)
				gap = mini(gap, mini(d, PLANES - d))
			var tilt: int = mini(k, PLANES - k)       # steps from the ecliptic
			if gap > best_gap or (gap == best_gap and tilt > best_tilt):
				best = k
				best_gap = gap
				best_tilt = tilt
		_order.append(best)
		used.append(best)
	_order.append(0)
	return _order

## The lane that is the ecliptic ring.
static func ecliptic_lane() -> int:
	return PLANES - 1

## Ring `k`'s tilt from the ecliptic, about the axis (rad).
static func plane_tilt(k: int) -> float:
	return PI * float(k) / float(PLANES)

## Lane `lane`'s frame: X is the axis every ring shares, the ring is in X and Z, and Y is its
## normal.  Right-handed, and the ecliptic ring goes round the way the planets do.
static func lane_basis(lane: int) -> Basis:
	var th: float = plane_tilt(plane_order()[clampi(lane, 0, PLANES - 1)])
	var u := Vector3.RIGHT
	var w := Vector3(0.0, sin(th), -cos(th))
	return Basis(u, w.cross(u), w)

## Slot `slot`'s phase on lane `lane` (rad), before the lane has turned at all.
static func slot_phase(lane: int, slot: int) -> float:
	var k: int = plane_order()[clampi(lane, 0, PLANES - 1)]
	return fposmod(TAU * float(slot) / float(PER_PLANE)
		+ TAU * float(PHASING * k) / float(max_panels()), TAU)

## How wide a top-level panel is on a ring of radius `rvis`: the side of the polygon of PER_PLANE
## flat panels that just closes round it.
static func closed_side(rvis: float) -> float:
	return 2.0 * rvis * tan(PI / float(PER_PLANE))

## How much of its band a ring whose panels are `fracs` of a slot across covers, on average: what
## its blur ring hides and what light it stops (SwarmShade).  Each panel takes its share of the
## ring's length, `frac` of a slot, over its own height, which is its share of the band's — `frac`
## over the widest's.  A full ring of top-level panels covers all of it.
static func lane_coverage(fracs: Array) -> float:
	var widest: float = 0.0
	var sum: float = 0.0
	for f: float in fracs:
		widest = maxf(widest, f)
		sum += f * f
	if widest <= 0.0:
		return 0.0
	return minf(1.0, sum / (widest * float(PER_PLANE)))

## The sine of the angle a ring's band spans either side of its plane, seen from the star, when its
## widest panel is `frac` of a slot across: half the panel over the ring's radius, at any radius.
static func band_sine(frac: float) -> float:
	var h: float = 0.5 * frac * closed_side(1.0)
	return h / sqrt(1.0 + h * h)

## How many levels the collector array has.
static var _top: int = 0
static func top_level() -> int:
	if _top <= 0:
		_top = maxi(1, BuildingData.tiers(BUILDING).size())
	return _top

## A level-`level` panel's area, and the light it collects, in level-I panels.  A launched Solar
## Satellite is level I.
static func level_area(level: int) -> float:
	return pow(BuildingData.LEVEL_OUTPUT_MULT, float(clampi(level, 1, top_level()) - 1))

## A level-`level` panel's width as a share of its slot.  1 at the top level: a closed ring.
static func side_fraction(level: int) -> float:
	return sqrt(level_area(level) / level_area(top_level()))

## The level of the panel in slot `index`, given how many panels there are of each level
## (`counts[0]` level I, and so on).  The biggest take the first slots: every lane is closed before
## the next begins to, and within a lane the bigger panels are spread round it by the order it
## fills in.  0 for an empty slot.
static func level_of_index(index: int, counts: PackedInt32Array) -> int:
	var seen: int = 0
	for lv in range(counts.size(), 0, -1):
		seen += counts[lv - 1]
		if index < seen:
			return lv
	return 0
