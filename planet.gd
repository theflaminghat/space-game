class_name Planet
extends MeshInstance3D

enum Type { STAR, GAS_GIANT, ROCKY }

@export var type: Type = Type.ROCKY

## Semi-major axis in AU before _ready() transforms it into the log-scaled
## visual radius.  Used only as a fallback when no PlanetData entry exists.
@export var orbit_radius: float = 1.0

## Fallback initial orbit angle in radians (used when no PlanetData entry).
@export var orbit_offset: float = 0.0

## Fallback speed multiplier relative to Earth's period (used when no PlanetData entry).
@export var speed: float = 1.0

# ── Public state (read by satellite spawner and other systems) ─────────────────

var _orbit_line: MeshInstance3D = null
var _orbit_line_built: bool = false  # deferred until first _process tick
var _rings: MeshInstance3D = null    # planetary rings (gas giants only)
var _blur_torus: MeshInstance3D = null  # translucent motion-blur ring shown post-freeze
var _body_visual_radius: float = 0.0    # apparent radius (game units); sizes the blur tube

# ── Being taken apart ─────────────────────────────────────────────────────────
## The size this body is at full mass, so a partial disassembly has something to scale against.
var _intact_scale: Vector3 = Vector3.ONE
## Last pushed state, so a body that has not moved is not re-set every frame.
var _strip_remaining: float = 1.0
var _strip_look: Dictionary = {}
## The body's size against its intact size while it is being taken apart, 1 otherwise.  The node
## itself is scaled, which carries its moons, rings and orbital lanes with it as children, so they
## are given the inverse of this to stay the size and the distance they were (_hold_satellites).
var _shrink: float = 1.0

## Cosmetic moons orbiting this body in its local (scaled) frame, so they track and
## size with the planet automatically.  Each entry: { node, radius, speed, angle, incl }.
var _moons: Array = []

## How many moons each body shows, by lowercase name.  Roughly mirrors the major
## satellites of each world; bodies absent here (Mercury, Venus, the Sun) get none.
const MOON_COUNTS := {
	"earth": 1, "mars": 2, "jupiter": 4, "saturn": 4, "uranus": 3, "neptune": 2,
}

## Surface maps for moons that have one, by moon node name (see PlanetData.MOON_NAMES).  The rest
## are plain grey spheres.
const MOON_TEXTURES := {
	"earth_moon_0": preload("res://luna.svg"),     # Luna
	"mars_moon_0":  preload("res://phobos.svg"),   # Phobos
	"mars_moon_1":  preload("res://deimos.svg"),   # Deimos
	"jupiter_moon_0": preload("res://io.svg"),     # Io
	"jupiter_moon_1": preload("res://europa.svg"), # Europa
	"jupiter_moon_2": preload("res://ganymede.svg"), # Ganymede
	"jupiter_moon_3": preload("res://callisto.svg"), # Callisto
	"saturn_moon_0":  preload("res://titan.svg"),    # Titan
	"saturn_moon_1":  preload("res://rhea.svg"),     # Rhea
	"saturn_moon_2":  preload("res://iapetus.svg"),  # Iapetus
	"saturn_moon_3":  preload("res://dione.svg"),    # Dione
	"uranus_moon_0":  preload("res://titania.svg"),  # Titania
	"uranus_moon_1":  preload("res://oberon.svg"),   # Oberon
	"uranus_moon_2":  preload("res://miranda.svg"),  # Miranda
	"neptune_moon_0": preload("res://triton.svg"),   # Triton
	"neptune_moon_1": preload("res://proteus.svg"),  # Proteus
}

## Orbital infrastructure lanes.  Each buildable orbital structure gets its OWN ring around
## the planet (distinct radius = separate lane) and its own placeholder-textured mesh, so a
## planet's orbital build-out is visible the way the Dyson swarm is around the Sun.  One
## instance orbits per building of that type the player has raised there.
## Every orbital structure gets a lane, a stand-in shape and the shared placeholder texture, so
## anything the player puts in orbit is actually visible there — around a planet or around the
## Sun.  Lanes are spaced by the size of what flies in them (see INFRA_LANE_PITCH below); colour
## groups them by what they do (amber = heat, blue = power link, grey = storage, green = people).
##
## The band starts at 1.020 scale units, which around the SUN puts it OUTSIDE the Dyson swarm
## rather than through it: at the Sun's base scale of ~4.70 the innermost lane is 4.79 world
## units out, against the swarm's 3.05 .. 4.39 and Mercury's perihelion at 8.58.  It used to run
## 0.640 .. 1.700, i.e. 3.01 .. 7.99 — straight through the collector shell, with most of the
## infrastructure embedded in it.  tests/verify_infra_band.gd holds all three apart, and
## tests/verify_lane_clearance.gd holds every body's band clear of every other body's.
##
## Where the band ENDS is no longer one number: the lanes are a structure-and-a-third apart and
## the structures are capped in world size, so the Sun's twenty-one lanes close up into
## 1.020 .. 1.37 while Earth's spread over 1.020 .. 2.92.  The band is widest, in its own body's units, around
## the smallest bodies — which is what it costs to have hardware that is the same size wherever
## it is built and never standing inside its neighbours'.
##
## It used to start at 0.980, when the Shkadov Mirror had the innermost lane of the band; the
## mirror now stands at the photosphere instead and has no lane at all.
##
## "ground" marks the two that are NOT orbital on a world with a surface: a radiator field and a
## superconducting storage ring both stand on the ground of a rocky planet.  They still get a
## lane around a gas giant, where there is no ground to stand on and everything built is hanging
## in vacuum by definition.  The Matter Depot has no lane at all — silos and bunkers are not
## orbital infrastructure anywhere, and solar orbit stores its matter in Orbital Vaults.
## Where the band sits, how far apart its lanes are, and how big the things flying in them are —
## all three in the body's own scale units, which to_global multiplies by, so the whole band is
## the same shape around every body and around the star.
##
## ONE STRUCTURE PER GAP, and that is the point of these three numbers together. A lane's
## hardware is INFRA_SIZE_FRAC across and the next lane is INFRA_LANE_STEP further out, so a
## structure occupies three quarters of the space between its own lane and its neighbour's and
## no shell can reach another. It did not before: the structures were a FIXED world size
## whatever they orbited — 0.18 to 0.45 units, authored that way one model at a time — while the
## lanes were 0.04 scale units apart, which is 0.013 units around Mercury. Every lane's hardware
## stood inside its neighbours' on every body, nothing but the angle between the orbital planes
## kept any of it apart, and around Mercury (radius 0.161) a single orbital habitat was twice
## the width of the planet it orbited.
##
## The band ends at 1.590 rather than 1.780 because of the one pair of bodies in the system that
## has no room: the Sun's outermost lane stood at 8.367 world units and Mercury's own band
## reaches 0.573 inward from a perihelion of 8.578, so the two overlapped by 4% of the distance
## between them — the star's infrastructure flew through the planet's once an orbit. Moving the
## planets out does not fix that, because the Dyson swarm is placed in AU and moves with them,
## into the inner edge of the very band being made room for. See tests/verify_lane_clearance.gd.
const INFRA_BAND_INNER: float = 1.020
## A structure's LONGEST dimension: this much of the body's scale, and never more than
## INFRA_SIZE_MAX world units however big the body is. Every lane model is normalised to it —
## they were authored over a 2.5x spread — so one piece of orbital hardware is the size of the
## next, and all of them scale with whatever they are in orbit around.
##
## The CAP is what buys the inner system its room. Without it the Sun, at a scale of 4.70, takes
## a band 19 steps of its own size wide, and the only place that band can go is the gap between
## the Dyson swarm and Mercury. Capping the star's hardware rather than everyone's lets the
## fraction be three times what it could otherwise be: Earth's structures are 0.0485 world units
## across instead of 0.0156, and the Sun's are the same 0.06 as Jupiter's.
const INFRA_SIZE_FRAC:  float = 0.070
const INFRA_SIZE_MAX:   float = 0.060
## A lane is four thirds of a structure from the next, so the hardware fills three quarters of
## the space between its own shell and its neighbour's and the two can never meet.
const INFRA_LANE_PITCH: float = 4.0 / 3.0

## One structure's longest dimension in WORLD units, around a body of this scale.
static func infra_structure_size(body_scale: float) -> float:
	return minf(INFRA_SIZE_FRAC * body_scale, INFRA_SIZE_MAX)

## The gap between one lane and the next, in the body's scale units.
static func infra_lane_step(body_scale: float) -> float:
	return infra_structure_size(body_scale) * INFRA_LANE_PITCH / maxf(body_scale, 0.0001)

## Where lane `order` sits, in the body's scale units.
static func infra_lane_radius(order: int, body_scale: float) -> float:
	return INFRA_BAND_INNER + infra_lane_step(body_scale) * float(order)

## The outermost lane's hardware, in the body's scale units: what a moon has to clear.
static func infra_band_outer(body_scale: float) -> float:
	return infra_lane_radius(INFRA_LANES.size() - 1, body_scale) \
		+ 0.5 * infra_structure_size(body_scale) / maxf(body_scale, 0.0001)


## Golden angle (rad).  Stepping each successive lane's orbital plane by this spreads the planes
## evenly over the sphere however many lanes there are, with no two consecutive ones alike.
const INFRA_PLANE_ANGLE: float = 2.399963229728653

const INFRA_LANES := [
	{"type": "Orbital Laser",         "order": 3, "color": Color(1.00, 0.45, 0.40), "mesh": "laser"},
	{"type": "Space Telescope",       "order": 5, "color": Color(0.60, 0.85, 1.00), "mesh": "telescope"},
	{"type": "Thermal Radiator",      "order": 6, "color": Color(0.95, 0.75, 0.40),
		"mesh": "thermal", "ground": true},
	{"type": "Orbital Vault",         "order": 7, "color": Color(0.72, 0.74, 0.80), "mesh": "depot"},
	{"type": "Orbital Battery",       "order": 8, "color": Color(0.50, 0.95, 0.62), "mesh": "battery"},
	# Power link: receiving and transmitting apertures.
	{"type": "Microwave Uplink",      "order": 9, "color": Color(0.55, 0.80, 0.95),
		"mesh": "uplink", "texture": "res://models/orbital_uplink_albedo.png"},
	{"type": "Orbital Rectenna",      "order": 10, "color": Color(0.45, 0.75, 1.00),
		"mesh": "rectenna"},
	{"type": "Power Relay Satellite", "order": 11, "color": Color(0.70, 0.70, 1.00),
		"mesh": "relay", "texture": "res://models/orbital_relay_sat_albedo.png"},
	{"type": "Orbital Power Grid",    "order": 12, "color": Color(0.60, 0.72, 1.00),
		"mesh": "grid", "texture": "res://models/orbital_power_grid_albedo.png"},
	{"type": "Stellar Rectenna Grid", "order": 13, "color": Color(0.40, 0.68, 1.00),
		"mesh": "rect_grid", "texture": "res://models/orbital_rectenna_grid_albedo.png"},
	{"type": "Swarm Relay Network",   "order": 14, "color": Color(0.78, 0.68, 1.00),
		"mesh": "swarm_relay", "texture": "res://models/orbital_swarm_relay_albedo.png"},
	# Heat: the other half of any large power economy.
	{"type": "Orbital Radiator Array","order": 15, "color": Color(1.00, 0.70, 0.35),
		"mesh": "radiator", "texture": "res://models/orbital_radiator_array_albedo.png"},
	# Storage.
	{"type": "Superconducting Storage Ring", "order": 16, "color": Color(0.62, 0.90, 0.80),
		"mesh": "sc_ring", "ground": true,
		"texture": "res://models/orbital_storage_ring_albedo.png"},
	{"type": "Orbital Ring Store",    "order": 17, "color": Color(0.55, 0.85, 0.78),
		"mesh": "ring_store", "texture": "res://models/orbital_ring_store_albedo.png"},
	# People.
	{"type": "Orbital Habitat",       "order": 18, "color": Color(0.70, 0.95, 0.65), "mesh": "habitat"},
	# Thinking: the densest compute there is, flown where cooling is free.  Outermost, as the
	# newest lane: putting it anywhere else moves every lane outside it.
	{"type": "Orbital Compute Core",  "order": 19, "color": Color(0.45, 0.90, 0.90), "mesh": "compute_core"},
	# Industry and its stores, flown out to a build site that has no ground.
	{"type": "Orbital Construction Station", "order": 4, "color": Color(0.85, 0.88, 0.95),
		"mesh": "station", "texture": "res://models/orbital_construction_station_albedo.png"},
	# Stellar engineering: the lifters hang closest of anything here, because they have to.
	{"type": "Star Lifter",           "order": 1, "color": Color(1.00, 0.85, 0.45), "mesh": "lifter"},
	{"type": "Sunshade Constellation","order": 2, "color": Color(0.70, 0.78, 0.95),
		"mesh": "sunshade", "texture": "res://models/orbital_sunshade_albedo.png"},
	{"type": "Core Mixing Array",     "order": 0, "color": Color(0.95, 0.60, 0.95),
		"mesh": "core_mixer"},
	# The Shkadov Mirror has NO LANE.  There is one of it, it does not orbit, and it stands at
	# the photosphere rather than out in the band — see "The Shkadov mirror" below.
]
const INFRA_MAX_PER_LANE: int = 64   # cap per lane (MultiMesh instance budget)

## Shared magenta-free grey checkerboard placeholder texture (built once, tinted per lane).
static var _placeholder_tex: ImageTexture = null

## Per-lane runtime state: [{ mm, type, radius, phase, motion, incl }].
var _infra: Array = []
## The orbital structure type drawn highlighted, because the build panel has its card open; ""
## for none.  See highlight_infra().
var _infra_highlight: String = ""
var _infra_poll: float = 0.0
## Set once the star has had its orbital lanes created (it skips the planet build-out above).
var _star_infra_built: bool = false
## Whether the lanes are currently drawn — false past ORBIT_BLUR_ABOVE_MULT (100x) unless paused.
var _infra_visible: bool = true

## Per-gas-giant ring appearance.  Radii are multiples of the planet's own
## radius; tilt matches each body's real axial tilt (Uranus rings are nearly
## perpendicular to the ecliptic).  Alpha sets overall ring prominence.
## ── Stellar evolution (star only) ────────────────────────────────────────────
## Accurate solar evolutionary track.  Each entry:
##   [year, emission_color, scale_multiplier, emission_energy_mult]
##
## Scale × SUN_RADIUS_BASE_AU (0.00465 AU) = sun radius in AU at that year.
## Engulfment thresholds (orbital AU / 0.00465):
##   Mercury 0.387 AU → scale  83   Venus 0.723 AU → scale 156
##   Earth   1.000 AU → scale 215   Mars  1.524 AU → scale 328
##
## Key phases (all years relative to game year 2026 ≈ 0):
##   0 – 1 B yr   : stable main sequence (barely changes)
##   1 B – 5.4 B  : slow brightening; luminosity +30%, radius negligible
##   5.4 B        : hydrogen exhaustion — leaves main sequence (subgiant)
##   5.4 B – 7 B  : subgiant branch, swells to ~2× and cools slightly
##   7 B – 7.59 B : Red Giant Branch (RGB) ascent — rapid expansion
##                  Mercury engulfed ~7.40 B, Venus ~7.54 B, Earth ~7.59 B
##   7.59 B       : RGB tip / HELIUM FLASH — sun SHRINKS back to ~10× and turns
##                  blue-white (a dramatic visible reversal)
##   7.59 – 7.7 B : Core Helium Burning (CHeB / horizontal branch) ~100 M yr stable
##   7.7 – 8.0 B  : Early Asymptotic Giant Branch (AGB) expansion begins again
##   8.0 – 8.2 B  : AGB thermal pulses — peak radius ~1.8 AU (Mars engulfed ~8.12 B)
##   8.2 B        : Sun ejects outer envelope → planetary nebula + white dwarf
##                  All remaining solar-system colonies sterilised.
## The Sun's evolutionary track now lives with the rest of its physics, keyed by the star's own
## age rather than the calendar (see star_model.gd).  Aliased here because the swarm renderer and
## the encyclopedia read the table directly.
const SUN_STAGES: Array = StarModel.SUN_STAGES

## Base scale stored at scene-load so we can multiply cleanly.
var _sun_base_scale: Vector3 = Vector3.ONE
## The photosphere (sun_surface.gdshader): the star's colour, its cells and spots, animated.
var _sun_mat: ShaderMaterial = null
var _sun_last_year: int = -1   # throttle updates to once per year
## Where the surface animation is in its loop, 0 to 1 (the shader's `phase`).
var _sun_phase: float = 0.0
## Whether the surface is being drawn as its average because the game is too fast to follow it.
var _sun_blurred: bool = false
## Picks the fresh surface shown when a fast-forward ends.  Its own generator, so drawing the Sun
## never moves the global one anything else draws from.
var _sun_rng := RandomNumberGenerator.new()

const SUN_SHADER: Shader = preload("res://sun_surface.gdshader")
## Real seconds one loop of the surface animation takes at 1x.  Every motion in the shader makes a
## whole number of cycles per loop, so the phase wraps without a seam and never grows large enough
## to lose float precision on the GPU.
const SUN_LOOP_SECONDS: float = 4096.0
## Loops per animation loop of an average cell centre, the shader's CELL_CYCLES: the cells go
## through their changes every SUN_LOOP_SECONDS / this (16 s) at 1x, and that many times faster at
## any other speed.
const SUN_CELL_CYCLES: float = 256.0
## The quickest a cell may renew and still be followed.  Faster than this the surface is drawn as
## its average instead (sun_blurred): at 20x the cells renew every 0.8 s and are drawn, at 100x it
## would be every 0.16 s, which is flicker.
const SUN_MIN_RENEW_SECONDS: float = 0.5
## Lattice cells per unit of radius for today's Sun (the shader's cell_scale): about fifty cells
## across the disc.  A bigger star has bigger cells, by the square root of its size, so a red giant
## shows a handful of huge ones, as the real ones are seen to.
const SUN_CELL_SCALE: float = 20.0
const SUN_CELL_SCALE_MIN: float = 3.5
const SUN_CELL_SCALE_MAX: float = 50.0
## How strongly a white dwarf shows cells: it has no convecting surface to speak of.
const SUN_DWARF_CELL_CONTRAST: float = 0.15
## Side of the spot map, in texels.  Small: it repeats across the sphere, and is mipmapped.
const SUN_NOISE_SIZE: int = 256
## The spot map the shader reads, made once for the whole run (Planet.sun_spot_map).
static var _sun_spot_map: ImageTexture = null

## Each planet's colour, for its blur ring where its map cannot be read (_blur_color).
const PLANET_BLUR_COLORS: Dictionary = {
	"mercury": Color(0.62, 0.57, 0.50),
	"venus":   Color(0.92, 0.80, 0.55),
	"earth":   Color(0.32, 0.52, 0.92),
	"mars":    Color(0.82, 0.42, 0.26),
	"jupiter": Color(0.82, 0.71, 0.56),
	"saturn":  Color(0.86, 0.78, 0.60),
	"uranus":  Color(0.60, 0.85, 0.90),
	"neptune": Color(0.36, 0.50, 0.95),
	"asteroid_belt": Color(0.45, 0.42, 0.38),
}

const RING_SEGMENTS: int = 96
const RING_SHADER: Shader = preload("res://planet_ring.gdshader")
const RING_SPECS: Dictionary = {
	"jupiter": {"inner": 1.35, "outer": 1.80, "bands": 3, "tilt_deg":  3.1, "color": Color(0.78, 0.72, 0.62, 0.10)},
	"saturn":  {"inner": 1.28, "outer": 2.30, "bands": 8, "tilt_deg": 26.7, "color": Color(0.88, 0.80, 0.62, 0.55)},
	"uranus":  {"inner": 1.55, "outer": 2.00, "bands": 4, "tilt_deg": 97.8, "color": Color(0.58, 0.78, 0.80, 0.24)},
	"neptune": {"inner": 1.70, "outer": 2.20, "bands": 4, "tilt_deg": 28.3, "color": Color(0.52, 0.62, 0.84, 0.18)},
}

## Current ecliptic longitude in radians.  For Keplerian planets this equals
## (true anomaly ν) + (longitude of periapsis ω̄).
var orbit_angle: float = 0.0

## Log-scaled visual semi-major axis in game units = log(a_AU + 1) * orbit_radius_mult.
## Kept constant so the satellite spawner can use it for Hohmann transfer sizing.
var orbit_radius_mult: float = 32.0
var size_mult: float = 1.0

const EARTH_ORBIT_DAYS: float = 365.25

## Calendar year the orbital epoch (DAYS_J2000_TO_GAME_EPOCH → 1945-01-01) refers
## to.  Used to recompute true positions from a target year when motion is frozen.
const GAME_EPOCH_YEAR: int = 1945

# ── Keplerian state ────────────────────────────────────────────────────────────
var _use_kepler: bool = false

## True AU semi-major axis stored separately for Kepler calculations.
var _semi_major_axis_au: float = 0.0

## Orbital eccentricity e.
var _eccentricity: float = 0.0
## Pre-computed sqrt(1 ± e) factors used every frame in _update_kepler_position.
var _sqrt_1pe: float = 1.0   # sqrt(1 + e)
var _sqrt_1me: float = 1.0   # sqrt(1 - e)

## Longitude of periapsis ω̄ (radians) at the game epoch.
## orbit_angle = true_anomaly + _long_periapsis_rad
var _long_periapsis_rad: float = 0.0

## Current mean anomaly M (radians), advanced each frame by _mean_motion_rad_per_day.
var _mean_anomaly_rad: float = 0.0

## Mean anomaly at the game epoch (1945-01-01), kept so we can recompute the true
## position for any year when motion is frozen (above SolarSystem.ORBIT_BLUR_ABOVE_MULT).
var _mean_anomaly_epoch: float = 0.0

## Mean motion n = 2π / T  (radians per game-day).
var _mean_motion_rad_per_day: float = 0.0

# ──────────────────────────────────────────────────────────────────────────────

func _ready() -> void:
	SolarSystem.active_changed.connect(_sync_visibility)
	SolarSystem.paused_changed.connect(_sync_visibility)

	# Set up the star material BEFORE size is adjusted so we have a handle on it.
	if type == Type.STAR:
		# Unshaded and without emission: the disc is the colour sun_disc_color() gives, a little
		# over and clipped per channel, with darker lanes, spots and limb (sun_surface.gdshader).
		_sun_mat = ShaderMaterial.new()
		_sun_mat.shader = SUN_SHADER
		_sun_mat.set_shader_parameter("spot_tex", sun_spot_map())
		_sun_mat.set_shader_parameter("blurred", false)
		_sun_mat.set_shader_parameter("phase", _sun_phase)
		set_surface_override_material(0, _sun_mat)
		_sun_rng.randomize()
	else:
		_apply_surface_shader()

	var pname: String = name.to_lower()
	if PlanetData.PLANETS.has(pname):
		_init_from_planet_data(PlanetData.PLANETS[pname])
	else:
		# Fallback: simple circular orbit with speed multiplier.
		# The log transform is applied here for ALL non-Keplerian bodies including
		# the sun, so _sun_base_scale is captured afterwards to match.
		orbit_radius = log(orbit_radius + 1.0) * orbit_radius_mult
		size_mult = log(scale.x + 1.0)
		scale = Vector3(size_mult, size_mult, size_mult)
		orbit_angle = orbit_offset
		_update_position()

	# Apparent radius in the parent (orbit) space — sizes the motion-blur tube.
	# SphereMesh AABB is the unscaled diameter; half it and apply the node scale.
	if mesh != null:
		_body_visual_radius = mesh.get_aabb().size.x * 0.5 * scale.x
	# What the body is when nothing has been taken off it.  Captured after the log-scaling above
	# has settled, so set_disassembly has an untouched size to work back to — the same thing
	# _sun_base_scale is for the star.
	_intact_scale = scale

	# Capture the log-scaled base size, then apply the initial stellar appearance.
	if type == Type.STAR:
		_sun_base_scale = scale
		_update_sun_appearance(SolarSystem.current_year)

	# Orbit line is built on the first _process tick so that add_child() runs
	# after the full scene tree has settled (not during _ready() propagation).

	_sync_visibility()

func _init_from_planet_data(data: Dictionary) -> void:
	_semi_major_axis_au = float(data["semi_major_axis_au"])
	_eccentricity       = float(data["eccentricity"])
	_long_periapsis_rad = deg_to_rad(float(data["long_periapsis_deg"]))

	# ── Mean motion from Kepler's 3rd law: T = 365.25 × a^1.5 days ──────────
	var period_days: float = EARTH_ORBIT_DAYS * pow(_semi_major_axis_au, 1.5)
	_mean_motion_rad_per_day = TAU / period_days

	# ── Mean anomaly at game start (J2000.0 + DAYS_J2000_TO_GAME_EPOCH) ───────
	# M = L − ω̄  (mean longitude minus longitude of periapsis)
	# Propagate forward from J2000.0 using the secular mean-anomaly rate:
	#   dM/dt = dL/dt − dω̄/dt  (degrees per Julian century)
	var M0_deg: float = float(data["mean_longitude_deg"]) - float(data["long_periapsis_deg"])
	var dM_deg_per_cy: float = float(data["dmL_deg_per_cy"]) - float(data["dlong_peri_deg_per_cy"])
	var t_cy: float = PlanetData.DAYS_J2000_TO_GAME_EPOCH / 36525.0
	var M_start_deg: float = M0_deg + dM_deg_per_cy * t_cy

	_mean_anomaly_rad = deg_to_rad(fmod(M_start_deg, 360.0))
	if _mean_anomaly_rad < 0.0:
		_mean_anomaly_rad += TAU
	_mean_anomaly_epoch = _mean_anomaly_rad

	# ── Pre-compute constant sqrt factors used every frame in true-anomaly calc ──
	_sqrt_1pe = sqrt(1.0 + _eccentricity)
	_sqrt_1me = sqrt(1.0 - _eccentricity)

	# ── Log-scaled visual semi-major axis (constant, for satellite compat) ────
	orbit_radius = log(_semi_major_axis_au + 1.0) * orbit_radius_mult

	# ── Visual size (same log-scale as original code) ─────────────────────────
	size_mult = log(scale.x + 1.0)
	scale = Vector3(size_mult, size_mult, size_mult)

	_use_kepler = true
	_update_kepler_position()

## Surface shader that maps a texture without smearing the sphere mesh's poles (see
## planet_surface.gdshader).
const SURFACE_SHADER: Shader = preload("res://planet_surface.gdshader")

## Swap the body's StandardMaterial3D for the surface shader, carrying over its map and tint.
## The material in effect is the first of: material_override, the surface override, the mesh's
## own.
##
## A body with no map gets the shader too, on a single white texel, which times its colour is
## exactly the colour it had.  It has no map to smear, but the disassembly look lives on this
## shader: Uranus, the one plain-coloured planet, used to be left on its StandardMaterial3D and
## shrank as it was taken apart without ever stopping looking like itself.
func _apply_surface_shader() -> void:
	var src: Material = material_override
	# A body with no mesh (the belt's hub) has no surface to ask about, and nothing to shade.
	if src == null and get_surface_override_material_count() > 0:
		src = get_surface_override_material(0)
	if src == null and mesh != null and mesh.get_surface_count() > 0:
		src = mesh.surface_get_material(0)
	var base := src as StandardMaterial3D
	if base == null:
		return
	var tex: Texture2D = base.albedo_texture
	if tex == null:
		tex = _white_texel()
	var mat := ShaderMaterial.new()
	mat.shader = SURFACE_SHADER
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("albedo_color", base.albedo_color)
	SwarmShade.track(mat)
	material_override = mat


static var _white: ImageTexture = null

## One white texel, shared: the map for a body that has none.
static func _white_texel() -> ImageTexture:
	if _white == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white = ImageTexture.create_from_image(img)
	return _white


## Sample the orbit centreline as `segments`+1 points (closed: last == first).
## Kepler orbits trace their true ellipse; fallback bodies trace a circle.
## Shared by the orbit ribbon and the post-freeze motion-blur torus.
func _orbit_path_points(segments: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	pts.resize(segments + 1)
	if _use_kepler:
		for i in range(segments + 1):
			var nu := (float(i) / float(segments)) * TAU
			var r_au := _semi_major_axis_au \
				* (1.0 - _eccentricity * _eccentricity) \
				/ (1.0 + _eccentricity * cos(nu))
			var r_vis := log(r_au + 1.0) * orbit_radius_mult
			var angle := nu + _long_periapsis_rad
			pts[i] = Vector3(r_vis * sin(angle), 0.0, r_vis * cos(angle))
	else:
		for i in range(segments + 1):
			var angle := (float(i) / float(segments)) * TAU
			pts[i] = Vector3(orbit_radius * sin(angle), 0.0, orbit_radius * cos(angle))
	return pts

## The blur rings are drawn after every other translucent thing (orbit lines, the corona, lanes):
## first a pass that only writes depth, and only for closed rings, then the coloured pass, so
## nothing behind a closed ring is drawn and every crossing of the others is.
const BLUR_DEPTH_PRIORITY: int = 100

## Build a translucent tube swept along the orbit — the planet smeared into a ring
## once it is spinning round its orbit faster than the eye can follow (post-freeze).
##
## ── Lit like the planet it smears ──
##
## The tube carries outward normals and a lit material, so the Sun's lamps (init_planets'
## _build_sunlight) light the half facing the Sun and leave the half facing away black, as they
## do the planet's own night side — and it follows the star's colour and output with it.  It is
## the colour of the planet's own map (_blur_color), and in the Dyson swarm's shade as the planet is.
##
## ── As much of it as there is ──
##
## A planet takes up a sliver of its orbit: averaged over a lap, it hides what is behind the ring
## about as much as its mean chord is of the orbit's length (tube_coverage) — a few thousandths.
## So a planet's ring is faint, as a long exposure of one would be; what says where it goes round
## at speed is its orbit line.
##
## ── Only what the eye can reach ──
##
## The tube is drawn from outside only, its faces wound for that, so seen from beyond the orbit
## with the Sun behind it the near, night side is all there is to see, and from inside it the lit
## side.  Where one stretch of ring lies in front of another — this one's far side, or another
## planet's ring, seen nearly edge-on — both are drawn, far before near (pair_blur_ring).
func _create_blur_torus() -> void:
	const PATH_SEGS: int = 128
	var pts := _orbit_path_points(PATH_SEGS)
	# Tube cross-section diameter == planet diameter, so the smeared band is exactly
	# as thick as the body it represents.  tube_r is the cross-section *radius*,
	# which therefore equals the planet's visual radius.
	var tube_r: float = maxf(_body_visual_radius, 0.01)
	var r_max: float = 0.0
	for p: Vector3 in pts:
		r_max = maxf(r_max, Vector2(p.x, p.z).length())
	var r_mean: float = 0.0
	for i in range(PATH_SEGS):
		r_mean += Vector2(pts[i].x, pts[i].z).length() / float(PATH_SEGS)
	var tmesh: ArrayMesh = blur_tube_mesh(pts, Vector3.UP, tube_r, _blur_color())
	tmesh.surface_set_material(0, blur_ring_material())

	_blur_torus = MeshInstance3D.new()
	_blur_torus.mesh        = tmesh
	_blur_torus.name        = name + "_blur_torus"
	_blur_torus.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_blur_coverage(_blur_torus, tube_coverage(tube_r, r_mean))
	var ext: float = r_max + tube_r
	_blur_torus.custom_aabb = AABB(
		Vector3(-ext, -tube_r, -ext),
		Vector3(ext * 2.0, tube_r * 2.0, ext * 2.0))
	_blur_torus.visible = false
	get_parent().add_child(_blur_torus)
	pair_blur_ring(_blur_torus, r_mean)

## The colour this body's blur ring is, linear: its surface map's mean times its tint, or, where the
## map cannot be read (no renderer), PLANET_BLUR_COLORS'.
func _blur_color() -> Color:
	var mat := material_override as ShaderMaterial
	if mat != null:
		var tex: Variant = mat.get_shader_parameter("albedo_tex")
		if tex is Texture2D and texture_mean_color(tex, Color(-1, -1, -1)).r >= 0.0:
			return surface_color(mat)
	return (PLANET_BLUR_COLORS.get(name.to_lower(), Color(0.70, 0.70, 0.75)) as Color).srgb_to_linear()

## A blur ring's tube: `tube_r` round the closed path `pts` (its last point the first again), its
## cross-section spanning `normal` and the direction out from the centre, so it hugs the plane the
## orbit lies in.  What a round body — a planet, a moon — smears into: the circle blur_sweep_mesh
## sweeps round its orbit, `color` (linear) all round.  The planet's is the ecliptic case, `normal`
## straight up.
static func blur_tube_mesh(pts: PackedVector3Array, normal: Vector3, tube_r: float,
		color: Color = Color.WHITE) -> ArrayMesh:
	const RING_SEGS: int = 8
	var circle := PackedVector2Array()
	for j in range(RING_SEGS):
		var a: float = TAU * float(j) / float(RING_SEGS)
		circle.append(Vector2(cos(a), sin(a)) * tube_r)
	return blur_sweep_mesh(pts, normal, [circle], {"inner": color, "outer": color, "axial": color})

## How much of the ring a round body of radius `tube_r` going round an orbit of radius `orbit_r`
## covers: its mean chord, a quarter of its circumference, over the orbit's.
static func tube_coverage(tube_r: float, orbit_r: float) -> float:
	return clampf(0.25 * TAU * tube_r / (TAU * maxf(orbit_r, 1.0e-6)), 0.0, 1.0)

## How much of the ring `count` things whose swept_look "extent" is `extent` cover going round an
## orbit of radius `r`: their length along it over its own, spaced evenly so none overlaps another.
static func sweep_coverage(count: int, extent: float, r: float) -> float:
	return clampf(float(count) * extent / (TAU * maxf(r, 1.0e-6)), 0.0, 1.0)

## Let `ring` hide `coverage` of what lies behind it: the node's own transparency, so the shared
## material draws it opaque and the node lets the rest through.
static func set_blur_coverage(ring: GeometryInstance3D, coverage: float) -> void:
	ring.transparency = 1.0 - clampf(coverage, 0.0, 1.0)
	var far: GeometryInstance3D = ring.get_node_or_null(BLUR_FAR_NAME)
	if far != null:
		far.transparency = ring.transparency

## How much of what lies behind `ring` it hides.
static func blur_coverage(ring: GeometryInstance3D) -> float:
	return 1.0 - ring.transparency

## The second draw of a blur ring, a child of it: its faces turned in (pair_blur_ring).
const BLUR_FAR_NAME: String = "BlurFar"

## Draw `ring` as two halves sorted apart, so that rings round one centre are drawn back to front.
##
## Translucent things are drawn in order of distance, and a ring's distance is its centre's.  Every
## ring round the Sun — the swarm's twenty-six, the Sun's lanes', the planets' — was at exactly the
## same distance, so which was drawn first was arbitrary, and so was which one lay on top where two
## crossed: a closed ring was painted over the translucent ones passing in front of it, and as the
## camera moved the tie broke the other way and the crossings flickered between the two, like
## z-fighting.  A ring also drew its own far side over its near side for half of the way round.
##
## So `ring` draws only its faces turned out from the centre it goes round, sorted as if `radius`
## nearer than that centre, where its near side is, and a child draws the faces turned in, sorted as
## if `radius` further, where its far side is (blur_half.gdshaderinc).  Seen from outside rings
## nested round one centre, that is back to front: the far sides, outermost first, then the near
## sides, innermost first.  The same mesh and materials, so the halves share everything but the
## half.  `radius` in the ring's own units.  Called again whenever the ring's mesh is replaced, and
## sort_blur_ring whenever the ring is scaled.
static func pair_blur_ring(ring: MeshInstance3D, radius: float) -> void:
	var far: MeshInstance3D = ring.get_node_or_null(BLUR_FAR_NAME)
	if far == null:
		far = MeshInstance3D.new()
		far.name = BLUR_FAR_NAME
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.add_child(far)
	far.mesh = ring.mesh
	far.material_override = ring.material_override
	far.custom_aabb = ring.custom_aabb
	far.transparency = ring.transparency
	ring.set_instance_shader_parameter("blur_half", 1.0)
	far.set_instance_shader_parameter("blur_half", -1.0)
	ring.set_meta(&"blur_radius", radius)
	sort_blur_ring(ring)

## Sort `ring`'s two halves (pair_blur_ring) by its radius at the size it is drawn now: the offsets
## are in the world's units, the radius in its own.
static func sort_blur_ring(ring: MeshInstance3D) -> void:
	var s: float = ring.global_basis.get_scale().x if ring.is_inside_tree() else ring.scale.x
	var radius: float = float(ring.get_meta(&"blur_radius", 0.0))
	ring.sorting_offset = radius * s
	var far: MeshInstance3D = ring.get_node_or_null(BLUR_FAR_NAME)
	if far != null:
		far.sorting_offset = -radius * s

## A blur ring of any shape: each closed outline in `loops` swept along the closed path `pts` (its
## last point the first again).  An outline's points are (out from the centre, along `normal`)
## offsets from the path, running anticlockwise — out along the outer edge, back along the inner
## one — so the normals it is given point out of the shape, and every face is wound front-outward
## (see _create_blur_torus).  A corner sharper than 60 degrees keeps a normal for each side of it,
## so a flat face is lit flat to its edge; gentler ones are smoothed.
##
## Each vertex is the colour (swept_look's, linear) of the side of the thing facing its way: `look`'s
## "inner" where its normal points at the centre, "outer" where it points away, "axial" up and down
## the axis, blended by the squares of the normal's parts between.  White with no `look`.  Its UV is
## that side's finish the same way, (roughness, metallic) from `look`'s "inner_finish" and so on:
## rough and not metal, as a planet is, with none.
##
## INDEXED: each edge of an outline is a column of vertices down the path, worked out once and
## shared by the faces either side, and the winding is settled once per edge rather than once per
## triangle.  A ring is a few thousand faces, and a system built out turns dozens of lanes into
## rings on one frame.
static func blur_sweep_mesh(pts: PackedVector3Array, normal: Vector3, loops: Array,
		look: Dictionary = {}) -> ArrayMesh:
	var c_in: Color = look.get("inner", Color.WHITE)
	var c_out: Color = look.get("outer", Color.WHITE)
	var c_ax: Color = look.get("axial", Color.WHITE)
	var f_in: Vector2 = look.get("inner_finish", MATTE)
	var f_out: Vector2 = look.get("outer_finish", MATTE)
	var f_ax: Vector2 = look.get("axial_finish", MATTE)
	var up: Vector3 = normal.normalized()
	var np: int = pts.size()
	# Each path point's own direction out from the centre, in the orbit's plane.
	var outs := PackedVector3Array()
	outs.resize(np)
	for i in range(np):
		var o: Vector3 = pts[i] - up * pts[i].dot(up)
		outs[i] = o.normalized() if o.length_squared() > 1e-9 else up.cross(Vector3.FORWARD).normalized()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()
	var finish := PackedVector2Array()
	var index := PackedInt32Array()
	for loop: PackedVector2Array in loops:
		var n: int = loop.size()
		if n < 3 or np < 2:
			continue
		var en := PackedVector2Array()   # each edge's outward normal
		en.resize(n)
		for j in range(n):
			var d: Vector2 = (loop[(j + 1) % n] - loop[j]).normalized()
			en[j] = Vector2(d.y, -d.x)
		# Two columns an edge, its start and its end, each with the normal that end takes.
		var off := PackedVector2Array()
		var nrm := PackedVector2Array()
		for j in range(n):
			var prev: Vector2 = en[(j + n - 1) % n]
			var next: Vector2 = en[(j + 1) % n]
			off.append(loop[j])
			nrm.append((prev + en[j]).normalized() if prev.dot(en[j]) > 0.5 else en[j])
			off.append(loop[(j + 1) % n])
			nrm.append((en[j] + next).normalized() if en[j].dot(next) > 0.5 else en[j])
		var cols: int = 2 * n
		var col_of := PackedColorArray()
		var fin_of := PackedVector2Array()
		for c in range(cols):
			var w_out: float = maxf(nrm[c].x, 0.0) * maxf(nrm[c].x, 0.0)
			var w_in: float = maxf(-nrm[c].x, 0.0) * maxf(-nrm[c].x, 0.0)
			var w_ax: float = nrm[c].y * nrm[c].y
			var mix_c: Color = c_out * w_out + c_in * w_in + c_ax * w_ax
			col_of.append(Color(mix_c.r, mix_c.g, mix_c.b, 1.0))
			fin_of.append(f_out * w_out + f_in * w_in + f_ax * w_ax)
		var base: int = verts.size()
		verts.resize(base + np * cols)
		norms.resize(base + np * cols)
		colors.resize(base + np * cols)
		finish.resize(base + np * cols)
		for i in range(np):
			var p: Vector3 = pts[i]
			var s: Vector3 = outs[i]
			for c in range(cols):
				verts[base + i * cols + c] = p + off[c].x * s + off[c].y * up
				norms[base + i * cols + c] = nrm[c].x * s + nrm[c].y * up
				colors[base + i * cols + c] = col_of[c]
				finish[base + i * cols + c] = fin_of[c]
		for j in range(n):
			var c0: int = base + 2 * j
			var c1: int = c0 + 1
			# Wound so the front faces out: Godot's fronts run clockwise as seen from the front,
			# which makes the winding's cross product point INTO the surface, and the order the
			# sweep produces depends on which way the path runs, so it is checked rather than
			# assumed — on the first quad; every quad of the edge runs the same way.
			var a: Vector3 = verts[c0]
			var b: Vector3 = verts[c0 + cols]
			var c: Vector3 = verts[c1 + cols]
			var flip: bool = (b - a).cross(c - a).dot(norms[c0] + norms[c0 + cols] + norms[c1 + cols]) > 0.0
			for i in range(np - 1):
				var v00: int = c0 + i * cols
				var v01: int = c1 + i * cols
				var v10: int = v00 + cols
				var v11: int = v01 + cols
				if flip:
					index.append_array([v00, v11, v10, v00, v01, v11])
				else:
					index.append_array([v00, v10, v11, v00, v11, v01])
	var tmesh := ArrayMesh.new()
	if index.is_empty():
		return tmesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = finish
	arrays[Mesh.ARRAY_INDEX] = index
	tmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return tmesh

## A blur ring's finish, (roughness, metallic), where nothing gives it one: a planet's.
const MATTE := Vector2(1.0, 0.0)

## Lines across an object's height that swept_profile fills.
const SWEEP_ROWS: int = 24

## The outline `mesh` sweeps out going round an orbit of radius `r`: what a structure, or a Dyson
## panel, smears into once it is going round too fast to see.  A rigid thing turning about an axis
## fills the solid of revolution of its own shadow on a half-plane through that axis, so this is
## that shadow, as outlines for blur_sweep_mesh: points of (distance from the axis − r, height along
## it).
##
## `basis` stands the object at the start of an orbit that runs in XZ about +Y from +X, as its lane
## stands it there.  Every triangle is projected onto the half-plane, and each of SWEEP_ROWS + 1
## lines across its height filled from the nearest point any triangle reaches to the furthest.  A
## run of lines nothing reaches splits the outline in two, one per piece; a gap within a line is
## filled, as a blur would fill it.  A Dyson panel, square and a few thousandths thick, facing the
## star, comes out a flat band as tall as the panel and as thin; a radiator its fin, a dish its
## bowl.
static func swept_profile(mesh: Mesh, basis: Basis, r: float) -> Array:
	return _sweep(mesh, basis, r, null).get("loops", [])

## What `mesh` stood by `basis` at the start of an orbit of radius `r` (as swept_profile stands it)
## looks like smeared round that orbit, its materials `override` where that is given, as a lane's
## node gives them:
##   "inner", "outer", "axial": the colour of what it turns toward the orbit's centre, away from it,
##   and up or down the axis — each face's material's own (its albedo times its map's mean), linear,
##   averaged over the faces' area weighted by how squarely they face that way.  Faces that look
##   along the track are left out: nothing sees them once it is a ring.
##   "inner_finish", "outer_finish", "axial_finish": their (roughness, metallic) the same way, so a
##   ring of glossy panels catches the light as they do.
##   "extent": how long it is along the track, averaged over the outline it sweeps out — a panel
##   its side wherever it is, a fin its thickness — so that `count` of them going round cover
##   count * extent / (TAU * r) of the ring (sweep_coverage).
static func swept_look(mesh: Mesh, basis: Basis, r: float, override: Material = null) -> Dictionary:
	return _sweep(mesh, basis, r, override)

## swept_profile's outlines and swept_look's colours, by model, stance, radius and materials.
static var _profile_cache: Dictionary = {}

static func _sweep(mesh: Mesh, basis: Basis, r: float, override: Material) -> Dictionary:
	if mesh == null:
		return {}
	# A lane type flies the same model at the same size and radius round every body small enough
	# not to be capped (infra_structure_size), so most bodies' rings share an outline.
	var key: String = "%d|%s|%.5f|%d" % [mesh.get_instance_id(), str(basis), r,
		override.get_instance_id() if override != null else 0]
	if _profile_cache.has(key):
		return _profile_cache[key]
	var data: Dictionary = _swept_profile(mesh, basis, r, override)
	_profile_cache[key] = data
	return data

static func _swept_profile(mesh: Mesh, basis: Basis, r: float, override: Material) -> Dictionary:
	# Every surface's corners projected onto the half-plane, how far along the track each lies, and
	# its triangles as index triples.  The colours are summed on the way through.
	var projs: Array = []
	var tracks: Array = []
	var idxs: Array = []
	var hmin: float = INF
	var hmax: float = -INF
	var xmin: float = INF
	var xmax: float = -INF
	var wmin: float = INF
	var wmax: float = -INF
	var col_sum: Array = [Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]
	var col_w := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])   # inner, outer, axial, all
	var fin_sum: Array = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	for si in range(mesh.get_surface_count()):
		var arrs: Array = mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		var proj := PackedVector2Array()
		var track := PackedFloat32Array()
		var world := PackedVector3Array()
		proj.resize(verts.size())
		track.resize(verts.size())
		world.resize(verts.size())
		for i in range(verts.size()):
			var p: Vector3 = Vector3(r, 0.0, 0.0) + basis * verts[i]
			world[i] = p
			var q := Vector2(Vector2(p.x, p.z).length() - r, p.y)
			proj[i] = q
			# Along the track: the angle round the axis, as a length at the orbit's radius.
			track[i] = atan2(p.z, p.x) * r
			hmin = minf(hmin, q.y)
			hmax = maxf(hmax, q.y)
			xmin = minf(xmin, q.x)
			xmax = maxf(xmax, q.x)
			wmin = minf(wmin, track[i])
			wmax = maxf(wmax, track[i])
		var idx: PackedInt32Array = arrs[Mesh.ARRAY_INDEX] if arrs[Mesh.ARRAY_INDEX] != null \
			else PackedInt32Array(range(verts.size()))
		projs.append(proj)
		tracks.append(track)
		idxs.append(idx)
		var mat: Material = override if override != null else mesh.surface_get_material(si)
		var col: Color = surface_color(mat)
		var fin: Vector2 = surface_finish(mat)
		for t in range(0, idx.size() - 2, 3):
			var a: Vector3 = world[idx[t]]
			var b: Vector3 = world[idx[t + 1]]
			var c: Vector3 = world[idx[t + 2]]
			# Godot's fronts run clockwise, so (b - a) x (c - a) points into the surface.
			var cr: Vector3 = (c - a).cross(b - a)
			var area: float = 0.5 * cr.length()
			if area <= 0.0:
				continue
			var n: Vector3 = cr / (2.0 * area)
			var mid: Vector3 = (a + b + c) / 3.0
			var out := Vector3(mid.x, 0.0, mid.z)
			out = out.normalized() if out.length_squared() > 1.0e-12 else Vector3.RIGHT
			var nr: float = n.dot(out)
			var w := PackedFloat32Array([
				area * maxf(-nr, 0.0) * maxf(-nr, 0.0), area * maxf(nr, 0.0) * maxf(nr, 0.0),
				area * n.y * n.y, area])
			for j in range(4):
				col_sum[j] = (col_sum[j] as Color) + col * w[j]
				fin_sum[j] = (fin_sum[j] as Vector2) + fin * w[j]
				col_w[j] += w[j]
	if hmin > hmax:
		return {}
	var look: Dictionary = {}
	var mean: Color = (col_sum[3] as Color) / col_w[3] if col_w[3] > 0.0 else Color(0.5, 0.5, 0.5)
	var mean_fin: Vector2 = (fin_sum[3] as Vector2) / col_w[3] if col_w[3] > 0.0 else MATTE
	for j in range(3):
		var faced: bool = col_w[j] > 1.0e-6 * col_w[3]
		var c: Color = (col_sum[j] as Color) / col_w[j] if faced else mean
		var side: String = ["inner", "outer", "axial"][j]
		look[side] = Color(c.r, c.g, c.b, 1.0)
		look[side + "_finish"] = (fin_sum[j] as Vector2) / col_w[j] if faced else mean_fin
	# Flat along the axis (nothing to sample across): its extent out from the centre, at that height.
	if hmax - hmin < 1.0e-6 * maxf(1.0, xmax - xmin):
		var e: float = 0.01 * maxf(xmax - xmin, 1.0e-4)
		look["loops"] = [PackedVector2Array([Vector2(xmin, hmin - e), Vector2(xmax, hmin - e),
			Vector2(xmax, hmin + e), Vector2(xmin, hmin + e)])]
		look["extent"] = wmax - wmin
		return look
	var step: float = (hmax - hmin) / float(SWEEP_ROWS)
	var lo := PackedFloat32Array()
	var hi := PackedFloat32Array()
	var tlo := PackedFloat32Array()   # each line's reach along the track
	var thi := PackedFloat32Array()
	lo.resize(SWEEP_ROWS + 1)
	hi.resize(SWEEP_ROWS + 1)
	tlo.resize(SWEEP_ROWS + 1)
	thi.resize(SWEEP_ROWS + 1)
	lo.fill(INF)
	hi.fill(-INF)
	tlo.fill(INF)
	thi.fill(-INF)
	for si in range(projs.size()):
		var proj: PackedVector2Array = projs[si]
		var track: PackedFloat32Array = tracks[si]
		var idx: PackedInt32Array = idxs[si]
		for t in range(0, idx.size() - 2, 3):
			# Corners by height, a lowest: each line between a and c crosses the long side a–c
			# and one of the short ones, a–b below b and b–c from b up.
			var ia: int = idx[t]
			var ib: int = idx[t + 1]
			var ic: int = idx[t + 2]
			var sw: int
			if proj[ia].y > proj[ib].y:
				sw = ia
				ia = ib
				ib = sw
			if proj[ib].y > proj[ic].y:
				sw = ib
				ib = ic
				ic = sw
				if proj[ia].y > proj[ib].y:
					sw = ia
					ia = ib
					ib = sw
			var a: Vector2 = proj[ia]
			var b: Vector2 = proj[ib]
			var c: Vector2 = proj[ic]
			var ta: float = track[ia]
			var tb: float = track[ib]
			var tc: float = track[ic]
			var k0: int = maxi(0, ceili((a.y - hmin) / step - 1.0e-6))
			var k1: int = mini(SWEEP_ROWS, floori((c.y - hmin) / step + 1.0e-6))
			var ac: float = c.y - a.y
			for k in range(k0, k1 + 1):
				var h: float = hmin + step * float(k)
				var x0: float
				var x1: float
				var w0: float
				var w1: float
				if ac < 1.0e-12:   # level: all three corners on the line
					x0 = minf(a.x, minf(b.x, c.x))
					x1 = maxf(a.x, maxf(b.x, c.x))
					w0 = minf(ta, minf(tb, tc))
					w1 = maxf(ta, maxf(tb, tc))
				else:
					var f: float = clampf((h - a.y) / ac, 0.0, 1.0)
					x0 = lerpf(a.x, c.x, f)
					w0 = lerpf(ta, tc, f)
					if h < b.y:
						var g: float = clampf((h - a.y) / (b.y - a.y), 0.0, 1.0)
						x1 = lerpf(a.x, b.x, g)
						w1 = lerpf(ta, tb, g)
					elif c.y - b.y > 1.0e-12:
						var g: float = clampf((h - b.y) / (c.y - b.y), 0.0, 1.0)
						x1 = lerpf(b.x, c.x, g)
						w1 = lerpf(tb, tc, g)
					else:
						x1 = b.x   # level along the top: from c (x0, there) across to b
						w1 = tb
				lo[k] = minf(lo[k], minf(x0, x1))
				hi[k] = maxf(hi[k], maxf(x0, x1))
				tlo[k] = minf(tlo[k], minf(w0, w1))
				thi[k] = maxf(thi[k], maxf(w0, w1))
	# The extent along the track, each line's weighted by how wide the outline is there.
	var ext_sum: float = 0.0
	var ext_w: float = 0.0
	for k in range(SWEEP_ROWS + 1):
		if lo[k] <= hi[k]:
			var width: float = maxf(hi[k] - lo[k], 1.0e-9)
			ext_sum += (thi[k] - tlo[k]) * width
			ext_w += width
	look["extent"] = ext_sum / ext_w if ext_w > 0.0 else 0.0
	var loops: Array = []
	var k: int = 0
	while k <= SWEEP_ROWS:
		if lo[k] > hi[k]:
			k += 1
			continue
		var first: int = k
		while k + 1 <= SWEEP_ROWS and lo[k + 1] <= hi[k + 1]:
			k += 1
		var last: int = k
		k += 1
		if last == first:
			continue   # a sliver one line high: nothing to sweep
		var loop := PackedVector2Array()
		for i in range(first, last + 1):
			_append_distinct(loop, Vector2(hi[i], hmin + step * float(i)))
		for i in range(last, first - 1, -1):
			_append_distinct(loop, Vector2(lo[i], hmin + step * float(i)))
		if loop.size() > 2 and loop[0].distance_to(loop[loop.size() - 1]) < 1.0e-7:
			loop.remove_at(loop.size() - 1)
		_simplify_loop(loop)
		if loop.size() >= 3:
			loops.append(loop)
	look["loops"] = loops
	return look

## The colour a surface of material `mat` is, linear: its albedo times the mean of its map, read off
## a StandardMaterial3D, or off a ShaderMaterial's albedo_color and albedo_tex as the planets' is.
## Mid grey for anything else.
static func surface_color(mat: Material) -> Color:
	var base: Color = Color(0.5, 0.5, 0.5)
	var tex: Texture2D = null
	if mat is BaseMaterial3D:
		base = (mat as BaseMaterial3D).albedo_color
		tex = (mat as BaseMaterial3D).albedo_texture
	elif mat is ShaderMaterial:
		var c: Variant = (mat as ShaderMaterial).get_shader_parameter("albedo_color")
		if c is Color:
			base = c
		var t: Variant = (mat as ShaderMaterial).get_shader_parameter("albedo_tex")
		if t is Texture2D:
			tex = t
	var lin: Color = base.srgb_to_linear()
	if tex != null:
		var m: Color = texture_mean_color(tex, Color.WHITE).srgb_to_linear()
		lin = Color(lin.r * m.r, lin.g * m.g, lin.b * m.b)
	return Color(lin.r, lin.g, lin.b, 1.0)

## How a surface of material `mat` takes the light: (roughness, metallic), off a StandardMaterial3D or
## a ShaderMaterial's parameters of those names.  A planet's, MATTE, for anything else.
static func surface_finish(mat: Material) -> Vector2:
	if mat is BaseMaterial3D:
		return Vector2((mat as BaseMaterial3D).roughness, (mat as BaseMaterial3D).metallic)
	if mat is ShaderMaterial:
		var ro: Variant = (mat as ShaderMaterial).get_shader_parameter("roughness")
		var me: Variant = (mat as ShaderMaterial).get_shader_parameter("metallic")
		return Vector2(float(ro) if ro is float else MATTE.x, float(me) if me is float else MATTE.y)
	return MATTE

## map_mean_color, once a map.
static var _mean_colors: Dictionary = {}
static func texture_mean_color(tex: Texture2D, fallback: Color) -> Color:
	var id: int = tex.get_instance_id()
	if not _mean_colors.has(id):
		_mean_colors[id] = map_mean_color(tex, Color(-1, -1, -1))
	var c: Color = _mean_colors[id]
	return fallback if c.r < 0.0 else c

## Drop the points of an outline that lie on the line between their neighbours, to within a fiftieth
## of its narrower side: every point is a strip of faces right round the orbit, and a panel's band,
## straight up both sides, needs four of them rather than fifty.  Its corners stay, however thin it
## is, as the tolerance is a share of the thin side.
static func _simplify_loop(loop: PackedVector2Array) -> void:
	if loop.size() <= 4:
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v: Vector2 in loop:
		lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
		hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
	var tol: float = maxf(0.02 * minf(hi.x - lo.x, hi.y - lo.y), 1.0e-7)
	while loop.size() > 3:
		var n: int = loop.size()
		var best: int = -1
		var best_d: float = tol
		for j in range(n):
			var d: float = _off_line(loop[j], loop[(j + n - 1) % n], loop[(j + 1) % n])
			if d < best_d:
				best_d = d
				best = j
		if best < 0:
			return
		loop.remove_at(best)

## How far `p` lies from the segment from `a` to `b`.
static func _off_line(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 1.0e-20:
		return p.distance_to(a)
	return p.distance_to(a + ab * clampf((p - a).dot(ab) / len2, 0.0, 1.0))

static func _append_distinct(loop: PackedVector2Array, v: Vector2) -> void:
	if loop.is_empty() or loop[loop.size() - 1].distance_to(v) > 1.0e-7:
		loop.append(v)

## The blur rings' two materials: in the swarm's shade, and not (the swarm's own rings).  Shared by
## every ring, as the colour is the mesh's and the coverage the node's.
static var _blur_mats: Dictionary = {}

## The colour pass (blur_ring.gdshader).
const BLUR_RING_SHADER: Shader = preload("res://blur_ring.gdshader")

## The materials for a blur ring: the depth pass, and after it the colour, in the swarm's shade
## unless `in_shade` is false.
static func blur_ring_material(in_shade: bool = true) -> Material:
	if _blur_mats.has(in_shade):
		return _blur_mats[in_shade]
	var mat: Material = _blur_depth_material(_blur_color_material(in_shade))
	_blur_mats[in_shade] = mat
	return mat

## The ring's colour: its vertices', lit by the Sun's lamps with nothing else — no ambient (the scene
## has none), no highlight — so its night side is black.
static func _blur_color_material(in_shade: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BLUR_RING_SHADER
	mat.set_shader_parameter("in_swarm_shade", in_shade)
	mat.render_priority = BLUR_DEPTH_PRIORITY + 1
	if in_shade:
		SwarmShade.track(mat)
	return mat

## The pass ahead of it: nothing but depth, from the same faces, and only where the ring is closed
## (blur_depth.gdshader).  Every ring's runs before any ring's colour (BLUR_DEPTH_PRIORITY), so a
## colour fragment behind a closed ring fails the depth test, and one on it passes (the test is "as
## near or nearer").  A ring that lets light through writes none, so every ring a line of sight
## crosses short of a closed one is drawn, and each darkens what is behind it by its own share:
## crossing rings are as dark as they are together, not as the nearest one is.
const BLUR_DEPTH_SHADER: Shader = preload("res://blur_depth.gdshader")

static func _blur_depth_material(color_pass: Material) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader          = BLUR_DEPTH_SHADER
	mat.render_priority = BLUR_DEPTH_PRIORITY
	mat.next_pass       = color_pass
	return mat

func _create_orbit_line() -> void:
	# A thin, translucent 3-D torus swept along the orbit path: a tube with a small circular
	# cross-section (radius + vertical), so it reads as an orbit line but has real volume and
	# stays visible from any camera angle (Vulkan 1-px LINE_STRIP disappears at distance).
	const PATH_SEGS: int = 160
	const RING_SEGS: int = 6
	const TUBE_R:    float = 0.05   # cross-section radius (game units)
	var pts := _orbit_path_points(PATH_SEGS)
	var up := Vector3(0.0, 1.0, 0.0)

	var verts := PackedVector3Array()
	var r_max: float = 0.0
	for i in range(PATH_SEGS):
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		# Cross-section frame: the point's own radial (XZ) direction + world up, so the tube
		# hugs the orbit plane with a small vertical thickness.
		var s0: Vector3 = Vector3(p0.x, 0.0, p0.z)
		s0 = s0.normalized() if s0.length_squared() > 1e-9 else Vector3(1, 0, 0)
		var s1: Vector3 = Vector3(p1.x, 0.0, p1.z)
		s1 = s1.normalized() if s1.length_squared() > 1e-9 else Vector3(1, 0, 0)
		r_max = maxf(r_max, Vector2(p0.x, p0.z).length())
		for j in range(RING_SEGS):
			var a0 := TAU * float(j)     / float(RING_SEGS)
			var a1 := TAU * float(j + 1) / float(RING_SEGS)
			var o00 := p0 + (cos(a0) * s0 + sin(a0) * up) * TUBE_R
			var o01 := p0 + (cos(a1) * s0 + sin(a1) * up) * TUBE_R
			var o10 := p1 + (cos(a0) * s1 + sin(a0) * up) * TUBE_R
			var o11 := p1 + (cos(a1) * s1 + sin(a1) * up) * TUBE_R
			verts.append(o00); verts.append(o10); verts.append(o11)
			verts.append(o00); verts.append(o11); verts.append(o01)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts

	var line_mesh := ArrayMesh.new()
	line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.70, 1.0, 0.35)   # translucent blue
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode    = BaseMaterial3D.CULL_DISABLED
	line_mesh.surface_set_material(0, mat)

	_orbit_line = MeshInstance3D.new()
	_orbit_line.mesh = line_mesh
	_orbit_line.name = name + "_orbit_line"
	_orbit_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ext: float = r_max + TUBE_R
	_orbit_line.custom_aabb = AABB(
		Vector3(-ext, -TUBE_R, -ext),
		Vector3(ext * 2.0, TUBE_R * 2.0, ext * 2.0)
	)
	get_parent().add_child(_orbit_line)

## Show stars always; show other bodies only when the solar system is active
## or either pause flag is set (so players can still inspect planets when frozen).
## Set once the Sun's photosphere swallows this planet — it's gone for good.
var _engulfed: bool = false

## The Sun has engulfed this planet: destroy it and everything orbiting it (moons, rings,
## orbital infrastructure, orbit line), and stop all its per-frame work.
## Show this world as `remaining` of its mass, excavated to `depth` — see disassembly.gd.
##
## Two things change, and both of them are the point.  The body SHRINKS, by the cube root of what
## is left (mass goes as the cube of the radius, so the first tenth off a planet is barely
## visible and that is correct — a crust is a skin).  And its surface stops being a surface: the
## map is taken away and what is under it shows — DisassemblyData.look, which Game works out from
## the ledger and hands over whole, so the layer rules live in one place and not here.
func set_disassembly(remaining: float, look: Dictionary) -> void:
	var rem: float = clampf(remaining, 0.0, 1.0)
	if absf(rem - _strip_remaining) < 0.0005 and _same_look(look, _strip_look):
		return
	_strip_remaining = rem
	_strip_look = look
	# A floor, not zero: a body still being worked on has to stay clickable, and the world is
	# removed outright by Game the moment the last layer goes (see _finish_disassembly).
	var f: float = maxf(DisassemblyData.radius_frac(rem), 0.03)
	scale = _intact_scale * f
	if mesh != null:
		_body_visual_radius = mesh.get_aabb().size.x * 0.5 * scale.x
	if f != _shrink:
		_shrink = f
		_hold_satellites()
	var mat := material_override as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("strip_mix", float(look["mix"]))
		mat.set_shader_parameter("strip_color", look["color"] as Color)
		mat.set_shader_parameter("strip_glow", float(look["glow"]))
		mat.set_shader_parameter("strip_metallic", float(look["metallic"]))


## Keep the moons, the rings and the orbital structures as they were while the body under them
## shrinks.
##
## They are the node's children, so its scale reaches them: a moon used to get smaller and orbit
## closer as its planet was eaten, Saturn's rings drew in with Saturn, and every lane of orbital
## hardware closed in on the surface and shrank — none of which was being taken apart.  Each gets
## the inverse of the shrink: the rings and the lanes in their scale (both sit on the centre, so
## that alone holds their radius too), a moon in its scale and its orbit, which _update_moons
## divides by _shrink every frame.
func _hold_satellites() -> void:
	var inv: float = 1.0 / maxf(_shrink, 0.0001)
	if _rings != null:
		_rings.scale = Vector3.ONE * inv
	# The belt lays its lanes out its own way (asteroid_belt.gd) and its entries carry no "mmi".
	for lane: Dictionary in _infra:
		var lane_node := lane.get("mmi") as Node3D
		if lane_node != null:
			lane_node.scale = Vector3.ONE * inv
	for m in _moons:
		var sz: float = float(m["size"]) * inv
		(m["node"] as Node3D).scale = Vector3(sz, sz, sz)
		if m.get("blur") != null:
			(m["blur"] as Node3D).scale = Vector3.ONE * inv
	_sort_blur_rings()
	_update_moons(0.0)

## Sort the moons' and the lanes' blur rings again for the size they are drawn at now.
func _sort_blur_rings() -> void:
	for lane: Dictionary in _infra:
		if lane.get("blur") != null:
			sort_blur_ring(lane["blur"])
	for m in _moons:
		if m.get("blur") != null:
			sort_blur_ring(m["blur"])


## Close enough not to push again: this is asked on every tick of a disassembly.
static func _same_look(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return a.is_empty() and b.is_empty()
	for k: String in ["mix", "glow", "metallic"]:
		if absf(float(a.get(k, 0.0)) - float(b.get(k, 0.0))) >= 0.0005:
			return false
	return (a.get("color", Color()) as Color).is_equal_approx(b.get("color", Color()) as Color)


func engulf() -> void:
	if _engulfed:
		return
	_engulfed = true
	visible = false                      # hides the body + its moons + infra MMIs (children)
	if _orbit_line:  _orbit_line.visible  = false
	if _blur_torus:  _blur_torus.visible  = false
	if _rings:       _rings.visible        = false
	set_process(false)                   # no more orbit / moon / infra updates for a dead world

## Whether this body's own orbit is drawn at the current speed: for as long as its year is long
## enough to follow (SolarSystem.orbit_followable) — under the system's cutoff for every body, and
## past it for a gas giant (SolarSystem.giant_orbit_resolvable).  Only the body itself: its lanes
## and moons go by their own orbits, and the rest of the system by solar_system_active.
##
## Under the cutoff this is Mercury's alone.  Its year is 88 days, which at 100x is 0.22 s, a lap
## every thirteen frames; Venus's at 100x is 0.56 s, and every other year is longer.
func orbit_drawn() -> bool:
	var own: bool = not _use_kepler or _mean_motion_rad_per_day <= 0.0 \
		or SolarSystem.orbit_followable(TAU / _mean_motion_rad_per_day)
	if SolarSystem.solar_system_active:
		return own
	if type != Type.GAS_GIANT or not _use_kepler or _mean_motion_rad_per_day <= 0.0 or _engulfed:
		return false
	return own

## What _sync_visibility last applied, so _process can tell when a body crosses its own cutoff:
## the speed moving between two rungs, on either side of 100x, does not flip solar_system_active,
## so nothing else would announce it.
var _orbit_drawn_state: bool = true

func _sync_visibility() -> void:
	_sync_body_visibility()
	# After the body, as the lanes and moons go by whether it is drawn — and on every path, the
	# STAR's included: solar orbit is where most of this infrastructure actually is.
	_sync_infra_visibility()
	if visible and not _moons.is_empty():
		_sync_moons()

func _sync_body_visibility() -> void:
	if _engulfed:                        # a swallowed planet stays gone
		visible = false
		if _orbit_line: _orbit_line.visible = false
		if _blur_torus: _blur_torus.visible = false
		return
	if type == Type.STAR:
		visible = true
		return
	# Body shows during normal sim, or whenever paused so the player can inspect it.
	var drawn: bool = orbit_drawn()
	var was_drawn: bool = _orbit_drawn_state
	_orbit_drawn_state = drawn
	var body_on := drawn or SolarSystem.paused or SolarSystem.ui_paused
	visible = body_on
	# When motion is frozen (past the orbit-freeze cutoff) the body normally holds
	# its last position.  If we're showing it because the player paused, snap it to
	# its true position at the snap year (chosen by Game so the viewed planet keeps
	# its place and the rest fall into their correct relative positions).
	if body_on and not drawn:
		_snap_to_year(SolarSystem.snap_year)
	# A giant taking up its own orbit again while the rest of the system is still a blur — the
	# speed dropped back under its cutoff, not under the system's — takes up the calendar's date
	# rather than the spot it froze at, as every body does when the system comes back
	# (Game._on_orbits_toggled).
	elif drawn and not was_drawn and not SolarSystem.solar_system_active:
		_snap_to_year(_date_now())
	# Orbit lines stay drawn even past the freeze cutoff (when the planet bodies
	# are hidden), so the system's layout remains legible.
	if _orbit_line:
		_orbit_line.visible = true
	# The motion-blur ring appears only while frozen AND fast-forwarding — i.e.
	# exactly when the discrete body is hidden, so the planet reads as a smeared
	# band whipping round its orbit too fast to resolve.
	if _blur_torus:
		_blur_torus.visible = not body_on

## Today's fractional date, from Game where there is one.
func _date_now() -> float:
	var game: Node = get_tree().current_scene if is_inside_tree() else null
	if game != null and game.has_method("year_continuous"):
		return float(game.year_continuous())
	return float(SolarSystem.current_year)

## Place the planet at the true Keplerian position it would occupy at year `y`.
## A body's mean anomaly advances by one full revolution every a^1.5 years
## (Kepler's third law), so M(y) = M_epoch + (y − epoch)·2π/a^1.5.
## Used when the simulation is frozen but the player pauses to look.
func _snap_to_year(y: float) -> void:
	if not _use_kepler:
		return
	var rad_per_year: float = TAU / pow(_semi_major_axis_au, 1.5)
	_mean_anomaly_rad = fposmod(
		_mean_anomaly_epoch + (y - float(GAME_EPOCH_YEAR)) * rad_per_year, TAU)
	_update_kepler_position()

## Returns the year nearest SolarSystem.current_year at which THIS planet would be
## at its current (frozen) position.  Snapping every planet to this year leaves this
## one exactly where it is — used to anchor the snap to the planet being viewed so
## the camera (which follows it) never jumps.
func compute_anchor_year() -> float:
	if not _use_kepler:
		return float(SolarSystem.current_year)
	var rad_per_year: float = TAU / pow(_semi_major_axis_au, 1.5)
	var period_years: float = pow(_semi_major_axis_au, 1.5)
	# Year (mod period) whose mean anomaly matches the current frozen one, then the
	# revolution k that lands nearest the current year.
	var base: float = float(GAME_EPOCH_YEAR) \
		+ (_mean_anomaly_rad - _mean_anomaly_epoch) / rad_per_year
	var k: float = round((float(SolarSystem.current_year) - base) / period_years)
	return base + k * period_years

## Put the body where the calendar says it is (Game._sync_bodies_to_date): the orbit at the
## fractional year `y`, and for the star, its look for SolarSystem.current_year.
##
## The star's look matters to more than the picture: everything in solar orbit hangs off its
## scale, and on a fresh scene that scale was set in _ready from the year the autoload still
## held from the last run.  A carrier respawned by a load before the first frame repainted it
## aimed at a berth around a Sun sixteen times the size.
func sync_to_date(y: float) -> void:
	if type == Type.STAR:
		_sun_last_year = SolarSystem.current_year
		_update_sun_appearance(_sun_last_year)
	_snap_to_year(y)


func _process(delta: float) -> void:
	# Build orbit line once on the first frame — the scene tree is fully settled
	# by this point so add_child() and rendering-server properties work correctly.
	if not _orbit_line_built and type != Type.STAR:
		_orbit_line_built = true
		_create_orbit_line()
		_create_blur_torus()
		if type == Type.GAS_GIANT:
			_create_rings()
		_create_moons()
		_create_infra_lanes()
		_sync_visibility()
	# Orbital lanes are built for the STAR too, on its own flag: the Sun has no orbit line,
	# no blur torus and no moons, but solar orbit is a build site like any other and what is
	# put there has to be visible.
	elif not _star_infra_built and type == Type.STAR:
		_star_infra_built = true
		_create_infra_lanes()
		_create_star_mirror()
		# The star returns early from _sync_visibility, so its lanes are given their first
		# visibility state here rather than inheriting one.
		_sync_infra_visibility()

	# Orbital infrastructure: refresh counts + orbit them every frame (even while paused, so
	# newly-built structures appear immediately).  Cheap — small counts, polled on a throttle.
	if not _infra.is_empty():
		# Every frame, as a lane crosses its own limit when the speed moves between two rungs or a
		# structure is built, neither of which is announced.  A body that is not drawn has its
		# lanes counted and laid out by nobody: they are hidden with it.
		_sync_infra_visibility()
		if _infra_visible:
			_update_infra(delta)
	# The moons, for the same reason.
	if visible and not _moons.is_empty():
		_sync_moons()

	# Stellar evolution — update once per year so it has zero per-frame cost.  The surface moves
	# every frame, which costs one shader parameter.
	if type == Type.STAR:
		_advance_sun_surface(delta)
		_update_star_mirror()
		var cur_year: int = SolarSystem.current_year
		if cur_year != _sun_last_year:
			_sun_last_year = cur_year
			_update_sun_appearance(cur_year)

	# A body's own cutoff is crossed between two rungs, which flips nothing else.
	if type != Type.STAR and orbit_drawn() != _orbit_drawn_state:
		_sync_visibility()
	if type == Type.GAS_GIANT:
		if not _orbit_drawn_state:
			return
	elif not SolarSystem.solar_system_active:
		return
	if SolarSystem.ui_paused or SolarSystem.paused:
		return
	if SolarSystem.seconds_per_day <= 0.0:
		return

	var delta_days: float = delta / SolarSystem.seconds_per_day

	if _use_kepler:
		_mean_anomaly_rad += _mean_motion_rad_per_day * delta_days
		# Wrap to [0, TAU]
		_mean_anomaly_rad = fmod(_mean_anomaly_rad, TAU)
		if _mean_anomaly_rad < 0.0:
			_mean_anomaly_rad += TAU
		# A body that is its ring under the system's cutoff (Mercury from 100x) keeps its orbit
		# running — the launch windows read orbit_angle, and the clock has not stopped — but holds
		# the node where it was: nothing of it is drawn, and a camera following it would otherwise
		# be whirled round the Sun four times a second looking at a ring.  It takes up its place
		# the frame it is drawn again.
		_update_kepler_position(_orbit_drawn_state)
	else:
		# Fallback: circular orbit with speed multiplier (sun, unknown bodies)
		var angular_velocity: float = (TAU / (EARTH_ORBIT_DAYS * SolarSystem.seconds_per_day)) * speed
		orbit_angle += angular_velocity * delta
		_update_position()

	# Moons orbit on the GAME clock, like the planet carrying them.  They used to spin at a
	# steady real-time rate, deliberately decoupled from the timescale — which meant a world
	# fast-forwarded through a century had a moon going round at exactly the pace it did at 1x,
	# and the only thing on screen that did not react to the speed control.
	if not _moons.is_empty():
		_update_moons(delta * SolarSystem.speed_multiplier())

# ── Keplerian position update ─────────────────────────────────────────────────

func _update_kepler_position(move: bool = true) -> void:
	# 1. Eccentric anomaly E via Newton-Raphson on M = E − e·sin(E)
	var E: float = _solve_kepler(_mean_anomaly_rad, _eccentricity)

	# 2. True anomaly ν from E  (pre-cached sqrt factors avoid two sqrt() calls)
	var nu: float = 2.0 * atan2(
		_sqrt_1pe * sin(E * 0.5),
		_sqrt_1me * cos(E * 0.5)
	)

	# 3. Instantaneous orbital radius in AU:  r = a(1−e²) / (1 + e·cosν)
	var r_au: float = _semi_major_axis_au \
		* (1.0 - _eccentricity * _eccentricity) \
		/ (1.0 + _eccentricity * cos(nu))

	# 4. Log-scale to visual game space
	var r_vis: float = log(r_au + 1.0) * orbit_radius_mult

	# 5. Ecliptic longitude in game plane:  λ = ν + ω̄
	orbit_angle = nu + _long_periapsis_rad

	# The angle without the move, for a body held where it was while it is a ring (_process).
	if not move:
		return
	position = Vector3(
		r_vis * sin(orbit_angle),
		0.0,
		r_vis * cos(orbit_angle)
	)

## Where this body will be `days` game-days from now, in WORLD space.
##
## Exact, and pure.  A Keplerian orbit is a function of the mean anomaly and the mean anomaly
## advances at a constant rate per game-day, so a position any distance into the future is one
## Kepler solve away - the same solve _update_kepler_position does for the present.
##
## This is what lets a launch be AIMED at where its target will be instead of steered at where
## it is.  A craft that re-reads the live position every frame does arrive on the planet, but
## its whole trajectory swings round behind the planet as it orbits, so the flight has no plan
## to show: the path the player is looking at is not the path the craft will fly.
func position_in_days(days: float) -> Vector3:
	var local: Vector3 = position
	if _use_kepler:
		var m: float = _mean_anomaly_rad + _mean_motion_rad_per_day * days
		var ecc: float = _solve_kepler(fposmod(m, TAU), _eccentricity)
		var nu: float = 2.0 * atan2(
			_sqrt_1pe * sin(ecc * 0.5),
			_sqrt_1me * cos(ecc * 0.5)
		)
		var r_au: float = _semi_major_axis_au \
			* (1.0 - _eccentricity * _eccentricity) \
			/ (1.0 + _eccentricity * cos(nu))
		var r_vis: float = log(r_au + 1.0) * orbit_radius_mult
		var lam: float = nu + _long_periapsis_rad
		local = Vector3(r_vis * sin(lam), 0.0, r_vis * cos(lam))
	elif speed != 0.0:
		# The fallback circular orbit, in the same terms: _process advances orbit_angle by
		# angular_velocity * delta, and angular_velocity already carries 1/seconds_per_day, so
		# per game-day it turns TAU/EARTH_ORBIT_DAYS * speed.  (The Sun has speed 0 and stays
		# where it is, which falls out of the branch above it.)
		var ang: float = orbit_angle + (TAU / EARTH_ORBIT_DAYS) * speed * days
		local = Vector3(orbit_radius * sin(ang), 0.0, orbit_radius * cos(ang))
	var parent := get_parent() as Node3D
	return parent.to_global(local) if parent != null else local


func _solve_kepler(M: float, e: float) -> float:
	## Newton-Raphson solution of Kepler's equation M = E − e·sin(E).
	## First-order initial guess E₀ = M + e·sin(M) cuts typical iterations
	## from 4-5 down to 2-3 for all solar-system eccentricities (e ≤ 0.21).
	var E: float = M + e * sin(M)
	for _i in range(8):
		var dE: float = (E - e * sin(E) - M) / (1.0 - e * cos(E))
		E -= dE
		if abs(dE) < 1.0e-10:
			break
	return E

# ── Fallback circular position update ────────────────────────────────────────

func _update_position() -> void:
	position = Vector3(
		orbit_radius * sin(orbit_angle),
		0.0,
		orbit_radius * cos(orbit_angle)
	)

# ── Moons ─────────────────────────────────────────────────────────────────────

## Spawn this body's cosmetic moons as children, so they live in the planet's scaled
## local frame: the body has radius 0.5 here, so orbits a few units out read as a few
## body-radii and scale with the planet.  Variety is seeded from the name so it's
## stable across runs and doesn't disturb the global RNG.
## What a moon leaves between itself and the outermost structure, in scale units: the largest
## moon's own radius (0.11) and the 0.1 of jitter that can take it inward.
const MOON_CLEARANCE: float = 0.250

func _create_moons() -> void:
	var count: int = int(MOON_COUNTS.get(name.to_lower(), 0))
	if count <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(name))
	# Outside this body's own band, which is wider around a small body than a large one because
	# the structures are capped in world size: the Sun's lanes end at 1.37 scale units and
	# Earth's at 2.92.
	# Off the INTACT size: a save that has the body part eaten shrinks it before its first frame,
	# which is when these are built, and the moons would come up on orbits it never had.
	var moon_inner: float = infra_band_outer(_intact_scale.x) + MOON_CLEARANCE
	for i in range(count):
		# OUTSIDE the infrastructure band, which the innermost moon used to fly through: it
		# orbited at 1.3 +- 0.1 scale units with a radius of its own, against lanes running
		# 1.020 to 1.590, so a moon passed through eight or nine shells of hardware twice an
		# orbit. The first one now clears the outermost lane, the structures on it, and its own
		# radius, with the jitter taken off the bottom.
		var radius: float = moon_inner + 0.55 * float(i) + rng.randf_range(-0.1, 0.1)
		var msize: float  = clampf(0.22 - 0.02 * float(i), 0.08, 0.22)

		var moon := MeshInstance3D.new()
		moon.name = "%s_moon_%d" % [name, i]
		var tex: Texture2D = MOON_TEXTURES.get(moon.name.to_lower(), null)
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		# A textured moon is one the camera may be shown up close, so it gets a smooth sphere;
		# a plain grey one stays low-poly.
		sphere.radial_segments = 48 if tex else 12
		sphere.rings = 24 if tex else 6
		moon.mesh = sphere
		moon.scale = Vector3(msize, msize, msize)
		moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# Grey level only — a moon is lit by the sun like everything else, and its night side
		# is black. This used to carry a self-emission to keep it readable where no light
		# reached, which is the same thing as saying it was never unlit.
		var g: float = rng.randf_range(0.55, 0.80)
		# The surface shader either way, a plain moon on a white texel in its grey, which is the
		# StandardMaterial3D it used to have: the shader is where the Dyson swarm's shade is.
		var smat := ShaderMaterial.new()
		smat.shader = SURFACE_SHADER
		smat.set_shader_parameter("albedo_tex", tex if tex else _white_texel())
		if not tex:
			smat.set_shader_parameter("albedo_color", Color(g, g, g * 0.96))
		smat.set_shader_parameter("self_light", 0.0)   # sunlight only
		SwarmShade.track(smat)
		moon.set_surface_override_material(0, smat)
		add_child(moon)

		_moons.append({
			"node":   moon,
			"radius": radius,
			"size":   msize,
			"speed":  rng.randf_range(0.5, 1.3) * (1.0 if i % 2 == 0 else -1.0),
			"angle":  rng.randf_range(0.0, TAU),
			"incl":   rng.randf_range(-0.35, 0.35),
			# What its blur ring is tinted (_moon_blur_ring): the grey a plain moon is drawn in.  A
			# mapped one's is read off the map when the ring is first wanted.
			"color":  Color(g, g, g * 0.96),
		})
	# Through _hold_satellites rather than straight to _update_moons: a save can put the body part
	# eaten before its moons exist, and they must come into being at their own size.
	_hold_satellites()

## Where a moon on an orbit of radius `r` and inclination `incl` is at angle `a`, in the planet's
## frame — the curve _update_moons moves it along.
static func moon_orbit_point(r: float, incl: float, a: float) -> Vector3:
	var z: float = r * sin(a)
	return Vector3(r * cos(a), z * sin(incl), z * cos(incl))

## How long a moon takes to go round, in game-days.  Its rate is per second of game time at the base
## speed (_update_moons), and a base-speed second is 1 / TIMESCALE_BASE days.
static func moon_period_days(m: Dictionary) -> float:
	return TAU / maxf(absf(float(m["speed"])) * SolarSystem.TIMESCALE_BASE, 1.0e-12)

## Draw each moon, or the ring it smears into once its own orbit goes round too fast to follow
## (SolarSystem.orbit_followable).  Stopped, every moon is drawn, as the bodies are.
##
## The moons were drawn at every speed up to the system's cutoff, and they go round in three to
## thirteen seconds at the base rate: at 100x that is twenty laps a second, a dot in a different
## place every frame.  Each now goes by its own orbit — a moon gives way between 10x and 25x —
## and past the cutoff a gas giant still drawn carries its moons as rings.
##
## Every frame, while the body is drawn (_process): the speed moving between two rungs under the
## cutoff announces nothing.  A body that is not drawn hides its moons and their rings with it,
## being their parent.
func _sync_moons() -> void:
	var stopped: bool = SolarSystem.paused or SolarSystem.ui_paused
	for m: Dictionary in _moons:
		var drawn: bool = stopped or SolarSystem.orbit_followable(moon_period_days(m))
		(m["node"] as Node3D).visible = drawn
		var ring: MeshInstance3D = m.get("blur")
		if not drawn and ring == null:
			ring = _moon_blur_ring(m)
		if ring != null:
			ring.visible = not drawn

## A moon's blur ring: a tube round its orbit as thick as the moon is across, in the planet's
## frame as the moon is, and held against the body's shrinking as the moon is (_hold_satellites).
## The colour of its map, and as faint as a moon is small next to its orbit (tube_coverage).
func _moon_blur_ring(m: Dictionary) -> MeshInstance3D:
	var r: float = float(m["radius"])
	var incl: float = float(m["incl"])
	var pts := PackedVector3Array()
	for k in range(SATELLITE_RING_SEGS + 1):
		pts.append(moon_orbit_point(r, incl, TAU * float(k) / float(SATELLITE_RING_SEGS)))
	var moon: MeshInstance3D = m["node"]
	var ring := MeshInstance3D.new()
	ring.name = "%s_blur" % moon.name
	var tex: Texture2D = MOON_TEXTURES.get(str(moon.name).to_lower(), null)
	var col: Color = (texture_mean_color(tex, m["color"]) if tex != null else m["color"] as Color)
	ring.mesh = blur_tube_mesh(pts, infra_orbit_normal(incl), 0.5 * float(m["size"]),
		col.srgb_to_linear())
	ring.material_override = blur_ring_material()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_blur_coverage(ring, tube_coverage(0.5 * float(m["size"]), r))
	ring.scale = Vector3.ONE / maxf(_shrink, 0.0001)
	add_child(ring)
	pair_blur_ring(ring, r)
	m["blur"] = ring
	return ring

## Segments round a moon's or a lane's blur ring: under a third of a pixel off the true circle on a
## ring five hundred pixels across.
const SATELLITE_RING_SEGS: int = 64

## The average colour of a surface map, what a moon smeared round its orbit is the colour of:
## sampled on a grid rather than resized, so it is the map's mean and not a few texels of it.
## `fallback` where the map cannot be read, as with no renderer.
static func map_mean_color(tex: Texture2D, fallback: Color) -> Color:
	var img: Image = tex.get_image() if tex != null else null
	if img == null or img.is_empty():
		return fallback
	if img.is_compressed():
		# A copy: headless, get_image() hands back the texture's own image, and decompressing that
		# in place leaves the map uncompressed from then on.
		img = img.duplicate()
		img.decompress()
	const NX: int = 32
	const NY: int = 16
	var sum := Color(0.0, 0.0, 0.0, 0.0)
	var w: float = 0.0
	for y in range(NY):
		for x in range(NX):
			var c: Color = img.get_pixel(
				int((float(x) + 0.5) * img.get_width() / NX), int((float(y) + 0.5) * img.get_height() / NY))
			sum += Color(c.r * c.a, c.g * c.a, c.b * c.a, 0.0)
			w += c.a
	if w <= 0.0:
		return fallback
	return Color(sum.r / w, sum.g / w, sum.b / w)

## Advance each moon along its tilted circular orbit in the planet's local frame.
## `delta` here is GAME time, not wall-clock: the caller has already scaled it by the speed
## multiplier, so a moon's period is the same number of game-days at every rung of the ladder.
func _update_moons(delta: float) -> void:
	for m in _moons:
		var a: float = float(m["angle"]) + float(m["speed"]) * delta
		m["angle"] = a
		# In the planet's local frame, which shrinks with it while it is taken apart: divided back
		# out, so the moon keeps the orbit it had (see _hold_satellites).
		(m["node"] as Node3D).position = moon_orbit_point(
			float(m["radius"]) / _shrink, float(m["incl"]), a)

# ── Orbital infrastructure lanes ───────────────────────────────────────────────

## Grey checkerboard placeholder texture, built once and shared by every planet's lanes.
static func _get_placeholder_tex() -> ImageTexture:
	if _placeholder_tex != null:
		return _placeholder_tex
	var s: int = 16
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in range(s):
		for x in range(s):
			var on: bool = (((x >> 2) + (y >> 2)) & 1) == 0
			img.set_pixel(x, y, Color(0.85, 0.85, 0.90) if on else Color(0.32, 0.32, 0.38))
	_placeholder_tex = ImageTexture.create_from_image(img)
	return _placeholder_tex

## Texture named by a lane spec, loaded once and shared by every body drawing that lane.
##
## A lane without a "texture" key keeps the shared checker, which is still what most of them
## want: a stand-in primitive has no UV layout worth painting for.  A lane WITH one gets a map
## baked against its model's actual unwrap (tools/depot.py), so the two must travel together —
## the texture is meaningless on any other mesh.
##
## The maps carry the hardware's own colour, and albedo_color is left WHITE so nothing
## multiplies through them.  They were greyscale for a long time, back when the lane tinted
## them; the lane's grouping now lives in the material's emission instead.  A missing or
## unimported texture falls back to the checker rather than rendering untextured white.
static var _lane_tex_cache: Dictionary = {}

static func _lane_texture(path: String) -> Texture2D:
	if path.is_empty():
		return _get_placeholder_tex()
	if _lane_tex_cache.has(path):
		return _lane_tex_cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		push_warning("planet.gd: %s missing — that lane falls back to the checker." % path)
		tex = _get_placeholder_tex()
	_lane_tex_cache[path] = tex
	return tex

## Normal map belonging to a lane texture, by naming convention: the same path with
## "_albedo" swapped for "_normal".  Returns null when a model has no normal map baked yet,
## and the lane simply goes without one rather than failing.
##
## Kept as a convention rather than another key in the lane spec: the two maps are baked
## together from the same pattern by the same script, and a lane that named one but not the
## other would be describing a state tools/build_models.sh cannot produce.
static var _lane_normal_cache: Dictionary = {}

static func _lane_normal(tex_path: String) -> Texture2D:
	if tex_path.is_empty():
		return null
	if _lane_normal_cache.has(tex_path):
		return _lane_normal_cache[tex_path]
	var path: String = tex_path.replace("_albedo.png", "_normal.png")
	var tex: Texture2D = null
	if path != tex_path and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_lane_normal_cache[tex_path] = tex
	return tex

## Mesh per infrastructure kind.  The kinds in LANE_MODELS are modelled assets loaded from
## disk; the rest are still simple distinguishable stand-in shapes.
func _infra_mesh(kind: String) -> Mesh:
	if LANE_MODELS.has(kind):
		return _model_mesh(kind)
	# Every lane in INFRA_LANES names a model now, so there is no primitive left to fall
	# back to — only this, for a kind nobody implemented.  It warns, because a silent box
	# looks enough like real infrastructure to sit in the band unnoticed, which is the same
	# failure tests/verify_lane_models.gd watches for at load.
	push_warning("planet.gd: no mesh kind \"%s\" — drawing a placeholder box." % kind)
	var b := BoxMesh.new()
	b.size = Vector3(0.18, 0.16, 0.18)
	return b

## Modelled lane meshes, shared by every lane on every body that draws one.
##
## Most are built by tools/build_models.sh out of the matching tools/*.py — single-surface,
## material-free meshes with real UVs, because the lane applies its own material_override and
## would discard anything the .glb carried anyway.  The rest bring their own materials and are
## merged and turned on load (LANE_MODEL_IMPORT).  Either way each one's +Y is the
## radial-outward axis, which is the column _update_infra() hands the instance basis.
##
## A kind listed here takes its model; anything else falls through to the primitives below.
## All five stand-in primitives are gone, retired one at a time as their last users got
## models: the rod, the torus, the plain cylinder, the shallow cone that served every
## aperture in the power-link band, and finally the flat plate that served every radiator,
## sail and mirror.  tests/verify_lane_models.gd names all five, so a lane left pointing at
## one cannot fail quietly — it would otherwise reach the placeholder at the end of
## _infra_mesh() and look like real infrastructure.
##
## The torus is the one worth recording, as the rod went before it: three lanes shared it and all
## three now have models, because buildings.gd describes three different things.  The habitat
## is "a spun cylinder", which is the one shape a ring is not; the ring store is "a loop of
## orbital diameter", which wants an empty middle the primitive had no way to leave out; and
## the core mixer "reaches into the core", which points it the opposite way from everything.
##
## "shkadov" is gone from here, and is the only model to have been retired rather than adopted.
## It was a stepped dish on a boom with a statite bus behind it, authored at lane scale, and the
## mirror is now ONE sail a hundred times that across: a piece of satellite hardware the width
## of a star.  It is built as a plain spherical cap instead — see "The Shkadov mirror" below.
## res://models/orbital_shkadov.glb and its two maps are no longer loaded by anything.
## The Radiator Swarm's lane and model are gone altogether: it became the Orbital Radiator Array's
## top levels, which fly in the Array's lane, and the lanes outside its old one moved in.
const LANE_MODELS := {
	"battery": "res://orbital_battery.glb",
	"compute_core": "res://orbital_compute_core.glb",
	"core_mixer": "res://stellar_mixing_array.glb",
	"depot":   "res://orbital_depot.glb",
	"grid":    "res://models/orbital_power_grid.glb",
	"habitat": "res://orbital_habitat.glb",
	"laser":   "res://orbital_laser.glb",
	"lifter":  "res://stellar_lifter.glb",
	"radiator": "res://models/orbital_radiator_array.glb",
	"rect_grid": "res://models/orbital_rectenna_grid.glb",
	"rectenna": "res://orbital_rectenna.glb",
	"relay":   "res://models/orbital_relay_sat.glb",
	"ring_store": "res://models/orbital_ring_store.glb",
	"sc_ring": "res://models/orbital_storage_ring.glb",
	"station": "res://models/orbital_construction_station.glb",
	"sunshade": "res://models/orbital_sunshade.glb",
	"swarm_relay": "res://models/orbital_swarm_relay.glb",
	"thermal": "res://thermal_radiator.glb",
	"telescope": "res://chandra_lowpoly.glb",
	"uplink":  "res://models/orbital_uplink.glb",
}

## The lane models that bring their own materials, and how each is turned into the band's frame.
##
## These are built differently from the rest.  The others are tools/build_models.sh output: one
## surface, no material, UV-unwrapped, coloured by a baked albedo map the lane lays over them as
## material_override, and authored to the band's conventions — +Y radial, about 0.3 units across,
## centred.  These come straight out of Blender as several objects, each with flat named
## materials (gold foil, blue cells, white tankage) and no maps, in metres, pointed however suited
## the model.  So on load (_merge_model) their objects are merged into one mesh, a surface per
## material, and turned, centred and scaled to the same conventions; and the lane leaves their
## materials alone (lane_material_override).
##
##   up    the axis of the model, as exported, that goes radially outward.  The laser's barrel
##         looks out; the lifter's funnel points at the star, so its outward axis is the one
##         opposite it; and the telescope's tube reaches out, so it is turned the same way.
##         The core mixer's lances and the thermal radiator's sunshade face the star (+X) with
##         everything else trailing in the shade's shadow, so they turn like the lifter: shade
##         to the body, fins out.  The rectenna's receiving face is +X too, but a rectenna
##         catches what is beamed at it from the sky and hands it down, so its face looks out
##         and its output node points at the body it powers.
##         Chandra's aperture is at the door end (+X), but its long thin tube is what reads as
##         where it points, and with the door out it looked aimed at the planet.
##   drop  objects left out: the laser's beam and the lifter's plasma stream are effects shown
##         as if permanently firing, and in the band they would be a glowing rod for ever.
##
## Their materials lose any emission (_lane_surface_material): everything in the system is lit
## by the sun and nothing else, which the laser's muzzle and the lifter's coils would break.
const LANE_MODEL_IMPORT := {
	"telescope":    {"up": Vector3.LEFT},
	"laser":        {"up": Vector3.RIGHT, "drop": ["Beam"]},
	"depot":        {"up": Vector3.RIGHT},
	"habitat":      {"up": Vector3.RIGHT},
	"lifter":       {"up": Vector3.LEFT, "drop": ["PlasmaStream"]},
	"battery":      {"up": Vector3.UP},
	"compute_core": {"up": Vector3.UP},
	"core_mixer":   {"up": Vector3.LEFT},
	"thermal":      {"up": Vector3.LEFT},
	"rectenna":     {"up": Vector3.RIGHT},
}
## The longest dimension a LANE_MODEL_IMPORT model is baked to: the size the band's own models
## were authored at, so every lane model reaches infra_model_norm() at the same scale.
const LANE_MODEL_IMPORT_SIZE: float = 0.3

static var _model_mesh_cache: Dictionary = {}
static var _model_scale_cache: Dictionary = {}

## How much to scale lane model `kind` by, in the body's own units, so that it is drawn
## infra_structure_size(body_scale) world units across.
##
## The models are authored at whatever size suited each one in Blender and ranged over 2.5x:
## 0.178 units for a relay satellite against 0.453 for a ring store, with the Orbital Habitat
## alone wider than Mercury's radius. Normalising here rather than in the .glb files keeps the
## authoring free and the band's geometry answerable to one number.
##
## The LONGEST dimension, not the volume or the diagonal, because the longest is what bounds the
## radial reach of a structure however it is turned, and the lane step is set against it. Shape
## is untouched: a flat ring stays a flat ring, it is just a flat ring the size of everything
## else. Cached per kind beside the meshes themselves.
static func infra_model_scale(kind: String, body_scale: float) -> float:
	return infra_structure_size(body_scale) / maxf(body_scale, 0.0001) * infra_model_norm(kind)


## One over lane model `kind`'s longest dimension: multiply by a size to draw it that size.
## The belt asks for this directly — its lanes are heliocentric and far wider apart than a
## body's, so its hardware is drawn to its own gap by the same three-quarters rule.
static func infra_model_norm(kind: String) -> float:
	if _model_scale_cache.has(kind):
		return _model_scale_cache[kind]
	var a: AABB = _model_mesh(kind).get_aabb()
	var longest: float = maxf(a.size.x, maxf(a.size.y, a.size.z))
	var f: float = 1.0 / maxf(longest, 0.0001)
	_model_scale_cache[kind] = f
	return f

## Godot imports a .glb as a PackedScene, so the ArrayMesh is lifted out of its MeshInstance3D
## once and cached: the lanes ask for this per body, and re-instancing the scene each time
## would be hundreds of throwaway nodes at load.  A missing or unimported model falls back to
## the box these lanes used before, so a fresh checkout that has not imported its assets yet
## still draws something rather than crashing the solar system.
static func _model_mesh(kind: String) -> Mesh:
	if _model_mesh_cache.has(kind):
		return _model_mesh_cache[kind]
	var path: String = str(LANE_MODELS.get(kind, ""))
	var mesh: Mesh = null
	if not path.is_empty() and ResourceLoader.exists(path):
		var packed: PackedScene = load(path) as PackedScene
		if packed != null:
			var root: Node = packed.instantiate()
			if LANE_MODEL_IMPORT.has(kind):
				mesh = _merge_model(root, LANE_MODEL_IMPORT[kind])
			else:
				for n: Node in root.find_children("*", "MeshInstance3D", true, false):
					var mi := n as MeshInstance3D
					if mi != null and mi.mesh != null:
						mesh = mi.mesh
						break
			root.free()
	if mesh == null:
		push_warning("planet.gd: no mesh for lane model \"%s\" (%s) — falling back to a box."
			% [kind, "unlisted" if path.is_empty() else path])
		var b := BoxMesh.new()
		b.size = Vector3(0.18, 0.16, 0.18)
		mesh = b
	_model_mesh_cache[kind] = mesh
	return mesh

## One mesh from a LANE_MODEL_IMPORT model's objects: a surface per material, turned so `up`
## is +Y, centred on the origin and scaled so its longest dimension is LANE_MODEL_IMPORT_SIZE.
## Null if nothing in it is a mesh.
##
## Merged with the turn alone and only then scaled, by hand: SurfaceTool carries a transform's
## basis straight onto the normals, so the scale would have shrunk every normal to a fiftieth of
## a unit.  The normals are renormalised anyway, in case an object was exported scaled.
static func _merge_model(root: Node, spec: Dictionary) -> Mesh:
	var up: Vector3 = (spec.get("up", Vector3.UP) as Vector3).normalized()
	var turn := Basis.IDENTITY if up.is_equal_approx(Vector3.UP) \
		else Basis(Quaternion(up, Vector3.UP))
	var drop: Array = spec.get("drop", [])
	var groups: Dictionary = {}   # material (or "none") → SurfaceTool
	var order: Array = []
	var bounds := AABB()
	var any: bool = false
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or drop.has(str(mi.name)):
			continue
		var xf: Transform3D = Transform3D(turn, Vector3.ZERO) * _relative_transform(mi, root)
		var box: AABB = xf * mi.mesh.get_aabb()
		bounds = bounds.merge(box) if any else box
		any = true
		for si in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(si)
			var key: Variant = mat if mat != null else "none"
			if not groups.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[key] = st
				order.append(key)
			(groups[key] as SurfaceTool).append_from(mi.mesh, si, xf)
	if not any:
		return null
	var centre: Vector3 = bounds.get_center()
	var k: float = LANE_MODEL_IMPORT_SIZE / maxf(maxf(bounds.size.x, bounds.size.y), maxf(bounds.size.z, 0.0001))
	var out := ArrayMesh.new()
	for key: Variant in order:
		var arrays: Array = (groups[key] as SurfaceTool).commit_to_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in range(verts.size()):
			verts[i] = (verts[i] - centre) * k
		arrays[Mesh.ARRAY_VERTEX] = verts
		if arrays[Mesh.ARRAY_NORMAL] != null:
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in range(normals.size()):
				normals[i] = normals[i].normalized()
			arrays[Mesh.ARRAY_NORMAL] = normals
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1,
			_lane_surface_material(key as Material if key is Material else null))
	return out

## A node's transform relative to `root`, through every Node3D between them.
static func _relative_transform(n: Node3D, root: Node) -> Transform3D:
	var t: Transform3D = n.transform
	var p: Node = n.get_parent()
	while p != null and p != root:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

## A LANE_MODEL_IMPORT model's own material as the band draws it: as authored, without emission.
static func _lane_surface_material(src: Material) -> Material:
	var m: StandardMaterial3D = (src.duplicate() as StandardMaterial3D) if src is StandardMaterial3D \
		else StandardMaterial3D.new()
	m.emission_enabled = false
	m.emission_energy_multiplier = 0.0
	return m

## What a lane lays over its model: the baked map as _infra_material, or nothing at all for a
## model that brings its own materials (LANE_MODEL_IMPORT) — the override replaces every
## surface's, and theirs are the point.
func lane_material_override(spec: Dictionary) -> Material:
	if LANE_MODEL_IMPORT.has(str(spec.get("mesh", ""))):
		return null
	return _infra_material(str(spec.get("texture", "")))

## Material for one orbital lane: its own baked map, lit enough to read in a scene that is
## mostly shadow.
##
## NO LANE TINT. The colour comes from the map and from nowhere else. The lane's grouping colour
## used to be applied as flat emission, and because emission without a texture floods the whole
## hull with one value it was, at the strength it needs to be visible here, the only colour left
## — a laser dish came out uniformly pink and a telescope uniformly blue, with the gold blanket
## and the cell grids underneath invisible. The maps carry the hardware's own colour; that is
## what they are for.
func _infra_material(tex_path: String = "") -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _lane_texture(tex_path)
	# WHITE. albedo_color MULTIPLIES through the texture, so any tint here would muddy the
	# hardware colours the map carries — gold blanket, blue solar cells, white tankage.
	m.albedo_color   = Color.WHITE
	m.metallic       = 0.3
	m.roughness      = 0.7
	# Surface relief, where the model has it baked.  The albedo map carries the same
	# pattern as painted light and dark, which does not move when the light does; this is
	# what makes the plating and the cell grids actually catch it.
	var nrm: Texture2D = _lane_normal(tex_path)
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
	# NO self-light. Everything in the system is lit by the sun and nothing else, so a structure
	# on the night side of its planet is black — which is what it would be.
	#
	# This carried a faint emission for years, then briefly carried it through the albedo map so
	# the glow followed the plating. Both were the same compromise: a stand-in for lighting,
	# keeping hardware readable where the sun does not reach it. It also meant nothing on screen
	# was ever actually dark.
	return m

## Build one MultiMesh lane per orbital-infrastructure type (all under this planet, in its
## local scaled frame like the moons).  Each lane starts empty; _update_infra reveals one
## instance per built structure of that type.
func _create_infra_lanes() -> void:
	# Once: a slot lookup can build them before this body's first frame (infra_slot_world_pos),
	# and the first frame's build-out must not then lay a second set over them.
	if not _infra.is_empty():
		return
	# The Sun gets lanes like any other body.  Its collectors are the Dyson swarm (drawn in
	# init_planets.gd), but everything servicing them — receivers, relays, radiators, stores and
	# the habitats crewing them — is ordinary orbital infrastructure and is drawn here.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(name) + "_infra")
	# The lanes are laid out for the body as it is whole, and held there (_hold_satellites), so a
	# save that loads a world part eaten builds the band it had rather than one fitted to the
	# remnant.  The star's own scale moves with its age and is never shrunk, so its band is laid
	# out for its base scale — the Sun as a run opens.  Its drawn scale on this first frame comes
	# from SolarSystem.current_year, which on a fresh scene is still the last run's year: after a
	# red-giant ending the band was fitted to a star sixteen times the size, and every structure in
	# solar orbit was drawn a sixteenth as big for the whole of the next run.
	var inv: float = 1.0 / maxf(_shrink, 0.0001)
	var body_scale: float = (_sun_base_scale.x if type == Type.STAR else scale.x) * inv
	for spec: Dictionary in INFRA_LANES:
		# Ground infrastructure gets no lane on a body it can actually stand on.
		if bool(spec.get("ground", false)) and type == Type.ROCKY:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _infra_mesh(str(spec["mesh"]))
		mm.instance_count = INFRA_MAX_PER_LANE
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_infra_%s" % [name, str(spec["type"]).replace(" ", "_")]
		mmi.multimesh = mm
		mmi.material_override = lane_material_override(spec)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ext: float = infra_lane_radius(int(spec["order"]), body_scale) + 0.5
		mmi.custom_aabb = AABB(Vector3(-ext, -ext, -ext), Vector3(ext * 2.0, ext * 2.0, ext * 2.0))
		mmi.scale = Vector3.ONE * (_sun_lane_hold() if type == Type.STAR else inv)
		add_child(mmi)
		_infra.append({
			"mm":     mm,
			"mmi":    mmi,
			"type":   str(spec["type"]),
			"radius": infra_lane_radius(int(spec["order"]), body_scale),
			# Normalised model scale, in the body's own units: the lanes are children of the
			# scaled body, so an instance basis of this size draws a structure INFRA_SIZE_FRAC
			# of the body across, on every body, with nothing to cancel.
			"mscale": infra_model_scale(str(spec["mesh"]), body_scale),
			# The lane's tint: what its blur ring is coloured (_lane_blur_ring).
			"color":  spec.get("color", Color(0.70, 0.70, 0.75)),
			"phase":  rng.randf() * TAU,
			"motion": rng.randf_range(0.15, 0.5) * (1.0 if rng.randf() < 0.5 else -1.0),
			# Orbital planes spread over the WHOLE sphere, by the golden angle so consecutive
			# lanes land nowhere near each other.  They used to sit in a narrow random band of
			# +-0.3 rad, which was fine when the lanes were a quarter of a unit apart in radius
			# and could not touch.  Squeezed into the band between the Dyson swarm and Mercury
			# they are a twenty-fifth of a unit apart, closer than the structures themselves
			# are wide, so what keeps them clear of one another is the angle between their
			# planes rather than the gap between their radii — the same trick the Dyson swarm
			# uses to be a shell instead of a disk.
			"incl":   fposmod(float(_infra.size()) * INFRA_PLANE_ANGLE, PI),
		})
	_update_infra(0.0)

## The highlight's colour: a light green, the palette's GOOD lifted toward white so it reads
## against the green that some of the hardware's own maps carry.
const INFRA_HIGHLIGHT: Color = Color(0.62, 1.0, 0.62)
## The line traced round a highlighted lane: a light blue, so the band reads as the orbit and the
## green as what is in it.
const INFRA_LANE_HIGHLIGHT: Color = Color(0.55, 0.78, 1.0)
## How much of the hardware's own colour the highlight lets through.
const INFRA_HIGHLIGHT_ALPHA: float = 0.55
## Segments in the line drawn round a highlighted lane.
const INFRA_RING_SEGMENTS: int = 128

static var _highlight_mat: StandardMaterial3D = null
static var _highlight_ring_mat: StandardMaterial3D = null

## Draw one orbital structure type on this body highlighted — every one of it washed light green,
## and its lane traced in a light blue line — and every other type as it is; "" for none.
## Returns whether this body has a lane for the type: the ground types have none on a rocky world,
## and those are not orbital here.
##
## The line is what makes it findable. A structure is 7 % of its body across, a few pixels from
## any distance the whole planet fits in, and before the first one is built there is nothing to
## wash at all; the lane says where they are, or will be.
##
## Both are UNSHADED, against the rule that everything here is lit by the sun alone. They are not
## part of the scene: they are the build panel pointing at it, and a pointer that goes dark on the
## night side points at nothing.
func highlight_infra(type_name: String) -> bool:
	_infra_highlight = type_name
	var found: bool = false
	for lane: Dictionary in _infra:
		var node: GeometryInstance3D = _lane_node(lane)
		if node == null:
			continue
		var on: bool = type_name != "" and str(lane["type"]) == type_name
		found = found or on
		node.material_overlay = infra_highlight_material() if on else null
		var ring: MeshInstance3D = lane.get("ring")
		if on and ring == null:
			ring = _lane_ring(lane)
			node.add_child(ring)
			lane["ring"] = ring
		if ring != null:
			ring.visible = on
	return found


## The node a lane is drawn through: its MultiMeshInstance3D.
func _lane_node(lane: Dictionary) -> GeometryInstance3D:
	return lane.get("mmi") as GeometryInstance3D


## Where a lane runs at angle `th`, in its node's frame: the curve _update_infra lays the
## structures on, without the phase that turns them along it.
func _lane_point(lane: Dictionary, th: float) -> Vector3:
	var r: float = float(lane["radius"])
	var incl: float = float(lane["incl"])
	var z: float = r * sin(th)
	return Vector3(r * cos(th), z * sin(incl), z * cos(incl))


## The line traced round a highlighted lane, built the first time that lane is highlighted.
func _lane_ring(lane: Dictionary) -> MeshInstance3D:
	var pts := PackedVector3Array()
	for k in range(INFRA_RING_SEGMENTS + 1):
		pts.append(_lane_point(lane, TAU * float(k) / float(INFRA_RING_SEGMENTS)))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "highlight_lane"
	mi.mesh = mesh
	mi.material_override = infra_highlight_ring_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The wash laid over a highlighted lane's structures, as their material_overlay: over whatever
## they are drawn with, their own materials or the lane's.
static func infra_highlight_material() -> StandardMaterial3D:
	if _highlight_mat == null:
		_highlight_mat = StandardMaterial3D.new()
		_highlight_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_highlight_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_highlight_mat.albedo_color = Color(INFRA_HIGHLIGHT, INFRA_HIGHLIGHT_ALPHA)
	return _highlight_mat


static func infra_highlight_ring_material() -> StandardMaterial3D:
	if _highlight_ring_mat == null:
		_highlight_ring_mat = StandardMaterial3D.new()
		_highlight_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_highlight_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# Mostly opaque: a one-pixel line at half strength reads as dark blue against space.
		_highlight_ring_mat.albedo_color = Color(INFRA_LANE_HIGHLIGHT, 0.85)
	return _highlight_ring_mat


## Draw each orbital-infrastructure lane on this body as its structures, or as the ring they smear
## into once its orbit is too fast to follow (SolarSystem.orbit_followable): by the lane's own
## period and by how many structures it carries, as the more identical structures share a lane
## the sooner the wagon wheel sets in.  A lane round a planet goes round in fifty to a hundred and
## seventy days, so a full one gives way between 6x and 20x, and one with a single structure on it
## between 25x and 84x.  Stopped, every lane is drawn, as the bodies are: pausing is how the player
## inspects a system the clock has blurred.
##
## Past ORBIT_BLUR_ABOVE_MULT this hid the lanes outright, as a few hundred structures smeared round
## the Sun at a thousand times real time were a bright knot that said nothing about where anything
## was.  The rings say it, so the Sun and a giant still drawn past the cutoff show them; a body that
## is a ring itself hides its lanes with it, being their parent.
##
## The structures are taken off the screen by their node's LAYERS, not its visibility: the ring
## rides the lane's node, as the line round a highlighted lane does (highlight_infra), so both are
## where the lane is and scaled as it is, and hiding the node would hide them with it.
func _sync_infra_visibility() -> void:
	_infra_visible = not _engulfed and visible
	var stopped: bool = SolarSystem.paused or SolarSystem.ui_paused
	for lane: Dictionary in _infra:
		var node: GeometryInstance3D = _lane_node(lane)
		if node == null:
			continue
		var count: int = (lane["mm"] as MultiMesh).visible_instance_count
		var drawn: bool = stopped or count <= 0 \
			or SolarSystem.orbit_followable(_lane_period_days(lane), count)
		lane["drawn"] = drawn
		node.layers = 1 if drawn else 0
		var smeared: bool = _infra_visible and not drawn
		var ring: MeshInstance3D = lane.get("blur")
		if smeared and ring == null:
			ring = _lane_blur_ring(lane)
		if ring != null:
			ring.visible = smeared
			_sync_lane_coverage(lane)


## Whether lane `lane`'s structures are drawn one by one rather than as its ring
## (_sync_infra_visibility).
static func lane_structures_drawn(lane: Dictionary) -> bool:
	return bool(lane.get("drawn", true))


## How long a lane takes to go round, in game-days.  A planet's lanes turn by "motion" a second of
## game time at the base speed (_update_infra), and a base-speed second is 1 / TIMESCALE_BASE days.
func _lane_period_days(lane: Dictionary) -> float:
	return TAU / maxf(absf(float(lane["motion"])) * SolarSystem.TIMESCALE_BASE, 1.0e-12)


## How far out a lane runs, in its node's frame.
func _lane_radius(lane: Dictionary) -> float:
	return float(lane["radius"])


## The normal of the plane a lane runs in.
func _lane_plane_normal(lane: Dictionary) -> Vector3:
	return infra_orbit_normal(float(lane["incl"]))


## A lane's blur ring: the shape its structure sweeps out going round (swept_profile) — a fin's
## band, a dish's bowl, a habitat's drum — riding the lane's own node.  Stood at the lane's start as
## _update_infra stands each one (infra_orientation), at its drawn size.  The colours of the model's
## own surfaces, side by side (swept_look), and hiding as much of what is behind it as the lane's
## structures take up of its length (_sync_lane_coverage).
func _lane_blur_ring(lane: Dictionary) -> MeshInstance3D:
	var pts := PackedVector3Array()
	for k in range(SATELLITE_RING_SEGS + 1):
		pts.append(_lane_point(lane, TAU * float(k) / float(SATELLITE_RING_SEGS)))
	var r: float = _lane_radius(lane)
	var stand: Basis = infra_orientation(Vector3(r, 0.0, 0.0), Vector3.UP) * float(lane["mscale"])
	var node: GeometryInstance3D = _lane_node(lane)
	var look: Dictionary = swept_look((lane["mm"] as MultiMesh).mesh, stand, r, node.material_override)
	var ring := MeshInstance3D.new()
	ring.name = "blur_lane"
	ring.mesh = blur_sweep_mesh(pts, _lane_plane_normal(lane), look.get("loops", []), look)
	ring.material_override = blur_ring_material()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ring)
	pair_blur_ring(ring, r)
	lane["blur"] = ring
	lane["blur_extent"] = float(look.get("extent", 0.0))
	lane["blur_count"] = -1
	_sync_lane_coverage(lane)
	return ring

## Keep a lane's ring hiding what its structures take up of its length, as their number changes.
func _sync_lane_coverage(lane: Dictionary) -> void:
	var ring: MeshInstance3D = lane.get("blur")
	if ring == null:
		return
	var count: int = (lane["mm"] as MultiMesh).visible_instance_count
	if count == int(lane.get("blur_count", -1)):
		return
	lane["blur_count"] = count
	set_blur_coverage(ring, sweep_coverage(count, float(lane.get("blur_extent", 0.0)),
		_lane_radius(lane)))


## How one orbital structure sits at `pos` in its body's local frame: up-axis outward, like a
## real satellite bus.  +Y is the radial, which is the contract the models are built to.
##
## RIGHT-HANDED, and that is the whole reason this is a function with a name rather than four
## lines inside the draw loop.  Basis(x, y, z) is right-handed when x cross y is z; built the
## other way round its determinant is -1, which is a MIRROR — and a mirrored instance transform
## reverses the effective winding of everything it draws, so the renderer culls the near faces,
## keeps the far ones, and the structure is shaded from the inside.
##
## It was wrong for every lane and showed on exactly one, because a mirrored box is a box: rod,
## cyl, flat, box, dish and ring are all symmetric enough to hide it, and the Orbital Vault is
## the only lane that draws a modelled hull.  The Dyson swarm's collectors had it too.
##
## CONTINUOUS all the way round, which is the other half of what this function is for.  The
## sideways axis is the ALONG-TRACK direction, taken from the orbit's own plane — a real
## satellite bus flies that way, and more to the point it is defined everywhere on the orbit.
##
## Built instead from a world axis it is not.  The previous version picked a reference of UP, or
## RIGHT when the structure came within 0.95 of straight overhead, and at that threshold the
## whole frame snapped about the radial axis: five of the twenty-one lanes have a steep enough
## inclination to cross it, four times an orbit, turning as much as 171 degrees in one frame.
## That is a structure visibly spinning part way round its orbit and then back.
##
## Any fixed reference has the same failure somewhere — there is no continuous non-vanishing
## tangent field on a sphere — so the fix is not a better constant but a reference that moves
## with the orbit.  The orbit normal is constant per lane and never parallel to the radial, so
## their cross product never vanishes.
##
## Pulled out here because the bug is NOT reachable through the MultiMesh it feeds: a headless
## run has no renderer, set_instance_transform keeps nothing and get_instance_transform hands
## back the identity, so an assertion made against the lanes themselves passes whatever the
## maths does.  This is the part that can actually be checked — see verify_infra_band.
static func infra_orientation(pos: Vector3, orbit_normal: Vector3) -> Basis:
	var radial: Vector3 = pos.normalized() if pos.length_squared() > 1e-9 else Vector3.UP
	var n: Vector3 = orbit_normal.normalized() if orbit_normal.length_squared() > 1e-9 \
		else Vector3.UP
	var tangent: Vector3 = n.cross(radial)
	# Only reachable if a caller hands in a normal its position does not orbit about; on a lane
	# the two are perpendicular by construction.  Fall back to something orthonormal rather than
	# normalising a zero vector into nan.
	if tangent.length_squared() < 1.0e-12:
		var ref: Vector3 = Vector3.UP if absf(radial.y) < 0.95 else Vector3.RIGHT
		tangent = radial.cross(ref)
	tangent = tangent.normalized()
	return Basis(tangent, radial, tangent.cross(radial))


## The normal of the orbital plane a lane at inclination `incl` lies in — the axis
## _update_infra's own parameterisation turns about.
static func infra_orbit_normal(incl: float) -> Vector3:
	return Vector3(0.0, -cos(incl), sin(incl))


## How many structures lane `lane_type` draws over `body`: every level of the building, not only
## level I.  It read the exact name, so an Orbital Habitat II stood in orbit undrawn, and the
## Orbital Radiator Array's levels IV and V — where a swarm's radiating is done — would have been
## invisible.  The asteroid belt counts its lanes the same way.
static func lane_count(game: Node, body: String, lane_type: String) -> int:
	var names: Array = BuildingData.tiers(lane_type)
	if names.is_empty():
		names = [lane_type]
	var n: int = 0
	for t: String in names:
		n += int(game._count_building(body, t))
	return n

## The lane a structure flies in: its building's, whatever level it is.
static func lane_type_of(building_name: String) -> String:
	return str(BuildingData.find(building_name).get("base_name", building_name))


## Poll how many of each orbital structure the planet has (throttled) and lay the visible
## instances out evenly around their lane, advancing the shared lane angle each frame.
func _update_infra(delta: float) -> void:
	# Wall-clock on purpose, unlike the motion below: this is how often the lanes re-read how
	# many structures exist, which is a UI refresh rate and should not fire a thousand times a
	# frame because the player sped the clock up.
	_infra_poll += delta
	var repoll: bool = _infra_poll >= 0.5
	if repoll:
		_infra_poll = 0.0
	var game: Node = get_tree().current_scene
	var pname: String = str(name).to_lower()
	# Freeze the orbital spin while the game is paused (counts still refresh so newly-built
	# structures appear); only advance the lane angle when the simulation is actually running.
	var running: bool = SolarSystem.solar_system_active \
		and not SolarSystem.paused and not SolarSystem.ui_paused
	# Station-keeping on the GAME clock, for the same reason the moons are: a structure in orbit
	# that holds its pace while the years tear past is the one thing on screen ignoring the speed
	# control.  speed_multiplier() is 1.0 on the base rung, so this is unchanged at 1x and runs
	# proportionally faster above it — and a lane too fast to follow is drawn as its ring rather
	# than its structures (_sync_infra_visibility), which is what bounds it.
	var sim_delta: float = delta * SolarSystem.speed_multiplier()
	# NOTHING cancels the body's scale here any more. The lanes are children of the scaled body,
	# so an instance basis of lane["mscale"] draws a structure INFRA_SIZE_FRAC of the body across
	# wherever it is — which is what keeps a lane's hardware inside the gap to the next lane,
	# since that gap scales with the body too.
	#
	# It used to divide by the scale to hold every structure at one world size on every body, so
	# that they stayed visible around the small ones. They did: around Mercury, whose radius is
	# 0.161 world units, an orbital habitat was 0.365 across — the planet was the smaller of the
	# two — and the lanes it crossed were 0.013 apart.
	for lane: Dictionary in _infra:
		var mm: MultiMesh = lane["mm"]
		if running:
			lane["phase"] = fposmod(
				float(lane["phase"]) + float(lane["motion"]) * sim_delta, TAU)
		if repoll and game and game.has_method("_count_building"):
			mm.visible_instance_count = mini(
				lane_count(game, pname, str(lane["type"])), INFRA_MAX_PER_LANE)
		var count: int = mm.visible_instance_count
		if count <= 0 or not lane_structures_drawn(lane):
			continue
		var r: float = float(lane["radius"])
		var incl: float = float(lane["incl"])
		var base: float = float(lane["phase"])
		# Constant for the lane, so it is taken once rather than per structure.
		var onormal: Vector3 = infra_orbit_normal(incl)
		for i in range(count):
			var th: float = base + TAU * float(i) / float(count)   # evenly spaced around the ring
			var z: float = r * sin(th)
			var pos := Vector3(r * cos(th), z * sin(incl), z * cos(incl))
			var ms: float = float(lane["mscale"])
			mm.set_instance_transform(i, Transform3D(
				infra_orientation(pos, onormal).scaled(Vector3(ms, ms, ms)), pos))

## World position of one slot in an orbital lane — where the `index`-th structure of `type` sits
## once the lane holds `total` of them.
##
## This is the same layout _update_infra() draws: evenly spaced around the ring, on the lane's
## live phase and inclination, so a craft flying to a reserved slot tracks it as the lane turns
## rather than aiming at where it was when the launch went up.  A lane redistributes its
## instances whenever the count changes, so the slot is exact only for the count passed in — a
## delivery reserves the position it will occupy on arrival.
##
## Falls back to the body's own position for a type this body has no lane for.
func infra_slot_world_pos(type_name: String, index: int, total: int) -> Vector3:
	# Asked before this body's first frame, the lanes do not exist yet and every slot is the
	# centre.  A save restoring a carrier in flight asks from inside Game._ready, which aimed it
	# into the middle of the Sun.  The lanes are laid out the same whenever they are built.
	if _infra.is_empty() and is_inside_tree():
		_create_infra_lanes()
	var lane_type: String = lane_type_of(type_name)
	for lane: Dictionary in _infra:
		if str(lane["type"]) != lane_type:
			continue
		var n: int = maxi(total, 1)
		var r: float = float(lane["radius"])
		var incl: float = float(lane["incl"])
		var th: float = float(lane["phase"]) + TAU * float(clampi(index, 0, n - 1)) / float(n)
		var z: float = r * sin(th)
		# Through the lane's own node, which is held at the body's whole size while it is being
		# taken apart: the slot is where the structure is drawn, not where the remnant's scale
		# would put it.
		return (lane["mmi"] as Node3D).to_global(Vector3(r * cos(th), z * sin(incl), z * cos(incl)))
	return global_position


# ── The Shkadov mirror (star only) ────────────────────────────────────────
## The one orbital structure with no lane, because it is not in orbit and there is not a fleet
## of it.
##
## A statite does not orbit: it hovers, held off the star by the pressure of the light it is
## reflecting, so it stands still over one spot on the photosphere while everything in the band
## circles past it.  And buildings.gd caps it at one ("max_count"), so what levelling it up buys
## is a WIDER mirror and not a second one — which is why this is a single MeshInstance3D built
## from a number instead of a MultiMesh lane filled from a count.
##
## That number is SolarSystem.star_mirror_coverage, the same one StarModel.shkadov_thrust_n
## turns into newtons, so the picture cannot drift from the physics — and with the sail drawn as
## a SPHERICAL CAP on a shell concentric with the star, it is not merely proportional to it: the
## cap's own area over the sphere's is exactly (1 − cos th)/2, which is the coverage the thrust
## was computed from.  What is on screen is the number, not a stand-in for it.
##
## A mirror with no coverage — none built, or the one built switched off — is a mirror furled,
## and not drawn.
##
## It is NOT hidden with the lanes past 100x.  They are hidden because a few hundred structures
## smeared round the Sun at a thousand times real time is a bright knot that says nothing about
## where anything is; the mirror does not move, so it cannot smear, and at that speed it is the
## one piece of stellar engineering still worth looking at.
##
## There is no model.  It was drawn with the lane mesh the fleet used — a stepped dish on a boom
## with a statite bus behind it — which at a hundred times its authored size was a piece of
## satellite hardware the width of a star, and whose boom reaching back towards the photosphere
## had to be solved around so it did not end up inside it.  A sail is a surface.  This one is
## built here, at the size it needs to be, which is also the only way it can be a cap rather
## than a disc.

## How far the sail flies above the photosphere, in the star's own local units — where the
## surface is at 0.5, because the body mesh is a unit-diameter sphere and the node carries the
## scale.
##
## A cap is at this distance at EVERY point of itself, rim included, which is what lets it be
## any size at all: a flat disc standing on the star has its rim further out than its centre, so
## a wide one reached up into the Dyson swarm's inner lane, and a curved sheet does not.
const MIRROR_GAP: float = 0.02
## Which side of the star it stands on.  "One side" is the only constraint the physics puts on
## it, so this is a visual choice: 35 degrees out of the ecliptic, high enough that the default
## camera — which looks down on the system — never catches the sail edge-on or loses it behind
## the star, and far enough off the pole that it still reads as standing to one side rather than
## as a cap on top.
const MIRROR_SIDE := Vector3(0.671, 0.574, 0.469)
## How finely the cap is built: rings from its pole down to its rim, and sectors around it.  It
## is rebuilt only when the coverage moves, which is when the mirror is built, retrofitted,
## idled or demolished, so this costs nothing per frame.
const MIRROR_RINGS: int = 16
const MIRROR_SECTORS: int = 64
var _mirror: MeshInstance3D = null
## The coverage the mirror is currently built at, so the mesh is rebuilt only when it moves.
## Starts negative because zero is a real value and means "furled".
var _mirror_coverage: float = -1.0

## The half-angle of sky a mirror of `coverage` subtends, in radians.
##
## A spherical cap of half-angle th covers (1 − cos th)/2 of the sky, so the half-angle a given
## coverage implies is that inverted.  This is where the two halves of the mirror meet: coverage
## is what the thrust is computed from, and this is the cap that is built from it.
##
## It needs no bound.  Coverage runs to 1.0 — the dev console and the tests drive it there — and
## a half-angle of pi is a cap that has closed into a complete shell around the star, which is
## what covering the whole sky means.  The flat disc this replaced had no such limit: its rim
## ran away to infinity as the half-angle approached a right angle, and had to be clamped.
static func mirror_half_angle(coverage: float) -> float:
	return acos(clampf(1.0 - 2.0 * clampf(coverage, 0.0, 1.0), -1.0, 1.0))

## The distance every point of the sail stands from the star's centre, in local units.
static func mirror_standoff() -> float:
	return 0.5 + MIRROR_GAP

## How wide the sail is, in local units: the radius of its rim about its own axis.  Not what it
## is drawn from — the cap carries its own size — but what "it got bigger" means as a number.
static func mirror_radius(coverage: float) -> float:
	return mirror_standoff() * sin(mirror_half_angle(coverage))

## The sail: a spherical cap of half-angle `half_angle`, on the shell at mirror_standoff(),
## centred on +Y.  Direction is left to the transform, so the mesh depends on the size alone.
##
## Wound a → c → b rather than a → b → c.  Godot's front faces are the other way round from the
## order the rings come out in, and a surface built the obvious way is a surface whose front is
## its inside: the renderer culls the faces pointing at you and keeps the ones facing away.
## That is the same mirrored-winding fault that had the orbital structures and then the belt
## shaded from the inside, reached here by index order instead of by a negative determinant.
## Settled by measurement, not by reasoning: SurfaceTool.generate_normals() uses the engine's own
## convention, and on this order it agrees with the outward normals set below.
static func mirror_cap_mesh(half_angle: float) -> ArrayMesh:
	var r: float = mirror_standoff()
	var th: float = clampf(half_angle, 0.0, PI)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in range(MIRROR_RINGS + 1):
		var t: float = th * float(i) / float(MIRROR_RINGS)
		for j in range(MIRROR_SECTORS + 1):
			var phi: float = TAU * float(j) / float(MIRROR_SECTORS)
			var dir := Vector3(sin(t) * cos(phi), cos(t), sin(t) * sin(phi))
			verts.append(dir * r)
			norms.append(dir)
			uvs.append(Vector2(float(j) / float(MIRROR_SECTORS),
				float(i) / float(MIRROR_RINGS)))
	var idx := PackedInt32Array()
	var row: int = MIRROR_SECTORS + 1
	# A ring at a pole is one point repeated, so the quad against it is a triangle and the other
	# half of it is three vertices in a line.  Left in, those are sixty-four zero-area triangles
	# at the top of every cap and another sixty-four at the bottom of a closed one - degenerate,
	# so they have no normal of their own and nothing can say which way they face.  The cap is a
	# fan at each pole instead.
	var closed: bool = th >= PI - 1.0e-9
	for i in range(MIRROR_RINGS):
		for j in range(MIRROR_SECTORS):
			var a: int = i * row + j
			var b: int = a + 1
			var c: int = b + row
			var d: int = a + row
			if i > 0:
				idx.append_array([a, c, b])
			if not (closed and i == MIRROR_RINGS - 1):
				idx.append_array([a, d, c])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## Where the sail stands, in the star's local frame: a pure rotation taking the cap's +Y axis
## onto MIRROR_SIDE.  No translation and no scale — the mesh is already built at the right
## distance and the right size, and the star's own scale is inherited through the parent, which
## is what keeps a share of the sky a share of the sky as the star swells up the giant branch.
##
## Through infra_orientation for the guarantee it carries rather than for the frame it picks:
## Basis(x, y, z) is right-handed only when x cross y is z, and a mirrored basis reverses the
## effective winding of everything it draws.  Any reference not parallel to the radial will do
## here, because the mirror holds one position for ever.
static func mirror_transform() -> Transform3D:
	return Transform3D(infra_orientation(MIRROR_SIDE, Vector3.UP), Vector3.ZERO)

## The sail's material.  No map and no self-light: a mirror is a surface, and everything in the
## system is lit by the sun and nothing else — so the face turned away from the star is black,
## which is what it would be.  The six lights of the sun's shell all sit on the photosphere,
## inside the sail's standoff, so from outside that is the only face there is to see and the
## mirror reads as a silhouette against the star it stands on.
static func mirror_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.90, 0.92, 0.96)
	m.metallic = 0.9
	m.roughness = 0.15
	# A sail has no back and no front as far as the renderer is concerned: it is one surface and
	# has to exist from both sides of itself.
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## Raise the mirror's node, hidden until there is a mirror to draw.
func _create_star_mirror() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "%s_shkadov_mirror" % name
	mi.material_override = mirror_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = mirror_transform()
	mi.visible = false
	add_child(mi)
	_mirror = mi
	_update_star_mirror()

## Follow the coverage: build the cap that coverage implies, or hide the sail when there is
## none.  Called every frame and does nothing on almost all of them — the number only moves when
## the mirror is built, retrofitted, idled or demolished.
func _update_star_mirror() -> void:
	if _mirror == null:
		return
	var cov: float = SolarSystem.star_mirror_coverage
	if cov == _mirror_coverage:
		return
	_mirror_coverage = cov
	if cov <= 0.0:
		_mirror.visible = false
		return
	_mirror.mesh = mirror_cap_mesh(mirror_half_angle(cov))
	_mirror.visible = true

# ── Stellar evolution ─────────────────────────────────────────────────────────

## Paint the Sun for the star's CURRENT AGE — which is not the calendar year once mass has been
## lifted: a lightened Sun looks younger because it is.  Colour, size and glow come from the same
## track the physics reads (StarModel.appearance_at_age), so what the player sees and what
## engulfs their planets can never disagree.
## Only called once per in-game year, so it is essentially free.
func _update_sun_appearance(current_year: int) -> void:
	if _sun_mat == null:
		return
	# appearance_at() applies the mass scalings and substitutes the other fates, so a star lifted
	# past helium ignition is drawn as what it now is — a small red dwarf, and eventually a white
	# one — rather than as a 1 M☉ star's track scaled down.
	var look: Dictionary = StarModel.appearance_at(
		SolarSystem.stellar_age(float(current_year)), SolarSystem.star_mass_msun)
	var col: Color = look["color"]
	var vis: float = maxf(float(look["visual_mult"]), SUN_MIN_VISUAL_MULT)
	scale = _sun_base_scale * vis
	_sun_mat.set_shader_parameter("base_color", sun_disc_color(col, float(look["emiss_mult"])))
	_sun_mat.set_shader_parameter("cell_scale", sun_cell_scale(float(look["visual_mult"])))
	# A white dwarf has no convecting surface and no spots: it is smooth, hot and fading.
	var dwarf: bool = StarModel.is_white_dwarf(
		SolarSystem.stellar_age(float(current_year)), SolarSystem.star_mass_msun)
	_sun_mat.set_shader_parameter("cell_contrast", SUN_DWARF_CELL_CONTRAST if dwarf else 1.0)
	_sun_mat.set_shader_parameter("spot_amount", 0.0 if dwarf else 1.0)
	_sync_sunlight(SolarSystem.sun_luminosity_lsun(float(current_year)), col)
	# The lanes ride on this node's scale, so they would follow a shrinking star inward.
	for lane: Dictionary in _infra:
		var lane_node := lane.get("mmi") as Node3D
		if lane_node != null:
			lane_node.scale = Vector3.ONE * _sun_lane_hold()
	_sort_blur_rings()


## How big the surface's cells are drawn for a star `vis` times today's Sun across: bigger stars,
## bigger cells, by the square root of the size.
static func sun_cell_scale(vis: float) -> float:
	return clampf(SUN_CELL_SCALE / sqrt(maxf(vis, 1.0e-6)), SUN_CELL_SCALE_MIN, SUN_CELL_SCALE_MAX)


## How fast the surface moves, as a multiple of its 1x rate: the game's own speed, and still when
## the game is paused.
static func sun_churn_rate(speed_mult: float, paused: bool) -> float:
	return 0.0 if paused else maxf(speed_mult, 0.0)


## Whether the game is running too fast for the surface to be followed, so it is drawn as its
## average (the shader's `blurred`, which reads no maps).  Never while paused: a paused frame is a
## still, and a still is sharp at any speed.
static func sun_blurred(speed_mult: float, paused: bool) -> bool:
	if paused:
		return false
	return SUN_LOOP_SECONDS / SUN_CELL_CYCLES < SUN_MIN_RENEW_SECONDS * maxf(speed_mult, 0.0)


## Move the surface on by a frame.  Too fast to follow, it is drawn smooth and held; when the fast
## forward ends, by slowing down or pausing, it comes back as a different surface, a random place
## in the loop, since the one it left is long gone.
func _advance_sun_surface(delta: float) -> void:
	if _sun_mat == null:
		return
	var paused: bool = SolarSystem.paused or SolarSystem.ui_paused
	var speed: float = SolarSystem.speed_multiplier()
	var blur: bool = sun_blurred(speed, paused)
	if blur != _sun_blurred:
		_sun_blurred = blur
		_sun_mat.set_shader_parameter("blurred", blur)
		if not blur:
			_sun_phase = _sun_rng.randf()
			_sun_mat.set_shader_parameter("phase", _sun_phase)
	if blur or paused:
		return
	_sun_phase = fposmod(_sun_phase + delta * sun_churn_rate(speed, paused) / SUN_LOOP_SECONDS, 1.0)
	_sun_mat.set_shader_parameter("phase", _sun_phase)


## The seamless smooth noise map the spots are read out of, made once.  The cells need no map: the
## shader works them out in 3D.  Made by FastNoiseLite in the engine, synchronously, so the first
## frame already has it; a few milliseconds, once.  A fixed seed: the Sun looks the same every run.
static func sun_spot_map() -> ImageTexture:
	if _sun_spot_map == null:
		var noise := FastNoiseLite.new()
		noise.seed = 5778
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		noise.fractal_octaves = 3
		noise.frequency = 4.0 / float(SUN_NOISE_SIZE)
		var img: Image = noise.get_seamless_image(SUN_NOISE_SIZE, SUN_NOISE_SIZE)
		img.generate_mipmaps()
		_sun_spot_map = ImageTexture.create_from_image(img)
	return _sun_spot_map


## The smallest the star is drawn, in the track's visual units (today's Sun is 1.0): about the size
## Earth is drawn at, which is what a white dwarf is.  Drawn at its true ratio to today's Sun
## (0.013) one was a fraction of a pixel across in the system view, and the system looked as if it
## had no star.  Only the drawing is held up: engulfment and everything else physical read the
## model's radius.
const SUN_MIN_VISUAL_MULT: float = 0.15
## The dimmest the disc is drawn, as a fraction of its colour.  A star whose glow is below today's
## Sun's is drawn darker by that ratio, down to this: below it a brown dwarf was black on the
## black of space.
const SUN_DISC_MIN_BRIGHTNESS: float = 0.6

## The colour the star's disc is drawn in: its own colour, darkened for a star dimmer than today's
## Sun and never brightened past it.  The material is unshaded and has no emission; the shader
## draws a cell at 1.4 times this, clipped per channel, which whitens today's cream and leaves a
## red giant red.  It used to be the colour lit by the star's own lamps with an emission of up to 16
## on top, and under the scene's linear tonemapping every channel clipped: a red giant came out
## yellow, its tip and the AGB orange, and the star after the helium flash white.
static func sun_disc_color(col: Color, emiss: float) -> Color:
	var today: float = float(StarModel.SUN_STAGES[0][3])
	var k: float = clampf(emiss / today, SUN_DISC_MIN_BRIGHTNESS, 1.0)
	return Color(col.r * k, col.g * k, col.b * k, col.a)


## The fourth root of the luminosity scales the light the planets get, capped at this.
const SUNLIGHT_LUM_POW: float = 0.25
const SUNLIGHT_MAX: float = 1.6

## Light the system in the star's colour and by its output.  The lamps are init_planets'
## (_build_sunlight), children of this node, each carrying the energy and colour it was built
## with; they used to keep those whatever the star did, so Earth looked the same under a brown
## dwarf as under the red giant.
##
## The output is compressed, because no ratio between a giant's thousands of L☉ and a white
## dwarf's thousandth can be shown as light: the fourth root takes the giant to under eight, which
## the cap holds to 1.6, and the white dwarf to about a fifth.  The colour is the star's against
## today's, scaled so its strongest channel is 1, so the light changes hue without changing
## brightness twice.  Today's Sun gives exactly 1 and the lamps' own colour, so an untouched run
## is lit as it always was.
func _sync_sunlight(lum_lsun: float, col: Color) -> void:
	var energy: float = minf(pow(maxf(lum_lsun, 0.0), SUNLIGHT_LUM_POW), SUNLIGHT_MAX)
	var today: Color = StarModel.SUN_STAGES[0][1]
	var tint := Color(col.r / maxf(today.r, 1e-6), col.g / maxf(today.g, 1e-6),
		col.b / maxf(today.b, 1e-6))
	var top: float = maxf(maxf(tint.r, tint.g), maxf(tint.b, 1e-6))
	tint = Color(tint.r / top, tint.g / top, tint.b / top)
	for c: Node in get_children():
		var lamp := c as OmniLight3D
		if lamp == null or not lamp.has_meta("base_energy"):
			continue
		var base: Color = lamp.get_meta("base_color")
		lamp.light_energy = float(lamp.get_meta("base_energy")) * energy
		lamp.light_color = Color(base.r * tint.r, base.g * tint.g, base.b * tint.b)


## What the Sun's lanes are scaled by on top of the star's own scale: nothing while the star is
## drawn at its base size or larger, and back up to that size when it is drawn smaller.
##
## The same floor the Dyson swarm has (init_planets._sun_visual_mult): the band grows with a
## swelling star but never closes in on a lightened one.  Without it a Sun lifted under about
## 0.9 M☉ drew its lanes inside the swarm's shell, and under 0.5 M☉ a few tenths of a unit out,
## with the structures on them a few thousandths of a unit across.
func _sun_lane_hold() -> float:
	return maxf(1.0, _sun_base_scale.x / maxf(scale.x, 0.0001))

# ── Planetary rings (gas giants) ──────────────────────────────────────────────

## Build a tilted, multi-band transparent annulus as a child of the planet so it
## inherits the body's position, scale and visibility automatically.  Radii in
## RING_SPECS are multiples of the planet's local mesh radius, so the rings scale
## with the planet's apparent size.
func _create_rings() -> void:
	var spec: Dictionary = RING_SPECS.get(name.to_lower(), {})
	if spec.is_empty():
		return

	var base_r: float = 0.5
	if mesh is SphereMesh:
		base_r = (mesh as SphereMesh).radius

	var inner: float = base_r * float(spec["inner"])
	var outer: float = base_r * float(spec["outer"])
	var bands: int   = int(spec["bands"])
	var base_col: Color = spec["color"]

	var verts := PackedVector3Array()
	var cols  := PackedColorArray()

	# Concentric bands, alternating a faint gap between them for a banded look.
	for b in range(bands):
		var t0: float = float(b)       / float(bands)
		var t1: float = float(b + 1)   / float(bands)
		var r0: float = lerpf(inner, outer, t0)
		# Leave a thin gap between bands (90% fill) for visible structure.
		var r1: float = lerpf(inner, outer, lerpf(t0, t1, 0.9))

		# Alpha peaks mid-ring and fades toward the inner/outer edges.
		var mid: float = (t0 + t1) * 0.5
		var fade: float = 1.0 - absf(mid - 0.5) * 2.0      # 0 at edges, 1 at centre
		var a: float = base_col.a * lerpf(0.45, 1.0, fade)
		var col := Color(base_col.r, base_col.g, base_col.b, a)

		for s in range(RING_SEGMENTS):
			var a0: float = TAU * float(s)       / float(RING_SEGMENTS)
			var a1: float = TAU * float(s + 1)   / float(RING_SEGMENTS)
			var i0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
			var o0 := Vector3(cos(a0) * r1, 0.0, sin(a0) * r1)
			var i1 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
			var o1 := Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
			# Two triangles per segment (CCW); CULL_DISABLED makes both faces draw.
			verts.append(i0); verts.append(o0); verts.append(o1)
			verts.append(i0); verts.append(o1); verts.append(i1)
			for _i in range(6):
				cols.append(col)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR]  = cols

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	# Unlit, in the vertices' colours, both faces (planet_ring.gdshader), in the swarm's shade.
	var mat := ShaderMaterial.new()
	mat.shader = RING_SHADER
	SwarmShade.track(mat)
	am.surface_set_material(0, mat)

	_rings = MeshInstance3D.new()
	_rings.mesh        = am
	_rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rings.rotation    = Vector3(deg_to_rad(float(spec["tilt_deg"])), 0.0, 0.0)
	# Its own size whatever the body has come to, if a save made it smaller first.
	_rings.scale       = Vector3.ONE / maxf(_shrink, 0.0001)
	add_child(_rings)
