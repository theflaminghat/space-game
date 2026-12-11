class_name KuiperBelt
extends AsteroidBelt

## The Kuiper belt: the main belt's kind of world (asteroid_belt.gd), out past Neptune.
##
## Played exactly as the main belt is — a world launches fly to, colonies settle and structures
## are built in, of the "belt" body type, with its rocks drawn round the Sun and its whole band a
## click target.  The hub is PLUTO, its largest member, on Pluto's real orbit
## (PlanetData.PLANETS["kuiper_belt"]): eccentric enough to dip inside Neptune's, which its orbit
## line shows.  As with Ceres, the hub is a place and not a drawn body.
##
## What differs is what is out there.  The band runs from Neptune's orbit at 30 AU to the "Kuiper
## cliff" at 50 AU, and its rocks are rolled as the belt's real populations rather than one
## smooth spread (Gladman et al. 2008 classification; Petit et al. 2011, OSSOS):
##
##   resonant   Neptune's mean-motion resonances HOLD bodies rather than clearing them, the
##              opposite of the main belt's Kirkwood gaps.  Plutinos crowd the 3:2 at 39.4 AU on
##              eccentric, tilted orbits — Pluto among them — twotinos the 2:1 at 47.8 AU, and a
##              few sit in the 5:4 and 4:3 inside them.
##   classical  Between the two.  The COLD classicals are a thin, nearly circular disc from
##              42 to 47 AU, and uniformly very red.  The HOT ones spread from 40 to 48 AU on
##              orbits tilted up to 25° — most of the belt's thickness — in neutral greys and reds.
##
## Nothing sits at 40–42 AU on a cold orbit: the ν8 secular resonance has emptied it.

const BODY_ID: String = "kuiper_belt"
## Neptune's orbit to the cliff where the belt ends.
const INNER_AU: float = 30.0
const OUTER_AU: float = 50.0
## The band covers about four times the main belt's area on the log scale, and its hot population
## spreads it far thicker; three times the main belt's rocks keeps it reading as a belt, at about
## a quarter of a millisecond a frame to move them.
const ROCK_COUNT: int = 480
## Lanes keep well inside the band: its inner edge is Neptune's orbit, and Neptune's own band of
## structures reaches to about 33 AU on the log scale, so the first lane sits past 34 AU.
const LANE_MARGIN_AU: float = 4.0
## Pluto at the main belt's convention: not drawn, but what craft park around.
const PLUTO_SCALE: float = 0.20

## Population shares of the drawn rocks, in the order _sample_semi_major tries them.
const POP_SHARES: Array = [
	["plutino",   0.25],
	["cold",      0.35],
	["hot",       0.27],
	["twotino",   0.06],
	["inner_res", 0.07],
]
## Mean-motion resonances with Neptune (AU) and the half-width bodies librate across.
const RES_3_2: float = 39.4
const RES_2_1: float = 47.8
const RES_INNER: Array = [34.9, 36.4]   # 5:4, 4:3
const RES_HALF_WIDTH: float = 0.35

## Each rock's population, in rock order — filled as _sample_semi_major draws them, and read by
## the hooks that follow it for the same rock and by _asteroid_tint afterwards.
var _pops: PackedStringArray = PackedStringArray()


func _init() -> void:
	name = BODY_ID
	type = Planet.Type.ROCKY
	scale = Vector3.ONE * PLUTO_SCALE
	body_id = BODY_ID
	inner_au = INNER_AU
	outer_au = OUTER_AU
	rock_count = ROCK_COUNT
	lane_margin_au = LANE_MARGIN_AU
	rock_seed = 0x6B5F1A3E
	# Out to a twotino's aphelion (47.8 × 1.35 AU ≈ 134 units) and a hot classical's 25° tilt.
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
			return RES_3_2 + jitter
		"twotino":
			return RES_2_1 + jitter
		"inner_res":
			return float(RES_INNER[rng.randi() % RES_INNER.size()]) + jitter
		"cold":
			return rng.randf_range(42.4, 47.0)
		_:
			return rng.randf_range(40.0, 48.0)


## The current rock's population (the last one _sample_semi_major drew).
func _pop() -> String:
	return _pops[_pops.size() - 1] if not _pops.is_empty() else "hot"


func _sample_eccentricity(rng: RandomNumberGenerator) -> float:
	match _pop():
		"plutino", "twotino", "inner_res":
			return rng.randf_range(0.08, 0.32)     # resonance-protected: eccentric and safe
		"cold":
			return pow(rng.randf(), 1.5) * 0.08
		_:
			return rng.randf_range(0.02, 0.18)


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
