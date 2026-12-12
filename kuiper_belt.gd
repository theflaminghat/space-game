class_name KuiperBelt
extends AsteroidBelt

## The Kuiper belt: the main belt's kind of world (asteroid_belt.gd), out past Neptune.
##
## Played exactly as the main belt is — a world launches fly to, colonies settle and structures
## are built in, of the "belt" body type, with its rocks drawn round the Sun and its whole band a
## click target.  The hub is QUAOAR, on its real orbit (PlanetData.PLANETS["kuiper_belt"]): one of
## the belt's largest bodies, and on a nearly circular orbit that keeps it inside the band.  As
## with Ceres, the hub is a place and not a drawn body.
##
## The belt is drawn CLEAR OF NEPTUNE.  The band starts at INNER_AU, past Neptune, its moons and
## its structures on the log scale, and no rock comes in past that edge: each one's eccentricity is
## capped where its perihelion would reach it (_sample_eccentricity).  Pluto would not have done
## as the hub: its perihelion, 29.7 AU, is inside Neptune's orbit, and its drawn orbit line
## crossed Neptune's.
##
## What differs is what is out there.  The band runs from INNER_AU to the "Kuiper cliff" at 50 AU,
## and its rocks are rolled as the belt's real populations rather than one smooth spread
## (Gladman et al. 2008 classification; Petit et al. 2011, OSSOS):
##
##   resonant   Neptune's mean-motion resonances HOLD bodies rather than clearing them, the
##              opposite of the main belt's Kirkwood gaps.  Plutinos crowd the 3:2 at 39.4 AU,
##              Pluto among them, and twotinos the 2:1 at 47.8 AU.  Real plutinos reach e ≈ 0.3;
##              drawn ones stop at about 0.08, where the perihelion meets the edge.  The 5:4 and
##              4:3 resonances, at 34.9 and 36.4 AU, are inside the edge and are left out.
##   classical  Between the two.  The COLD classicals are a thin, nearly circular disc from
##              42 to 47 AU, and uniformly very red.  The HOT ones spread from 40 to 48 AU on
##              orbits tilted up to 25° — most of the belt's thickness — in neutral greys and reds.
##
## Nothing sits at 40–42 AU on a cold orbit: the ν8 secular resonance has emptied it.

const BODY_ID: String = "kuiper_belt"
## Past Neptune to the cliff where the belt ends.  On the log scale Neptune's structures reach out
## to where 33.6 AU would be, and its outer moon to 34.9 AU; 36 AU leaves about a world unit clear.
const INNER_AU: float = 36.0
const OUTER_AU: float = 50.0
## The band covers about four times the main belt's area on the log scale, and its hot population
## spreads it far thicker; three times the main belt's rocks keeps it reading as a belt, at about
## a quarter of a millisecond a frame to move them.
const ROCK_COUNT: int = 480
## Lanes keep a little inside the band's edges, which are already clear of Neptune.
const LANE_MARGIN_AU: float = 1.0
## Quaoar at the main belt's convention: not drawn, but what craft park around.  A little larger
## than Ceres, as Quaoar is (555 km against 470).
const QUAOAR_SCALE: float = 0.17

## Population shares of the drawn rocks, in the order _sample_semi_major tries them.  The inner
## resonances' share, left out with them, has gone to the plutinos and the hot classicals.
const POP_SHARES: Array = [
	["plutino",   0.28],
	["cold",      0.35],
	["hot",       0.31],
	["twotino",   0.06],
]
## Mean-motion resonances with Neptune (AU) and the half-width bodies librate across.
const RES_3_2: float = 39.4
const RES_2_1: float = 47.8
const RES_HALF_WIDTH: float = 0.35

## Each rock's population, in rock order — filled as _sample_semi_major draws them, and read by
## the hooks that follow it for the same rock and by _asteroid_tint afterwards.
var _pops: PackedStringArray = PackedStringArray()
## The semi-major axis _sample_semi_major drew last, which caps the eccentricity drawn after it.
var _last_a: float = OUTER_AU


func _init() -> void:
	name = BODY_ID
	type = Planet.Type.ROCKY
	scale = Vector3.ONE * QUAOAR_SCALE
	body_id = BODY_ID
	inner_au = INNER_AU
	outer_au = OUTER_AU
	rock_count = ROCK_COUNT
	lane_margin_au = LANE_MARGIN_AU
	rock_seed = 0x6B5F1A3E
	# Out past a twotino's aphelion (48.2 × 1.25 AU ≈ 132 units) and a hot classical's 25° tilt.
	rocks_extent = Vector2(142.0, 60.0)


## Which population the next rock is in, and where in it.
func _sample_semi_major(rng: RandomNumberGenerator) -> float:
	var roll: float = rng.randf()
	var pop: String = str(POP_SHARES[POP_SHARES.size() - 1][0])
	var acc: float = 0.0
	for e: Array in POP_SHARES:
		acc += float(e[1])
		if roll < acc:
			pop = str(e[0])
			break
	_pops.append(pop)
	var jitter: float = rng.randf_range(-RES_HALF_WIDTH, RES_HALF_WIDTH)
	match pop:
		"plutino":
			_last_a = RES_3_2 + jitter
		"twotino":
			_last_a = RES_2_1 + jitter
		"cold":
			_last_a = rng.randf_range(42.4, 47.0)
		_:
			_last_a = rng.randf_range(40.0, 48.0)
	return _last_a


## The current rock's population (the last one _sample_semi_major drew).
func _pop() -> String:
	return _pops[_pops.size() - 1] if not _pops.is_empty() else "hot"


## Rolled as the population's, then held to what keeps the perihelion on or outside the band's
## inner edge: a(1 − e) ≥ INNER_AU.  The range is pulled in under that cap rather than the roll
## clamped to it, which would stack every capped rock on one ring at the edge.
func _sample_eccentricity(rng: RandomNumberGenerator) -> float:
	var cap: float = maxf(0.0, 1.0 - inner_au / _last_a)
	var lo: float = 0.02
	var hi: float = 0.18
	match _pop():
		"plutino", "twotino":
			lo = 0.08                               # resonance-protected: eccentric and safe
			hi = 0.32
		"cold":
			return minf(pow(rng.randf(), 1.5) * 0.08, cap)
	hi = minf(hi, cap)
	return rng.randf_range(minf(lo, hi * 0.5), hi)


func _sample_inclination(rng: RandomNumberGenerator) -> float:
	match _pop():
		"cold":
			return pow(rng.randf(), 1.5) * deg_to_rad(4.0)
		"hot":
			return pow(rng.randf(), 0.8) * deg_to_rad(25.0)
		_:
			return pow(rng.randf(), 1.2) * deg_to_rad(20.0)


## Bigger than the main belt's: these are seen from much further off, and the largest of them —
## Pluto, Eris, Haumea, Makemake — are dwarf planets.
func _sample_size(rng: RandomNumberGenerator) -> float:
	return lerpf(0.10, 0.48, pow(rng.randf(), 3.0))


## Kuiper belt colours (Tegler & Romanishin 2000; Fraser & Brown 2012): the cold classicals all
## very red from irradiated organics, the rest split between neutral grey and red, and a few
## bright with fresh water ice, as Haumea's family is.
func _asteroid_tint(rng: RandomNumberGenerator, i: int = -1) -> Color:
	var pop: String = _pops[i] if i >= 0 and i < _pops.size() else "hot"
	var roll: float = rng.randf()
	var base: Color
	if roll < 0.04:
		base = Color(0.80, 0.82, 0.86)       # fresh water ice
	elif pop == "cold" or roll < 0.45:
		base = Color(0.62, 0.40, 0.30)       # ultra-red
	else:
		base = Color(0.47, 0.45, 0.43)       # neutral grey
	var j: float = rng.randf_range(0.85, 1.15)
	return Color(clampf(base.r * j, 0.0, 1.0), clampf(base.g * j, 0.0, 1.0),
		clampf(base.b * j, 0.0, 1.0))
