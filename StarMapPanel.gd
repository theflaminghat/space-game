extends Control
class_name StarMapPanel

## A 3D map of nearby stars centred on the Sun, projected orthographically to 2D.
## Drag the mouse to rotate the view about the Sun, scroll to zoom, and click a star
## to select it.  Star positions are real (equatorial cartesian, in light-years).

## Emitted when the player clicks a star (or empty space → "").
signal star_selected(star_name: String)
## The player asked a colony of their own for its sequence data, or asked for one of the
## sequences the civilisation holds to be spliced in.  Game is the authority for both.
signal lineage_requested(world: String)
signal lineage_direct_requested(world: String, trait_id: String)
## Emitted when the player commits an interstellar colony mission to a star at a chosen
## max Lorentz factor γ (cruise speed) and max acceleration (m/s²).  Game validates
## energy + launches.
signal colonize_requested(star_name: String, gamma_max: float, accel: float)
## Fire the orbital laser at a star system (a light-speed white pulse crosses to it).
## `power` is the energy multiplier the player dialled in (≥1).
signal laser_requested(star_name: String)
## Launch `count` von Neumann berserker seeds at a star system, at a chosen max γ / acceleration
## (same flight model as a colony ship).
signal berserker_requested(star_name: String, gamma_max: float, accel: float, count: int)
## Fire `count` relativistic kinetic missiles at a star system, at a chosen max γ / acceleration.
signal missile_requested(star_name: String, gamma_max: float, accel: float, count: int)
## Send an attack fleet of `count` warships at a star system, at a chosen max γ / acceleration.  It
## takes the system for a government allied to us rather than destroying it (Game._fleet_arrives).
signal fleet_requested(star_name: String, gamma_max: float, accel: float, count: int)
## The player set how many of a weapon ("Missile", "Berserker" or "Warship") go at any system by
## default.
signal weapon_default_changed(item: String, count: int)
## Send a lightweight recon probe to a star at a chosen max γ / acceleration (like a colony
## ship, but it gathers full intel on arrival instead of settling).
signal probe_requested(star_name: String, gamma_max: float, accel: float)
## Send a crafted von Neumann Probe to seed a star.  Unlike a colony ship this one replicates
## on arrival and keeps going, so it is a decision about the whole galaxy, not one system.
signal vn_probe_requested(star_name: String, gamma_max: float, accel: float,
		mission: String)
## Transmit a diplomatic message to a detected alien system.
## kind ∈ {"contact", "ally", "war"}.
signal message_requested(star_name: String, kind: String)
## The Trade button: Game opens the trade panel for this system, where the proposal is composed.
signal trade_requested(star_name: String)

## Aim the Shkadov thruster at the selected star (see Game.aim_star_thruster).
signal thrust_aim_requested(star_name: String)

## Laser cost is a FLAT base energy, independent of distance.  Shared with Game for the cost
## readout.
const LASER_BASE_ENERGY: float = 1.0e9
## Berserker swarm cruise speed (fraction of c) — slow, but self-replicating on arrival.
const BERSERKER_BETA: float = 0.3

static func laser_energy(_dist_ly: float) -> float:
	return LASER_BASE_ENERGY

# ── Relativistic flight model (shared with Game so cost/time match what's shown) ──
# A colony ship accelerates at its chosen max acceleration `a` up to its max speed β,
# coasts, then decelerates to arrive at rest.  Over short interstellar hops a low
# acceleration may run out of distance before reaching β — then it peaks lower.  The
# energy is the ship's relativistic kinetic energy, paid twice (speed up + slow down).
const C_MS: float    = 2.998e8      # m/s
const LY_M: float    = 9.4607e15    # metres per light-year
const YEAR_S: float  = 3.1557e7     # seconds per year
## Speed is parameterised by the Lorentz factor γ (not β) for precision near c.  The cruise
## speed is capped at 99.99% c (γ ≈ 70.71) — the top of the speed slider.
const MAX_BETA:  float = 0.9999
const MAX_GAMMA: float = 70.7127   # 1 / sqrt(1 − 0.9999²)
## Standard colony-ship rest mass (kg) and the factor converting real joules to the
## game's energy units — both tuned so a near-c dash needs a built-out grid's reserves.
const SHIP_MASS: float           = 2.0e7
const ENERGY_GAME_PER_JOULE: float = 5.0e-17
## Rest-mass fractions (vs a colony ship) of the craft that share the colony flight model,
## so their relativistic-KE energy cost scales with how heavy they are.
const MISSILE_MASS_FRAC:   float = 0.15
const BERSERKER_MASS_FRAC: float = 0.02
const PROBE_MASS_FRAC:     float = 0.004
## A warship is crewed and armed, and has to stop and stay where it is going: the heaviest of them.
const FLEET_MASS_FRAC:     float = 0.4
## An attack fleet takes a system when its warships outnumber the defence there: one for the
## civilisation itself, and two for each orbital laser — the weight a defender's lasers carry
## against a raiding government's force (Game._alien_wars).
const FLEET_DEFENCE_BASE: float = 1.0
const FLEET_LASER_WEIGHT: float = 2.0

## The defence an attack fleet has to outnumber at a system with `lasers` orbital lasers: it takes
## the system with MORE warships than this.  Game decides the battle by it and the dialog says it.
static func fleet_defence(lasers: int) -> float:
	return FLEET_DEFENCE_BASE + FLEET_LASER_WEIGHT * float(maxi(lasers, 0))
## A colony seed is heavier than a survey probe — it has to carry a factory.
const VN_PROBE_MASS_FRAC:  float = 0.03

## Relativistic launch-energy for a craft of the given mass fraction, via the shared flight
## model — same speed/accel logic as a colony ship, just scaled by rest mass.
static func projectile_energy(dist_ly: float, gamma_max: float, accel: float, mass_frac: float) -> float:
	return float(plan_flight(dist_ly, gamma_max, accel)["energy"]) * mass_frac

## β (fraction of c) for a Lorentz factor γ.  Saturates to 1.0 in float for huge γ.
static func beta_from_gamma(g: float) -> float:
	return sqrt(maxf(1.0 - 1.0 / (g * g), 0.0))

## "% c" speed string for a Lorentz factor γ (shared with Game for launch/impact notices).
static func fmt_beta(g: float) -> String:
	return "%.2f%% c" % (beta_from_gamma(g) * 100.0)

## Plan a flight of `dist_ly` light-years with max Lorentz factor γ (cruise speed) and
## max acceleration `a` (m/s²): accelerate to γ, coast, decelerate to rest.  Returns the
## game-energy required, Sol-frame travel time (years), the peak β/γ actually reached,
## and whether the requested γ was hit (short hops at low accel fall short).
## ── Interstellar flights fail ─────────────────────────────────────────────────
##
## Chance per light-year, per unit of (γ−1), that a craft does not arrive.
##
## The interstellar medium is not empty: roughly one hydrogen atom per cubic centimetre, and a
## dust grain now and then. A hull crossing it sweeps that up, and every grain arrives carrying
## (γ−1)mc² — at γ=4 a microgram grain lands with the energy of a hand grenade, and the ship has
## no warning because it is arriving very nearly with its own light. So the hazard is linear in
## the distance swept and in the energy per impact, which is where the (γ−1) comes from.
##
## Calibrated so the near stars are nearly free and the swarm's 250 ly hop limit is a real
## gamble: 0.9% to Alpha Centauri at γ=4, 37% at the hop limit, 34% for a 10 ly dash at the top
## of the speed slider. The slider is the point — it was a trade of energy against travel time,
## and is now a trade against arriving at all.
##
## HERE rather than in Game, because the launch dialog has to quote it. A risk the player cannot
## see before committing is not a decision, it is a trap: the dialog already shows the speed, the
## travel time and the energy, and this is the fourth number that choice is made on.
const FLIGHT_HAZARD_PER_LY: float = 6.0e-4

## Probability in [0, 1] that a craft crossing `dist_ly` at `gamma` is lost.
static func loss_chance(dist_ly: float, gamma: float) -> float:
	var hazard: float = FLIGHT_HAZARD_PER_LY * maxf(dist_ly, 0.0) * maxf(gamma - 1.0, 0.0)
	return clampf(1.0 - exp(-hazard), 0.0, 1.0)


static func plan_flight(dist_ly: float, gamma_max: float, accel: float) -> Dictionary:
	var dist_m: float = maxf(dist_ly, 1.0e-4) * LY_M
	var a: float = maxf(accel, 1.0e-4)
	var gv: float = clampf(gamma_max, 1.0001, MAX_GAMMA)
	# Relativistic distance to reach γ from rest at constant proper accel: (c²/a)(γ−1).
	var d_accel: float = (C_MS * C_MS / a) * (gv - 1.0)
	var reaches: bool = (2.0 * d_accel) <= dist_m
	var g_peak: float
	var coast_m: float = 0.0
	if reaches:
		g_peak = gv
		coast_m = dist_m - 2.0 * d_accel
	else:
		# Distance-limited: accelerate over half the trip, decelerate over the other.
		g_peak = 1.0 + a * (dist_m * 0.5) / (C_MS * C_MS)
	var b_peak: float = beta_from_gamma(g_peak)
	# Energy is the drive's rating for the COMMANDED cruise γ (relativistic KE for the burn
	# plus the matching deceleration), so it scales smoothly with the speed slider across its
	# whole range.  Using g_peak instead made the cost plateau the moment a short/low-accel hop
	# became range-limited — the "energy stops changing near 60% c" behaviour.  Reachability
	# only affects the actual peak reached and the arrival time (see "reaches" below).
	var joules: float = 2.0 * (gv - 1.0) * SHIP_MASS * C_MS * C_MS
	var energy: float = joules * ENERGY_GAME_PER_JOULE
	# Coordinate-frame time: each constant-accel leg takes (c/a)·γ·β; plus any coast.
	var t_leg: float = (C_MS / a) * g_peak * b_peak           # one accel/decel leg
	var d_leg: float = d_accel if reaches else dist_m * 0.5   # distance of one leg
	var t_coast: float = coast_m / (b_peak * C_MS) if (coast_m > 0.0 and b_peak > 0.0) else 0.0
	var t: float = 2.0 * t_leg + t_coast
	return {
		"energy":     energy,
		"years":      t / YEAR_S,
		"peak_beta":  b_peak,
		"peak_gamma": g_peak,
		"reaches":    reaches,
		# Fractions of the total trip the accel leg occupies, for an accel→coast→decel
		# position profile (so the ship visibly speeds up then slows to arrive at rest).
		"accel_time_frac": (t_leg / t) if t > 0.0 else 0.5,
		"accel_dist_frac": (d_leg / dist_m) if dist_m > 0.0 else 0.5,
	}

## Distance fraction (0..1) covered at time fraction `tf` for a symmetric accel→coast→
## decel profile — quadratic ramps at each end (slowing into the target), linear coast.
static func flight_progress(tf: float, accel_time_frac: float, accel_dist_frac: float) -> float:
	var tfc := clampf(tf, 0.0, 1.0)
	var ta := clampf(accel_time_frac, 0.0, 0.5)
	var fa := clampf(accel_dist_frac, 0.0, 0.5)
	if ta <= 0.0:
		return tfc
	if tfc <= ta:
		return fa * (tfc / ta) * (tfc / ta)                       # accelerating
	if tfc >= 1.0 - ta:
		var r := (1.0 - tfc) / ta
		return 1.0 - fa * r * r                                   # decelerating into target
	# Coasting at constant speed.
	var span_t := 1.0 - 2.0 * ta
	return fa + (1.0 - 2.0 * fa) * ((tfc - ta) / span_t) if span_t > 0.0 else 0.5

# ── Nearby stars within ~20 ly (real coordinates, light-years, Sun at origin) ──────
const STARS: Array = [
	{"name": "Proxima Centauri", "pos": Vector3(-1.55, -1.18, -3.77), "dist": 4.25, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.122, "age": 4.85},
	{"name": "Alpha Centauri A", "pos": Vector3(-1.63, -1.36, -3.81), "dist": 4.37, "spectral": "G", "color": Color(1.0, 0.93, 0.66), "mass": 1.079, "age": 5.3},
	{"name": "Alpha Centauri B", "pos": Vector3(-1.63, -1.36, -3.81), "dist": 4.37, "spectral": "K", "color": Color(1.0, 0.8, 0.55), "mass": 0.909, "age": 5.3},
	{"name": "Barnard's Star", "pos": Vector3(-0.06, -5.94, 0.49), "dist": 5.96, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.144, "age": 10},
	{"name": "Wolf 359", "pos": Vector3(-7.50, 2.13, 0.96), "dist": 7.86, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.09, "age": 0.5},
	{"name": "Lalande 21185", "pos": Vector3(-6.52, 1.65, 4.88), "dist": 8.31, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.39, "age": 7},
	{"name": "Sirius", "pos": Vector3(-1.62, 8.13, -2.49), "dist": 8.66, "spectral": "A", "color": Color(0.82, 0.88, 1.0), "mass": 2.063, "age": 0.24},
	{"name": "Luyten 726-8", "pos": Vector3(7.54, 3.48, -2.69), "dist": 8.73, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.1, "age": 5},
	{"name": "Ross 154", "pos": Vector3(1.91, -8.66, -3.92), "dist": 9.69, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.17, "age": 0.9},
	{"name": "Ross 248", "pos": Vector3(7.37, -0.58, 7.18), "dist": 10.30, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.136, "age": 10},
	{"name": "Epsilon Eridani", "pos": Vector3(6.18, 8.28, -1.72), "dist": 10.47, "spectral": "K", "color": Color(1.0, 0.8, 0.55), "mass": 0.82, "age": 0.6},
	{"name": "Lacaille 9352", "pos": Vector3(8.46, -2.04, -6.29), "dist": 10.74, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.49, "age": 5},
	{"name": "Ross 128", "pos": Vector3(-10.98, 0.59, 0.15), "dist": 11.00, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.168, "age": 9.4},
	{"name": "61 Cygni", "pos": Vector3(6.47, -6.09, 7.14), "dist": 11.40, "spectral": "K", "color": Color(1.0, 0.8, 0.55), "mass": 0.7, "age": 6},
	{"name": "Procyon", "pos": Vector3(-4.79, 10.36, 1.04), "dist": 11.46, "spectral": "F", "color": Color(1.0, 1.0, 0.94), "mass": 1.5, "age": 1.9},
	{"name": "Epsilon Indi", "pos": Vector3(5.68, -3.17, -9.93), "dist": 11.87, "spectral": "K", "color": Color(1.0, 0.8, 0.55), "mass": 0.75, "age": 4},
	{"name": "Tau Ceti", "pos": Vector3(10.29, 5.02, -3.27), "dist": 11.91, "spectral": "G", "color": Color(1.0, 0.93, 0.66), "mass": 0.783, "age": 5.8},
	{"name": "Gliese 581", "pos": Vector3(-13.03, -15.45, -2.74), "dist": 20.40, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.31, "age": 8},
	# ── More nearby red dwarfs ────────────────────────────────────────────────
	{"name": "40 Eridani", "pos": Vector3(7.14, 14.53, -2.18), "dist": 16.34, "spectral": "K", "color": Color(1.0, 0.80, 0.55), "mass": 0.78, "age": 5.6},
	{"name": "Kapteyn's Star", "pos": Vector3(1.90, 8.87, -9.07), "dist": 12.83, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.28, "age": 11.5},
	{"name": "Lacaille 8760", "pos": Vector3(7.44, -6.80, -8.13), "dist": 12.95, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.6, "age": 5},
	{"name": "Kruger 60", "pos": Vector3(6.47, -2.75, 11.11), "dist": 13.15, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.27, "age": 5},
	# ── Local neighbourhood — more real stars within ~20 ly ───────────────────
	{"name": "Groombridge 34", "pos": Vector3(8.33, 0.67, 8.07), "dist": 11.62, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.38, "age": 8},
	{"name": "EZ Aquarii", "pos": Vector3(10.19, -3.78, -2.97), "dist": 11.27, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.11, "age": 5},
	{"name": "Struve 2398", "pos": Vector3(1.08, -5.71, 9.91), "dist": 11.49, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.33, "age": 5},
	{"name": "DX Cancri", "pos": Vector3(-6.34, 8.28, 5.26), "dist": 11.68, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.09, "age": 5},
	{"name": "YZ Ceti", "pos": Vector3(11.02, 3.61, -3.54), "dist": 12.13, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.13, "age": 3.8},
	{"name": "Luyten's Star", "pos": Vector3(-4.58, 11.42, 1.13), "dist": 12.36, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.26, "age": 9},
	{"name": "Teegarden's Star", "pos": Vector3(8.71, 8.20, 3.63), "dist": 12.50, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.09, "age": 8},
	{"name": "Gliese 1061", "pos": Vector3(5.05, 6.95, -8.44), "dist": 12.04, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.12, "age": 7},
	{"name": "SCR 1845-6357", "pos": Vector3(1.08, -5.41, -11.29), "dist": 12.57, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.07, "age": 5},
	{"name": "Van Maanen's Star", "pos": Vector3(13.69, 2.98, 1.32), "dist": 14.07, "spectral": "D", "color": Color(0.90, 0.95, 1.0), "mass": 2.6, "age": 4.493},
	{"name": "Gliese 1", "pos": Vector3(11.29, 0.27, -8.61), "dist": 14.20, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.45, "age": 10},
	{"name": "Wolf 1061", "pos": Vector3(-5.23, -12.67, -3.08), "dist": 14.05, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.29, "age": 5},
	{"name": "Wolf 424", "pos": Vector3(-13.98, -2.05, 2.24), "dist": 14.31, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.14, "age": 0.3},
	{"name": "Gliese 876", "pos": Vector3(14.15, -4.24, -3.75), "dist": 15.24, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.37, "age": 5},
	{"name": "AD Leonis", "pos": Vector3(-13.79, 6.46, 5.50), "dist": 16.19, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.42, "age": 0.3},
	{"name": "Gliese 832", "pos": Vector3(8.51, -6.32, -12.20), "dist": 16.16, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.45, "age": 5},
	{"name": "Gliese 570", "pos": Vector3(-12.83, -12.55, -7.04), "dist": 19.28, "spectral": "K", "color": Color(1.0, 0.8, 0.55), "mass": 0.8, "age": 3},
	{"name": "82 Eridani", "pos": Vector3(9.26, 11.03, -13.46), "dist": 19.71, "spectral": "G", "color": Color(1.0, 0.93, 0.66), "mass": 0.85, "age": 6},
	{"name": "Delta Pavonis", "pos": Vector3(4.28, -6.81, -18.22), "dist": 19.92, "spectral": "G", "color": Color(1.0, 0.93, 0.66), "mass": 0.99, "age": 7},
	# ── Notable exoplanet host systems (famous colonisation targets) ──────────
	{"name": "Gliese 667 C", "pos": Vector3(-3.45, -19.04, -13.54), "dist": 23.62, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.33, "age": 5},
	{"name": "TRAPPIST-1", "pos": Vector3(39.40, -9.37, -3.57), "dist": 40.66, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.089, "age": 7.6},
	{"name": "LHS 1140", "pos": Vector3(46.30, 9.19, -12.89), "dist": 48.93, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 0.18, "age": 5},
	# ── Bright naked-eye stars (tens to hundreds of ly) ───────────────────────
	{"name": "Altair", "pos": Vector3(7.68, -14.64, 2.58), "dist": 16.73, "spectral": "A", "color": Color(0.85, 0.90, 1.0), "mass": 1.79, "age": 1},
	{"name": "Vega", "pos": Vector3(3.13, -19.27, 15.68), "dist": 25.04, "spectral": "A", "color": Color(0.85, 0.90, 1.0), "mass": 2.14, "age": 0.45},
	{"name": "Fomalhaut", "pos": Vector3(21.04, -5.87, -12.42), "dist": 25.13, "spectral": "A", "color": Color(0.85, 0.90, 1.0), "mass": 1.92, "age": 0.44},
	{"name": "Pollux", "pos": Vector3(-13.23, 26.73, 15.87), "dist": 33.78, "spectral": "K", "color": Color(1.0, 0.80, 0.55), "mass": 1.91, "age": 2.202},
	{"name": "Arcturus", "pos": Vector3(-28.73, -19.32, 12.05), "dist": 36.66, "spectral": "K", "color": Color(1.0, 0.80, 0.55), "mass": 1.08, "age": 9.157},
	{"name": "Capella", "pos": Vector3(5.60, 29.29, 30.87), "dist": 42.92, "spectral": "G", "color": Color(1.0, 0.93, 0.66), "mass": 2.57, "age": 1.048},
	{"name": "Castor", "pos": Vector3(-17.37, 39.67, 26.94), "dist": 51.0, "spectral": "A", "color": Color(0.85, 0.90, 1.0), "mass": 2.2, "age": 0.37},
	{"name": "Aldebaran", "pos": Vector3(22.43, 58.38, 18.54), "dist": 65.23, "spectral": "K", "color": Color(1.0, 0.80, 0.55), "mass": 1.16, "age": 7.659},
	{"name": "Regulus", "pos": Vector3(-68.55, 36.31, 16.44), "dist": 79.3, "spectral": "B", "color": Color(0.80, 0.87, 1.0), "mass": 3.8, "age": 0.25},
	{"name": "Mizar", "pos": Vector3(-44.48, -17.06, 67.85), "dist": 82.9, "spectral": "A", "color": Color(0.85, 0.90, 1.0), "mass": 2.2, "age": 0.37},
	{"name": "Spica", "pos": Vector3(-228.52, -89.09, -48.39), "dist": 250.0, "spectral": "B", "color": Color(0.80, 0.87, 1.0), "mass": 11.4, "age": 0.0125},
	{"name": "Polaris", "pos": Vector3(4.39, 3.42, 432.96), "dist": 433.0, "spectral": "F", "color": Color(1.0, 1.0, 0.94), "mass": 5.4, "age": 0.1638},
	{"name": "Betelgeuse", "pos": Vector3(11.45, 543.31, 70.65), "dist": 548.0, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 18, "age": 0.007857},
	{"name": "Antares", "pos": Vector3(-189.65, -454.53, -244.82), "dist": 550.0, "spectral": "M", "color": Color(1.0, 0.62, 0.46), "mass": 12, "age": 0.02165},
	{"name": "Rigel", "pos": Vector3(167.74, 834.51, -122.69), "dist": 860.0, "spectral": "B", "color": Color(0.80, 0.87, 1.0), "mass": 21, "age": 0.005196},
	{"name": "Deneb", "pos": Vector3(1191.51, -1402.13, 1858.11), "dist": 2615.0, "spectral": "A", "color": Color(0.85, 0.90, 1.0), "mass": 19, "age": 0.006673},
]

# ── Procedurally-generated stars filling the home cell ────────────────────────
# In addition to the real catalogue, a set of invented stars fills the SOL CLUSTER's Voronoi
# territory from a fixed seed.  They're named procedural1, procedural2, … and are full-fledged
# stars — selectable, colonisable, and eligible to host alien civilisations — sharing the STARS
# dictionary shape.  Only those within the player's OBSERVATION RANGE (a radius from Sol that
# grows with telescopes and colonies) are resolvable; the rest stay hidden until the frontier
# reaches them.  Seed-deterministic + static, so the set is identical every session and
# consistent between the star map and Game.
#
# Nothing is placed outside the home cell.  Past its boundary the sky is the cluster shell and
# the statistical region model, which is what those systems are for — and a star nobody can
# resolve, reach or settle was never a star, only a row in an array.
#
# The count is a SAMPLE, not a census: at the modelled local density the cell holds some five
# million suns, and simulating each is neither possible nor useful.  This many puts a star within
# about 30 ly of any point in the cell and leaves no gap wider than ~70 ly, which reads as a full
# sky at every zoom the map offers — and it is as many as the draw loop can carry, now that the
# whole cell is charted from the first year rather than revealed a shell at a time.
const PROC_STAR_COUNT:   int   = 6000
const PROC_SEED:         int   = 0x57A6_5EED
## Radius the real catalogue already fills.  Procedural stars start outside it, so the invented
## ones never crowd in among the named neighbours.
const CATALOGUE_COMPLETE_LY: float = 20.0
## Placement attempts before one star is given up on.  Roughly one draw in nine survives the
## cell test and the density thinning, so this is a wide margin, not a working budget.
const PROC_PLACE_TRIES:  int   = 400

# ── Star formation ────────────────────────────────────────────────────────────
## The galaxy is not a fixed cast.  Stars die — StellarEvolution already takes them off the
## main sequence and leaves white dwarfs, neutron stars and black holes behind — and until now
## nothing replaced them, so the sky could only ever get emptier.
##
## New stars are NOT generated at runtime.  The whole future population is drawn once from the
## same seed with a BIRTH YEAR attached, and each one joins the catalogue when the clock reaches
## it.  That keeps the galaxy deterministic (the same run always sees the same sky), keeps
## generation off the frame budget entirely, and means a save restores the right stars simply by
## restoring the year.
const FUTURE_STARS:      int   = 4000
## Star formation ends here.  The Milky Way's gas reservoir is finite and is not replenished
## faster than it is locked into remnants; by ~1e14 years there is nothing left to collapse and
## the last stars ever to exist have already been born.
const STAR_FORMATION_END_YEAR: float = 1.0e14
## First year a newly-formed star can appear.  Birth years are drawn log-uniformly between the
## two bounds and then skewed early (BIRTH_SKEW > 1), so formation is fastest at the start and
## thins out across the decades rather than arriving all at once at the end.
const STAR_FORMATION_START_YEAR: float = 1.0e6
const BIRTH_SKEW:        float = 1.6
## Naked-eye / early-telescope reach, always visible.  Sized against the HOME CELL (~1 000 ly)
## rather than the old galaxy-wide catalogue: at 4 000 ly it would have revealed the entire
## neighbourhood on turn one and the observation range would have stopped meaning anything.
const PROC_BASE_RANGE_LY: float = 200.0
## [spectral, weight, base-mass M☉, colour] — weights skew heavily toward M dwarfs, as reality does.
const PROC_TYPES: Array = [
	["M", 0.74, 0.25, Color(1.0, 0.62, 0.46)],
	["K", 0.12, 0.70, Color(1.0, 0.80, 0.55)],
	["G", 0.08, 1.00, Color(1.0, 0.93, 0.66)],
	["F", 0.04, 1.40, Color(1.0, 1.00, 0.94)],
	["A", 0.02, 2.00, Color(0.85, 0.90, 1.00)],
]

## Static catalogue: the stars filling the home cell (built once per galaxy) and the currently-
## visible list = curated STARS + the home field within the observation range (rebuilt when it
## grows).  The home field is the real sky in a new game and the invented one in a save from
## before it was (see _generate_home_field), and gains newborn stars as they form.
static var _home_field:   Array = []
static var _all_stars:    Array = []
static var _all_full:     Array = []   # real + EVERY procedural star, ignoring range
static var _obs_range_ly: float = PROC_BASE_RANGE_LY
## Where Sol is now, and the year, as Game last reported them.  The resolved catalogue is built
## around these rather than around the origin, so a star under thrust carries its sky with it.
static var _sol_pos: Vector3 = Vector3.ZERO
static var _sky_year: float = STELLAR_EPOCH
## How far Sol may drift before the resolved list is rebuilt.  Small enough that the sky keeps up,
## large enough that a fast-forwarded crossing is not rebuilding it every frame — at the rate a
## Shkadov thruster actually moves a star, this is tens of millions of years apart.
const SKY_STEP_LY: float = 25.0
## Most stars the map will hold at once.  A RENDERING budget, not a claim about what is out
## there: deep in the disk a 460 ly sphere holds a hundred thousand resolvable stars, and drawing,
## ranking and picking among them costs seconds.  The nearest ones are kept, so the sky thins
## from the outside in.  Region statistics are untouched by this — they never read this list.
const MAX_RESOLVED: int = 12000
## The run's galaxy seed, mixed into every generator below.  CLUSTER_SEED and PROC_SEED remain
## the constants that give each generator its own stream; this is what makes one playthrough's
## sky different from the next.  Zero reproduces the layout every build shipped before it
## existed, so an old save that carries no seed still loads into the galaxy it was written in.
static var _galaxy_seed: int = 0
## Stars not yet born, sorted by birth year, plus how many of them have joined the catalogue.
static var _future:       Array = []
static var _born_count:   int = 0
static var _born_year:    float = 0.0
static var _stars_dirty:  bool  = true
## Farthest catalogued star (ly).  Recorded with the catalogue rather than rescanned: _draw asks
## for it every frame to normalise depth shading, and the catalogue is now thousands of entries.
static var _max_star_dist: float = 1.0
## Catalogue index → its position in the distance ordering from the REFERENCE FRAME (0 = nearest
## to whatever the map is centred on).  See STAR_BODY_BUDGET.  Rebuilt when the frame moves or
## the catalogue changes — both rare — so the renderer never sorts six thousand stars per frame,
## and a star does not gain and lose its body as the view is merely rotated or zoomed.
## Level-of-detail cuts: beyond these distances from the reference point a star draws no body
## and a cluster draws no glyph.  They replace the per-object rank arrays — see _refresh_lod_cuts.
static var _star_body_cut: float = INF
static var _cluster_glyph_cut: float = INF
## The catalogue and patch revisions the cuts were taken at, so they are redone when what they
## were measured over actually changes rather than only when the viewpoint moves.
static var _cut_cat: int = -1
static var _cut_patch: int = -1
static var _rank_ref: Vector3 = Vector3(INF, INF, INF)
## The same ordering over the cluster shell.  See CLUSTER_GLYPH_BUDGET.

## Order the catalogue by distance from `ref`, if that is not the order it is already in.
## Refresh the two level-of-detail CUTS: the distance beyond which a star gets no drawn body,
## and the distance beyond which a cluster gets no glyph.
##
## This used to build a full distance ORDERING of everything — two Array sorts with a GDScript
## lambda per comparison, across six thousand stars and eight thousand clusters — and store a
## rank per object.  Both ranks were only ever read as `rank >= BUDGET`, which is a question
## about a threshold, not about an order: the K-th nearest object's distance answers it exactly,
## and finding that needs no sort at all.  The draw loop already has each star's distance to the
## reference, so the test became a float compare instead of an array lookup.
##
## The other half is the tolerance.  The guard used to be `_rank_ref == ref` — exact equality —
## and _sync_sol_frame explicitly invalidated it whenever Sol moved, so a Shkadov thruster
## carrying the star two hundredths of a light-year redid the whole thing EVERY FRAME.
##
## Moving the reference by d can only change an object's distance by d, so a selection taken at
## the cut can only be wrong for things within d of it — objects at the very edge of the budget,
## where swapping one for another is invisible.  One per cent of the cut is far inside that, and
## in a twenty-frame run with the thruster going it brings the recomputes to zero.
static func _refresh_lod_cuts(ref: Vector3) -> void:
	var tol: float = maxf(_star_body_cut, 1.0) * 0.01
	if _cut_cat == _catalogue_version and _cut_patch == _patch_version \
			and ref.distance_squared_to(_rank_ref) < tol * tol:
		return
	_rank_ref = ref
	_cut_cat = _catalogue_version
	_cut_patch = _patch_version
	_star_body_cut = _kth_nearest(_all_stars, ref, STAR_BODY_BUDGET)
	_cluster_glyph_cut = _kth_nearest(star_clusters(), ref, CLUSTER_GLYPH_BUDGET)


## Distance from `ref` to the k-th nearest entry of `items`, or INF when there are fewer than k.
##
## A bounded insert buffer rather than a sort: the buffer holds the k smallest seen so far, and
## once it is full almost every candidate is rejected on its first comparison against the worst
## of them.  The same idiom _nearest_uncolonised and _nearest_rivals already use, and for the
## same reason — reading the front of a long list should not cost sorting the whole of it.
static func _kth_nearest(items: Array, ref: Vector3, k: int) -> float:
	if k <= 0:
		return 0.0
	if items.size() <= k:
		return INF                            # everything fits inside the budget
	var buf := PackedFloat32Array()           # the k smallest distances, largest last
	buf.resize(k)
	var n: int = 0
	var worst: float = INF
	for it: Dictionary in items:
		var d: float = ref.distance_to(it["pos"] as Vector3)
		if n == k and d >= worst:
			continue                          # cannot displace anything; the common case
		var at: int = n if n < k else k - 1
		while at > 0 and buf[at - 1] > d:
			buf[at] = buf[at - 1]
			at -= 1
		buf[at] = d
		if n < k:
			n += 1
		worst = buf[k - 1] if n == k else INF
	return worst


## name → index into all_stars(), and name → position for the cluster shell.  Both are lookups
## the DRAW loop performs for every mission and every attack, twice each; scanning a 10 000-star
## catalogue for them cost tens of millions of comparisons a second once a swarm of probes was
## in flight.  Built once with the catalogue and rebuilt only when it actually changes.
static var _name_to_idx:  Dictionary = {}
static var _cluster_pos:  Dictionary = {}
## The patch_version() _cluster_pos was built over.
static var _cluster_pos_patch: int = -1

## The complete star catalogue — real STARS + ALL procedural stars, regardless of observation
## range.  Used by Game to seed alien homeworlds, which exist whether or not the player has
## resolved their sun yet.  Every procedural entry lies in the home cell.
static func all_stars_full() -> Array:
	if _all_full.is_empty():
		if _home_field.is_empty():
			_home_field = _generate_home_field()
		_all_full = STARS.duplicate()
		_all_full.append_array(_home_field)
	return _all_full

## How far out to GENERATE sky, as opposed to how far the telescopes reach.
##
## The budget is a star count, not a radius: deep in the disk a full-reach sphere holds a hundred
## thousand stars, and generating them all to then throw nine tenths away costs seconds of freeze
## for a sky no denser on screen.  Solving the same budget for a radius instead means a crowded
## neighbourhood is generated out to less distance and an empty one out to the full reach — which
## is also the honest reading of "the map holds twelve thousand stars".
static func _chunk_reach(reach: float) -> float:
	var per_ly3: float = galactic_density(_sol_pos) * STARS_PER_LY3_PER_DENSITY * StarChunks.SAMPLE
	if per_ly3 <= 0.0:
		return reach
	var budget_r: float = pow(float(MAX_RESOLVED) / per_ly3 * 3.0 / (4.0 * PI), 1.0 / 3.0)
	return minf(reach, budget_r)


## Tell the catalogue where Sol is and what year it is.  Called from Game on the year clock and
## whenever the star moves; a big enough move rebuilds the resolved list.
## Years the clock may move before the sky is rebuilt for it.  Rebuilding on every year was
## ~25 ms a frame in fast mode, for a sky that barely changes: new stars arrive on a formation
## curve spread across decades of magnitude, so a 1 % change in the date is the soonest one can
## plausibly show up.  Actual births in the home cell mark the list dirty themselves, so they are
## never delayed by this.
static func _sky_year_step(year: float) -> float:
	return maxf(1.0, absf(year) * 0.01)


static func set_sky_frame(sol_pos: Vector3, year: float) -> void:
	if sol_pos.distance_to(_sol_pos) >= SKY_STEP_LY \
			or absf(year - _sky_year) >= _sky_year_step(year):
		# The year reaches the catalogue only through the chunk-generated stars, and all_stars()
		# asks for those only once Sol has left the origin.  While it is there, and stays there, a
		# year step rebuilds exactly the catalogue it already has — which in fast mode was every
		# frame, the sort of six thousand stars included, for nothing.  The year is still taken.
		var stays_home: bool = _sol_pos == Vector3.ZERO and sol_pos == Vector3.ZERO
		_sol_pos = sol_pos
		_sky_year = year
		if not stays_home:
			_stars_dirty = true


## The stars the player can currently resolve: the real catalogue and the home-cell field, plus
## whatever the chunk generator puts around Sol once it has left that cell — everything judged by
## its distance from where Sol IS.  Cached; rebuilt when the range changes or the star moves.
static func all_stars() -> Array:
	if _stars_dirty or _all_stars.is_empty():
		_name_to_idx.clear()   # rebuilt below, in step with the list it indexes
		if _home_field.is_empty():
			_home_field = _generate_home_field()
		var reach: float = observation_range()
		var chunk_r: float = _chunk_reach(reach)
		_all_stars = []
		# The real catalogue, star by star, where the map resolves stars at all.  Inside the home
		# cluster that is everywhere, for as long as the shell holds it, so the named neighbours
		# are never range-filtered.
		# Outside it a real star is one of its cluster's stars and loads with them.  Rigel and
		# Deneb are always out there, and Betelgeuse, Antares, Polaris and Spica as the home
		# cell's walls fall; they used to be put on the map from the first year as the only
		# resolved stars anywhere past the home cell, standing alone among clusters drawn as
		# points.
		for st: Dictionary in STARS:
			if _resolved_at(st["pos"] as Vector3, chunk_r):
				_all_stars.append(st)
		# The home-cell field, by LIVE distance: travel far enough and the old neighbourhood
		# really does fall out of range behind you.  And only while the shell holds the home
		# cluster, like its real stars above: telescopes that reach further than the shell does
		# would otherwise keep it on the map with no cluster drawn around it.
		if _home_loaded():
			for s: Dictionary in _home_field:
				if (s["pos"] as Vector3).distance_to(_sol_pos) <= reach:
					_all_stars.append(s)
		# Sky the original field never covered.  Skipped inside the home cell, which the field
		# above already owns — the two must not both populate the same volume.
		if _sol_pos.length() > 0.0:
			for s: Dictionary in StarChunks.stars_near(_sol_pos, chunk_r, _galaxy_seed, _sky_year):
				var p: Vector3 = s["pos"]
				if not in_sol_cell(p, p.length()):
					_all_stars.append(s)
		# Trim to the budget by keeping the nearest.
		if _all_stars.size() > MAX_RESOLVED:
			_all_stars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return (a["pos"] as Vector3).distance_squared_to(_sol_pos) \
					< (b["pos"] as Vector3).distance_squared_to(_sol_pos))
			_all_stars.resize(MAX_RESOLVED)
		# Measured from where Sol is, not from "dist" (its starting point): this normalises the
		# depth cue of a map drawn around Sol, and after a long drift the two part company.
		_max_star_dist = 1.0
		for i in range(_all_stars.size()):
			var sd: Dictionary = _all_stars[i]
			_name_to_idx[str(sd["name"])] = i
			_max_star_dist = maxf(_max_star_dist, (sd["pos"] as Vector3).distance_to(_sol_pos))
		_catalogue_version += 1     # _refresh_lod_cuts watches this and redoes the cuts
		_stars_dirty = false
	return _all_stars

## Whether the map resolves individual stars at `p`, for a sky built with the chunk generator
## reaching `chunk_r` around Sol.  Throughout the home cluster, whose stars are charted from the
## first year, for as long as the shell holds it; outside it, only inside the sphere the chunk
## generator fills around Sol once Sol has left its starting point.  Everywhere else a cluster is
## drawn as a cluster and its stars are counted, not placed.
##
## Reads the shell as it stands rather than asking for it: building the shell can empty this very
## catalogue (see _ensure_shell), so all_stars() must never be the thing that triggers it.  Before
## the galaxy is chosen there is no shell to be outside of.
static func _resolved_at(p: Vector3, chunk_r: float) -> bool:
	if in_sol_cell(p, p.length()):
		return _home_loaded()
	return _sol_pos.length() > 0.0 and p.distance_to(_sol_pos) <= chunk_r

## Whether the shell holds the home cluster, whose territory is the home cell.  See _resolved_at
## for why this reads the shell instead of building it.
static func _home_loaded() -> bool:
	return not _shell_built or _shell_has_home

## The real catalogue's stars that lie OUTSIDE the home cluster, for this galaxy.  They are not
## in all_stars() until stars are resolved where they are, but they are real places: a probe
## surveying the volume beside one finds it (Game._nearest_uncolonised), and a name lookup
## always does (all_stars_full).
static var _beyond_home: Array = []
static var _beyond_home_ready: bool = false
static func catalogue_beyond_home() -> Array:
	if not _beyond_home_ready:
		_beyond_home = []
		for st: Dictionary in STARS:
			var p: Vector3 = st["pos"]
			if not in_sol_cell(p, p.length()):
				_beyond_home.append(st)
		_beyond_home_ready = _home_cell_ready
	return _beyond_home

## Name → index into all_stars(), current with it.  The dictionary itself rather than a copy: it
## is cleared and refilled in place whenever the catalogue is rebuilt, so a holder keeps seeing it
## — as long as it reads all_stars() again for the list the indices point into.
static func name_index() -> Dictionary:
	all_stars()
	return _name_to_idx

## Bumped every time all_stars() is rebuilt.
##
## Anything that indexes INTO the catalogue by position has to drop its index when this moves.
## Size is not enough to detect that: the list is trimmed to MAX_RESOLVED and re-sorted by live
## distance, so Sol drifting far enough for one star to leave range as another enters rebuilds
## the whole ordering without changing the count, and every stored index then points at the
## wrong star.
static var _catalogue_version: int = 0

static func catalogue_version() -> int:
	return _catalogue_version

## The run's galaxy seed.
static func galaxy_seed() -> int:
	return _galaxy_seed

## Point every generator at a new seed and throw away everything derived from the old one: the
## cluster field, the cells that partition the tile, the stars that fill the home cell and the
## indices built over them.  Called once when a game starts or loads, before anything asks for a
## star — the whole galaxy is lazily rebuilt on the next request.
##
## What the RUN has done to the sky is dropped whatever the seed — see _reset_run_sky.  Only the
## galaxy itself, which is a pure function of the seed and seconds to generate, is kept when the
## seed has not changed.
static func set_galaxy_seed(v: int) -> void:
	_reset_run_sky()
	if v == _galaxy_seed and not _clusters.is_empty():
		set_cluster_origin(Vector3.ZERO)   # the shell and its focus back where every run starts
		return
	_seed_set = true
	_galaxy_seed = v
	_forget_galaxy()
	# Built here, as part of choosing the galaxy, rather than lazily on first use.  Everything
	# that reads the star catalogue downstream — seeding civilisations, the night sky, the first
	# von Neumann survey — depends on the home cell being known, because in_sol_cell() is what
	# admits a chunk-generated star to the catalogue at all.
	_patch_pending = false
	_ensure_shell(Vector3.ZERO)


## Throw away everything generated from the galaxy's seed and its cluster density: the tiles, the
## shell, the home cell and the stars that fill it.  Rebuilt on the next request.
static func _forget_galaxy() -> void:
	_tile_cache.clear()
	_loaded_centre = Vector2i(0x7FFFFFFF, 0x7FFFFFFF)
	_loaded_patch = []
	_shell_built = false
	_shell_centre = Vector3.ZERO
	_shell_has_home = false
	_patch_pending = true
	_clusters.clear()
	_cell_rivals.clear()
	_focus_cells.clear()
	_focus_index = -1
	_focus_safe_r = 0.0
	_slice_cache.clear()
	_slice_z = INF
	_cluster_pos.clear()
	_seed_pos.clear()
	_seed_half.clear()
	_home_cell_ready = false
	_beyond_home_ready = false
	_home_volume = 0.0
	_tile_volume = 0.0
	_sol_cell_r_in = 0.0
	_sol_cell_r_out = 0.0
	_home_field.clear()
	_rank_ref = Vector3(INF, INF, INF)
	_future.clear()
	_all_full.clear()
	_all_stars.clear()
	_name_to_idx.clear()
	_stars_dirty = true


## Seeds per tile for this run — see CLUSTER_COUNT.  A new game takes CLUSTER_COUNT; a save from
## before the clusters shrank has no "cluster_count" and keeps CLUSTER_COUNT_V1, the density its
## clusters, its home cell and the stars in that cell were named under.  Set before
## set_galaxy_seed; a change throws the generated galaxy away, so the seed builds it afresh.
static func set_cluster_count(n: int) -> void:
	n = maxi(n, 1)
	if n == _cluster_count:
		return
	_cluster_count = n
	_forget_galaxy()


static func cluster_count() -> int:
	return _cluster_count


## Forget what a run has done to the sky, for a new game or a load.
##
## These are statics, so they outlive the scene: the pause menu's way back to the start menu and
## into a save keeps them.  Loading a two-million-year save after playing on to five hundred
## million then kept every star formed in between, the later telescopes' reach and Sol where it
## had been later on — 7 972 stars against 6 536, and unborn stars to aim at.  The standing field
## and the future pool are pure functions of the seed, so the field only loses its newborns and
## the pool is re-entered from the start; Game.load_game admits what had formed by the loaded
## year, and puts the range and Sol's position back, before the loaded run is shown.
static func _reset_run_sky() -> void:
	if not _home_field.is_empty() and _born_count > 0:
		_home_field = _home_field.filter(func(s: Dictionary) -> bool: return not s.has("born"))
	_born_count = 0
	_born_year = 0.0
	_obs_range_ly = PROC_BASE_RANGE_LY
	_sol_pos = Vector3.ZERO
	_sky_year = STELLAR_EPOCH
	_sol_focus = Vector3.ZERO
	_all_stars.clear()
	_all_full.clear()
	_name_to_idx.clear()
	_stars_dirty = true


## Put the sky and the cluster patch where Sol is, at once, rather than on the next year tick.
##
## For a load: set_galaxy_seed has to run before the save is decoded, so it builds the sky about
## the origin, and a save with a drifted Sol would otherwise open — paused — on the neighbourhood
## the run started in.  set_sky_frame's step threshold is bypassed because this is a jump, not
## a drift.
static func set_sol_frame(sol_pos: Vector3, year: float) -> void:
	_sol_pos = sol_pos
	_sky_year = year
	_stars_dirty = true
	set_cluster_origin(sol_pos)

## Expand how far the player can resolve individual stars (ly from Sol).  MONOTONIC — a star,
## once in range, stays visible — so call it as telescopes/colonies push the frontier outward.
static func set_observation_range(ly: float) -> void:
	if ly > _obs_range_ly + 0.5:
		_obs_range_ly = ly
		_stars_dirty = true

## The range as set_observation_range has widened it, without the home-cell floor: what a save keeps.
static func observation_range_reached() -> float:
	return _obs_range_ly

## How far individual stars are resolved.  Floored at the home cell's own reach: everything the
## catalogue contains lies inside Sol's cluster, and that is the player's own ground — leaving
## most of it dark would have been an observation mechanic pointed at the back garden.  The
## telescope-driven range still rides above the floor, and still governs alien detection.
static func observation_range() -> float:
	return maxf(_obs_range_ly, sol_cell_reach_ly())

## Seed-deterministic invented stars across the galactic disk + bulge (same distribution the
## field uses), each a full star dict named "proceduralN".
## The stars that do not exist yet.  Same generator as the standing population, but each entry
## carries the year it forms; `age` is 0 at birth because it is born then.
static func _generate_future_stars() -> Array:
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = PROC_SEED ^ 0x5748_0000 ^ _galaxy_seed
	for i in range(FUTURE_STARS):
		# Births are spread LOGARITHMICALLY across the decades, not linearly across the span:
		# a linear draw over 1e6..1e14 puts almost everything in the final decade, which is the
		# opposite of how star formation behaves.  The skew then weights the early decades, so
		# the rate visibly declines — half the remaining stars are born in the first few
		# hundred million years and the last ones trickle in over the following trillions.
		var u: float = pow(rng.randf(), BIRTH_SKEW)
		var born: float = STAR_FORMATION_START_YEAR * pow(STAR_FORMATION_END_YEAR / STAR_FORMATION_START_YEAR, u)
		var st: Dictionary = _proc_star_at(rng, "newborn%d" % (i + 1))
		if st.is_empty():
			continue
		# _star_age_now computes age*1e9 + (year - STELLAR_EPOCH), so to make a star exactly
		# (year - born) old we store a NEGATIVE seed age.  It reads as "not yet formed" until
		# the clock passes its birth year, then ages from zero like any other star.
		st["age"] = (float(STELLAR_EPOCH) - born) / 1.0e9
		st["born"] = born
		out.append(st)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["born"]) < float(b["born"]))
	return out

## Advance the catalogue to `y`, admitting every star whose formation year has arrived.  Cheap:
## the pool is sorted, so this is a pointer walk that almost always does nothing.
##
## Returns the names admitted by THIS call.  A star that forms inside settled space is a system
## that became colonisable with nobody watching — every von Neumann lineage near it retired when
## there was nowhere left to go — so Game has to be told which ones, exactly as it is told about
## a system cleared by weapons.
static func advance_star_formation(y: float) -> Array:
	# The standing population must exist before any newborn is appended to it.  The catalogue
	# views generate it lazily only while _home_field is EMPTY, so if the first star to form
	# landed in the list first (a far-future save loaded and unpaused before anything asked for
	# a star) the 6 000 home-cell stars were never generated at all.
	if _home_field.is_empty():
		_home_field = _generate_home_field()
	if _future.is_empty():
		_future = _generate_future_stars()
	_born_year = y
	var born: Array = []
	while _born_count < _future.size() and float(_future[_born_count]["born"]) <= y:
		_home_field.append(_future[_born_count])
		born.append(str((_future[_born_count] as Dictionary)["name"]))
		_born_count += 1
	if not born.is_empty():
		_all_full.clear()      # force the catalogue views to rebuild with the new stars
		_all_stars.clear()
		_stars_dirty = true
	return born

## How many stars have yet to form, and when the next one does — for the galaxy readout.
static func pending_star_formation() -> Dictionary:
	if _future.is_empty():
		_future = _generate_future_stars()
	return {
		"pending": _future.size() - _born_count,
		"next_year": float(_future[_born_count]["born"]) if _born_count < _future.size() else -1.0,
		"ended": _born_count >= _future.size() or _born_year >= STAR_FORMATION_END_YEAR,
	}

## One procedurally-placed star inside the HOME CELL, or {} if placement failed outright.
##
## Individual stars used to be scattered across the whole 60 000 ly disk, which sounded generous
## and was in fact the opposite: of 10 000 of them, fewer than two ever fell within a thousand
## light-years of Sol, so the entire set sat past the range the map can resolve and the player
## could never reach any of it.  Everything beyond the home cell is now represented by the
## cluster shell and the statistical region model instead, and the individual catalogue fills the
## one volume it is for — Sol's own Voronoi territory.
##
## Placement is uniform in the ball that bounds the cell, rejected to the cell itself, then
## thinned by the disk's own density.  Over a thousand light-years that density is dominated by
## the scale height, so the neighbourhood comes out as a slab rather than a ball: dense along the
## galactic plane, thinning above and below it, exactly as the real sky does.
static func _proc_star_at(rng: RandomNumberGenerator, star_name: String) -> Dictionary:
	_ensure_home_cell()                # cell bounds and bisector planes
	if _sol_cell_r_out <= 0.0:
		return {}
	var dens_ref: float = _sol_density_ceiling()
	var pos: Vector3 = Vector3.ZERO
	var placed: bool = false
	for _try in range(PROC_PLACE_TRIES):
		# Uniform in the bounding ball: direction uniform on the sphere, radius as u^(1/3).
		var r: float = _sol_cell_r_out * pow(rng.randf(), 1.0 / 3.0)
		if r < CATALOGUE_COMPLETE_LY:
			continue                   # the real catalogue already fills the inner sphere
		var p: Vector3 = _proc_rand_unit(rng) * r
		if not in_sol_cell(p, r):
			continue                   # nearer to a cluster seed than to Sol — not our ground
		if rng.randf() * dens_ref > galactic_density(p):
			continue                   # thinned to the local stellar density
		pos = p
		placed = true
		break
	if not placed:
		return {}
	var t: Array = _proc_pick_type(rng.randf())
	return {
		"name": star_name, "pos": pos, "dist": pos.length(),
		"spectral": str(t[0]), "color": t[3],
		"mass": float(t[2]) * rng.randf_range(0.7, 1.3),
		"age": rng.randf_range(0.4, 9.0),
		"procedural": true,
	}

## An upper bound on galactic_density() anywhere in the home cell, used to normalise the density
## rejection.  Density peaks on the galactic plane at the smallest galactocentric radius the cell
## reaches, which is a closed form — no sampling needed.
static func _sol_density_ceiling() -> float:
	var rp: float = maxf(SOL_GC_LY - _sol_cell_r_out, 1.0)
	return exp(-rp / DISK_SCALE_LY) + 2.0 * exp(-rp / BULGE_LY)

# ── The real home cell ────────────────────────────────────────────────────────
# A new game fills Sol's cell with the real stars around the Sun, from the HYG database (the
# Hipparcos, Yale Bright Star and Gliese catalogues; David Nash, CC BY-SA 4.0 — see
# data/HYG_LICENSE.md).  tools/build_home_stars.py turns it into data/home_stars.csv: every star
# within 520 ly with a measured distance, minus the ones the curated STARS list already has, each
# with a ZAMS mass and age that put it in the phase its spectrum says it is in.
#
# The map draws the cell at the density the invented field had, PROC_STAR_COUNT over the cell's
# volume, so it is no more crowded than before.  The catalogue is brightness-limited, and each row
# carries the density it needs to be drawn at: its rank by luminosity in its 10 ly shell over the
# shell's volume.  Keeping the rows that need no more than the cell's density keeps the brightest
# stars of every shell.  Since the clusters shrank, today's cell is small enough that the catalogue
# hardly ever fills it and nearly every row inside is drawn; a save's old cell, 4.5 times the
# size, is where the thinning bites.
# Stars with a proper name, and every star within CATALOGUE_COMPLETE_LY, are kept regardless.
#
# The cell's shape comes from the galaxy seed, so which real stars are home ground differs from
# run to run; the stars themselves never do.  Outside the cell the sky is generated as before.
const HOME_STARS_PATH: String = "res://data/home_stars.csv"
## Whether the home field is the real sky.  True for every new game; a save written before the
## real sky existed has no "home_sky" and loads with the invented field its colonies and contacts
## were named in.  Set by Game before set_galaxy_seed.
static var _home_real: bool = true
## The catalogue as read from HOME_STARS_PATH: [name, pos, spectral, mass, age, need, always] per
## row.  Read once a session; only which rows the cell keeps changes with the seed.
static var _home_rows: Array = []

## Switch the home field between the real sky and the invented one.  Drops the field and everything
## built over it, so the next request builds the other; newborn stars go with it, and a load puts
## back the ones formed by the loaded year (Game.load_game) as it always has.
static func set_home_sky(real: bool) -> void:
	if real == _home_real:
		return
	_home_real = real
	_home_field.clear()
	_born_count = 0
	_born_year = 0.0
	_all_full.clear()
	_all_stars.clear()
	_name_to_idx.clear()
	_rank_ref = Vector3(INF, INF, INF)
	_stars_dirty = true

static func home_sky_real() -> bool:
	return _home_real

## The stars that fill the home cell: the real ones, or for an old save the invented ones.
static func _generate_home_field() -> Array:
	return _real_home_stars() if _home_real else _generate_procedural_stars()

## A spectral letter's colour on the map: the invented field's for M to A, and the curated list's
## for the hotter stars and white dwarfs it has.
static func spectral_color(letter: String) -> Color:
	for t: Array in PROC_TYPES:
		if str(t[0]) == letter:
			return t[3]
	match letter:
		"B": return Color(0.80, 0.87, 1.0)
		"O": return Color(0.75, 0.82, 1.0)
		"D": return Color(0.90, 0.95, 1.0)
	return Color(1.0, 0.93, 0.66)

static func _home_catalogue() -> Array:
	if not _home_rows.is_empty():
		return _home_rows
	var f := FileAccess.open(HOME_STARS_PATH, FileAccess.READ)
	if f == null:
		push_error("The home cell's star catalogue is missing: %s" % HOME_STARS_PATH)
		return _home_rows
	f.get_csv_line()                       # the header
	while not f.eof_reached():
		var c: PackedStringArray = f.get_csv_line()
		if c.size() < 9:
			continue
		_home_rows.append([c[0], Vector3(c[1].to_float(), c[2].to_float(), c[3].to_float()), c[4],
			c[5].to_float(), c[6].to_float(), c[7].to_float(), c[8] == "1"])
	return _home_rows

## The real stars in the home cell, thinned to the density the map draws it at.
static func _real_home_stars() -> Array:
	_ensure_home_cell()
	if _sol_cell_r_out <= 0.0:
		return []
	var density: float = float(PROC_STAR_COUNT) / maxf(_home_volume, 1.0)
	var out: Array = []
	for row: Array in _home_catalogue():
		var p: Vector3 = row[1]
		var r: float = p.length()
		if r > _sol_cell_r_out or not in_sol_cell(p, r):
			continue                       # not our ground: a neighbouring cluster's
		if not bool(row[6]) and float(row[5]) > density:
			continue                       # dimmer than the brightest this shell can hold
		out.append({
			"name": row[0], "pos": p, "dist": r,
			"spectral": row[2], "color": spectral_color(str(row[2])),
			"mass": row[3], "age": row[4],
		})
	return out

static func _generate_procedural_stars() -> Array:
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = PROC_SEED ^ _galaxy_seed
	var guard: int = 0
	while out.size() < PROC_STAR_COUNT and guard < PROC_STAR_COUNT * 4:
		guard += 1
		var st: Dictionary = _proc_star_at(rng, "procedural%d" % (out.size() + 1))
		if st.is_empty():
			continue
		out.append(st)
	return out

## Orthonormal galactic basis [gx→centre, gy→l=90, gz→pole] in the equatorial frame — a static
## copy of _build_galaxy's basis, so procedural stars can be distributed during static generation.
static func _galactic_basis() -> Array:
	# Derived from constants, so it is built once and handed out thereafter: galactic_density()
	# calls this on every invocation, and that now sits inside a rejection-sampling loop.
	if not _basis_cache.is_empty():
		return _basis_cache
	var gx: Vector3 = _eq_dir(GC_RA_H, GC_DEC)
	var gz: Vector3 = _eq_dir(NGP_RA_H, NGP_DEC)
	gz = (gz - gx * gz.dot(gx)).normalized()
	var gy: Vector3 = gz.cross(gx).normalized()
	_basis_cache = [gx, gy, gz]
	return _basis_cache

## Public galactic basis [gx→centre, gy→l=90, gz→pole] in the equatorial frame, so Game can
## tile its hex regions in the galactic plane rather than the tilted equatorial one.
static func galactic_basis() -> Array:
	return _galactic_basis()

static func _eq_dir(ra_h: float, dec_deg: float) -> Vector3:
	var ra: float = deg_to_rad(ra_h * 15.0)
	var dec: float = deg_to_rad(dec_deg)
	return Vector3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec)).normalized()

## Relative stellar density (~0..3) of the disk+bulge model at a Sol-relative position (ly).  Used
## by Game to weight how many colonisable stars a statistical region cell represents, so the
## galaxy's aggregate colonisation follows the real disk/arm/bulge shape rather than filling voids.
static func galactic_density(pos: Vector3) -> float:
	var basis: Array = _galactic_basis()
	var gx: Vector3 = basis[0]
	var gy: Vector3 = basis[1]
	var gz: Vector3 = basis[2]
	var rel: Vector3 = pos - gx * SOL_GC_LY               # galactocentric
	var rp: float = Vector2(rel.dot(gx), rel.dot(gy)).length()   # in-plane radius
	var zz: float = rel.dot(gz)                                   # height above the plane
	if rp > DISK_MAX_LY:
		return 0.0
	var disk: float = exp(-rp / DISK_SCALE_LY) * exp(-absf(zz) / DISK_H_LY)
	var bulge: float = 2.0 * exp(-rel.length() / BULGE_LY)
	return clampf(disk + bulge, 0.0, 3.0)

## Stars per cubic light-year per unit of galactic_density.  Calibrated so the solar
## neighbourhood (density ≈ 0.055) comes out at the observed ~0.004 stars/ly³ and the disk totals
## a few hundred billion.  Single source of truth: Game's region star counts read it from here.
const STARS_PER_LY3_PER_DENSITY: float = 0.065

## How many real stars a volume of `vol_ly3` at `pos` holds, per the density model.  The
## individually-simulated catalogue is a sparse sample of this; the clusters and the statistical
## regions carry the rest.
static func stars_in_volume(pos: Vector3, vol_ly3: float) -> float:
	return galactic_density(pos) * STARS_PER_LY3_PER_DENSITY * maxf(vol_ly3, 0.0)

## A uniformly-distributed unit direction (static so it's usable during static generation).
static func _proc_rand_unit(rng: RandomNumberGenerator) -> Vector3:
	var z: float = rng.randf_range(-1.0, 1.0)
	var t: float = rng.randf() * TAU
	var r: float = sqrt(maxf(0.0, 1.0 - z * z))
	return Vector3(r * cos(t), r * sin(t), z)

## Weighted pick from PROC_TYPES by a 0..1 roll.
static func _proc_pick_type(roll: float) -> Array:
	var total: float = 0.0
	for t: Array in PROC_TYPES:
		total += float(t[1])
	var r: float = roll * total
	var acc: float = 0.0
	for t: Array in PROC_TYPES:
		acc += float(t[1])
		if r <= acc:
			return t
	return PROC_TYPES[PROC_TYPES.size() - 1]

# ── Nearby galaxies (and the Milky Way's own centre) ───────────────────────────
# Stored as equatorial coordinates + distance; _build_galaxies() converts them to the
# same cartesian frame the stars use (x = d·cosδ·cosα, y = d·cosδ·sinα, z = d·sinδ,
# α = RA hours × 15°).  Distances in light-years.  They populate the map's outer
# decades — the first hint that "nearby" spans a hundred-million-fold range.
const GALAXIES: Array = [
	{"name": "Galactic Centre (Sgr A*)", "ra_h": 17.761, "dec_deg": -28.94, "dist": 2.6e4,  "kind": "core",   "color": Color(1.0, 0.85, 0.55)},
	{"name": "Large Magellanic Cloud",   "ra_h":  5.392, "dec_deg": -69.76, "dist": 1.63e5, "kind": "irr",    "color": Color(0.88, 0.92, 1.0)},
	{"name": "Small Magellanic Cloud",   "ra_h":  0.873, "dec_deg": -72.80, "dist": 2.0e5,  "kind": "irr",    "color": Color(0.88, 0.92, 1.0)},
	{"name": "Andromeda (M31)",          "ra_h":  0.712, "dec_deg":  41.27, "dist": 2.537e6,"kind": "spiral", "color": Color(0.80, 0.86, 1.0)},
	{"name": "Triangulum (M33)",         "ra_h":  1.564, "dec_deg":  30.66, "dist": 2.73e6, "kind": "spiral", "color": Color(0.80, 0.86, 1.0)},
	{"name": "Sculptor (NGC 253)",       "ra_h":  0.793, "dec_deg": -25.29, "dist": 1.14e7, "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "Bode's Galaxy (M81)",      "ra_h":  9.926, "dec_deg":  69.07, "dist": 1.18e7, "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "Centaurus A",              "ra_h": 13.424, "dec_deg": -43.02, "dist": 1.2e7,  "kind": "ell",    "color": Color(1.0, 0.90, 0.74)},
	{"name": "Pinwheel (M101)",          "ra_h": 14.053, "dec_deg":  54.35, "dist": 2.1e7,  "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "Whirlpool (M51)",          "ra_h": 13.498, "dec_deg":  47.20, "dist": 2.3e7,  "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "Sombrero (M104)",          "ra_h": 12.667, "dec_deg": -11.62, "dist": 2.93e7, "kind": "ell",    "color": Color(1.0, 0.90, 0.74)},
	{"name": "Virgo A (M87)",            "ra_h": 12.514, "dec_deg":  12.39, "dist": 5.35e7, "kind": "ell",    "color": Color(1.0, 0.90, 0.74)},
	# More Local Group + nearby galaxies
	{"name": "IC 10",                    "ra_h":  0.340, "dec_deg":  59.29, "dist": 2.2e6,  "kind": "irr",    "color": Color(0.88, 0.92, 1.0)},
	{"name": "Barnard's Galaxy (NGC 6822)", "ra_h": 19.750, "dec_deg": -14.80, "dist": 1.6e6, "kind": "irr", "color": Color(0.88, 0.92, 1.0)},
	{"name": "NGC 300",                  "ra_h":  0.915, "dec_deg": -37.68, "dist": 6.07e6, "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	# Nearby bright galaxies (tens of Mly)
	{"name": "Southern Pinwheel (M83)",  "ra_h": 13.617, "dec_deg": -29.87, "dist": 1.5e7,  "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "Black Eye (M64)",          "ra_h": 12.945, "dec_deg":  21.68, "dist": 1.7e7,  "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "Cetus A (M77)",            "ra_h":  2.711, "dec_deg":  -0.01, "dist": 4.7e7,  "kind": "spiral", "color": Color(0.82, 0.88, 1.0)},
	{"name": "M49",                      "ra_h": 12.497, "dec_deg":   8.00, "dist": 5.6e7,  "kind": "ell",    "color": Color(1.0, 0.90, 0.74)},
	# Distant cluster + a quasar, far out toward the horizon
	{"name": "Coma Cluster (NGC 4889)",  "ra_h": 13.002, "dec_deg":  27.98, "dist": 3.21e8, "kind": "ell",    "color": Color(1.0, 0.88, 0.78)},
	{"name": "Quasar 3C 273",            "ra_h": 12.485, "dec_deg":   2.05, "dist": 2.4e9,  "kind": "quasar", "color": Color(0.70, 0.95, 1.0)},
]

# ── The Milky Way: its shape, and named large-scale structure ─────────────────
const SOL_GC_LY:      float = 26000.0   # Sun's galactocentric distance (~8 kpc)
const DISK_SCALE_LY:  float = 9000.0    # radial scale length of the exponential disk
const DISK_MAX_LY:    float = 60000.0   # visible disk edge
const DISK_H_LY:      float = 900.0     # disk scale height (thickness)
const BULGE_LY:       float = 3500.0    # bulge scale radius (density model only; no stars are placed there)
# Galactic frame anchors (J2000): the galactic centre (Sgr A*) and the North Galactic Pole.
const GC_RA_H:   float = 17.7603
const GC_DEC:    float = -28.936
const NGP_RA_H:  float = 12.85730
const NGP_DEC:   float =  27.12825

## Named intra-galactic landmarks (clusters, nebulae) with real equatorial coords + distance —
## the mid-scale features that give the galaxy a sense of size between the nearby stars and the
## other galaxies.  kind ∈ {"cluster", "nebula"}.
const LANDMARKS_EQ: Array = [
	{"name": "Hyades",            "ra_h":  4.483, "dec_deg":  15.87, "dist":   153.0, "kind": "cluster", "color": Color(1.00, 0.95, 0.80)},
	{"name": "Pleiades (M45)",    "ra_h":  3.790, "dec_deg":  24.12, "dist":   444.0, "kind": "cluster", "color": Color(0.75, 0.85, 1.00)},
	{"name": "Beehive (M44)",     "ra_h":  8.670, "dec_deg":  19.67, "dist":   577.0, "kind": "cluster", "color": Color(0.90, 0.93, 1.00)},
	{"name": "Orion Nebula (M42)","ra_h":  5.588, "dec_deg":  -5.39, "dist":  1344.0, "kind": "nebula",  "color": Color(1.00, 0.60, 0.68)},
	{"name": "Lagoon Nebula (M8)","ra_h": 18.060, "dec_deg": -24.38, "dist":  4100.0, "kind": "nebula",  "color": Color(1.00, 0.55, 0.62)},
	{"name": "Rosette Nebula",    "ra_h":  6.538, "dec_deg":   4.95, "dist":  5200.0, "kind": "nebula",  "color": Color(1.00, 0.56, 0.62)},
	{"name": "Eagle Nebula (M16)","ra_h": 18.313, "dec_deg": -13.79, "dist":  7000.0, "kind": "nebula",  "color": Color(0.95, 0.60, 0.70)},
	{"name": "Double Cluster",    "ra_h":  2.330, "dec_deg":  57.14, "dist":  7500.0, "kind": "cluster", "color": Color(0.80, 0.87, 1.00)},
	{"name": "Carina Nebula",     "ra_h": 10.752, "dec_deg": -59.87, "dist":  8500.0, "kind": "nebula",  "color": Color(1.00, 0.60, 0.66)},
	{"name": "47 Tucanae",        "ra_h":  0.401, "dec_deg": -72.08, "dist": 13000.0, "kind": "cluster", "color": Color(1.00, 0.90, 0.78)},
	{"name": "Omega Centauri",    "ra_h": 13.446, "dec_deg": -47.48, "dist": 17000.0, "kind": "cluster", "color": Color(1.00, 0.90, 0.75)},
	{"name": "M13 (Hercules)",    "ra_h": 16.695, "dec_deg":  36.46, "dist": 22000.0, "kind": "cluster", "color": Color(1.00, 0.92, 0.80)},
]

const ROT_SENS:  float = 0.01    # radians of rotation per pixel dragged
const MIN_PITCH: float = -1.45   # ~ ±83° — stop short of gimbal flip at the poles
const MAX_PITCH: float =  1.45
const ZOOM_STEP: float = 1.12
const ZOOM_MIN:  float = 0.4
const ZOOM_MAX:  float = 80.0    # deep zoom needed: the scale spans ~10 decades of ly
const PICK_PX:   float = 16.0    # click tolerance for selecting a star
## How far the launch panel is inset from the bottom and right edges of the star map.
##
## One constant for both, so the corner stays even and the two cannot drift apart.  The panel is
## bound to those two edges and grows up and to the left, so this is the only position it has —
## everything it gains extends away from the corner.
const LAUNCH_UI_GAP: float = 10.0
## The bottom-LEFT readout: its inset from the map's left and bottom edges, and the width it
## never goes below. The width is a floor rather than the width — see _draw_info_box.
const INFO_BOX_INSET: float = 12.0
const INFO_BOX_MIN_W: float = 320.0
## Minimum width.  The wrapping info text is held to this so it cannot squeeze the panel thin,
## but a button whose label is longer — "Fire missiles…  (999 999 987 in stock)" — pushes the
## left edge further out rather than being cut off.
const LAUNCH_UI_WIDTH: float = 384.0

const FRAME_PICK_PX: float = 26.0   # right-click tolerance for landmark/galaxy reference frames
# Stars nearer than this always draw (the local catalogue); farther ones draw only when in the
# current zoom band — the perf gate that lets ~10 000 galaxy stars coexist with the neighbourhood.
## Stars this close always draw, at any zoom, ignoring the detail band.  It covers the named
## local catalogue and no more: with the procedural set now packed inside a thousand light-years,
## a wider exemption would force all four thousand of them through the draw loop at galaxy zoom.
const STAR_ALWAYS_LY: float = 90.0
## Names are decided by three things at once, because a single rule cannot hold across a map
## that runs from four light-years to the Hubble horizon on one log scale.
##
## NAME_RANGE_LY is the hard outer bound: no star past twelve light-years from the player is ever
## labelled.  That is the classic nearest-star list, Proxima out to Epsilon Indi.
##
## NAME_BAND_INNER is the part that scales.  A label is only drawn once the star has pulled far
## enough from the centre of the CURRENT VIEW to have room for it — measured as a fraction of the
## view radius, so it follows the zoom rather than a fixed distance.  Zoomed out to the galaxy the
## whole neighbourhood collapses into a speck at the origin and the names go with it, instead of
## piling into an unreadable knot on top of Sol; zoom in and they spread out and reappear.  This
## is what the flat distance cutoff got wrong: it decided WHICH stars could be named but never
## whether there was room to name them.
##
## STAR_NAME_BUDGET caps the rest.  Even inside the band the count has to be bounded, or a zoom
## that happens to frame the whole list draws all of it at once.
const NAME_RANGE_LY: float = 12.0
const NAME_BAND_INNER: float = 0.22
const STAR_NAME_BUDGET: int = 16
## Farthest a star can be and still get a drop-line to the reference plane.  Wider than the name
## range, because a line costs the eye far less than a label and the depth cue is worth having
## across the whole named neighbourhood.
const LINE_RANGE_LY: float = 25.0
# Hard render cutoff: stars farther than this from the CURRENT REFERENCE FRAME are never drawn
# (unless selected/alien/colonised), so the outer galaxy doesn't clutter the map or cost draw
# time.  Measured from the frame origin, so recentring reveals a different bubble of stars.
## Sized to the home cell, whose outer reach measures ~1 000 ly: every individually-placed star
## is inside it, so this is a bound on the draw loop rather than a horizon the player runs into.
const STAR_RENDER_MAX_LY: float = 1400.0

# ── Star clusters ─────────────────────────────────────────────────────────────
## Individual stars stop resolving past STAR_RENDER_MAX_LY, which used to leave the map simply
## empty out there.  These fill that shell: seed-generated open clusters scattered through the
## volume the player cannot see star-by-star, each a colonisable target in its own right.  You
## do not settle a star out here — you settle a cluster, and what you get is however many
## thousand suns came with it.
## Seeds per tile.  4.5 times the 1 200 it was, so every Voronoi cell owns 1/4.5 of the volume
## and is 0.6 of its old width: the home cell reaches 200–260 ly where it reached 340–390.
##
## The figure is set by the SHELL, not by the tile.  The shell is a sphere of CLUSTER_SHELL_LY,
## 0.22 of the seven-tile patch it replaced, and 5 400 a tile puts the same 8 400 clusters in it
## — so the map draws as many as it did and only the territories shrank.  Every tile the sphere
## touches is generated whole (a tile's layout is one random sequence, and stopping it at the
## sphere would make what is kept depend on where Sol is), so the cost is generation: the cold
## shell builds seven full tiles in parallel.
##
## The tile is 7.3e10 ly³.  At the Milky Way's real open-cluster density (~20 000 in the disk)
## it would hold about seventy; this is deliberately far more, because a cluster is a
## colonisation TARGET and a game running to heat death needs somewhere to go.
const CLUSTER_COUNT:   int   = 5400
## The density saves made before the clusters shrank were generated at.  A save without a
## "cluster_count" loads at this, so its clusters, its home cell and the real stars inside that
## cell are the ones its colonies and probes are named after — see set_cluster_count.
const CLUSTER_COUNT_V1: int  = 1200
## What this run generates at.  Read by the tile workers, so it is only ever changed with the
## galaxy thrown away (set_cluster_count), never while a shell is being built.
static var _cluster_count: int = CLUSTER_COUNT
## Radius of the cluster shell: the sphere about the seed of Sol's own cluster that holds every
## cluster the run can see.  Half the slab's height — the largest sphere the galactic disc holds,
## since Sol starts on the mid-plane.
##
## It used to be every cluster in the seven tiles about Sol's: a rounded hexagon from above and a
## slab edge-on, reaching 4 300–5 600 ly in the plane and 3 000 out of it.  A sphere is the same
## from every side, which is what a survey's reach is.  The landmarks follow the shell (see
## cluster_containing), so the Lagoon at 4 100 ly and the Rosette at 5 200 are off the map until
## Sol is carried towards them.
const CLUSTER_SHELL_LY: float = 3000.0
## How much further than the shell the loaded tiles reach around Sol, so that they still cover a
## sphere centred on the seed of Sol's cluster rather than on Sol itself.  Sol is never further
## from that seed than its cell reaches, a couple of hundred light-years; _ensure_shell widens
## the tiles anyway if it ever is.
const SHELL_SLACK_LY: float = 600.0
const CLUSTER_SEED:    int   = 0x0C1_5EED
## Minimum separation between ANY two seeds, Sol included, as a fraction of the edge of the cube
## each seed would own if the tile were divided evenly.  Seeds thrown down at random give
## territories that vary by a factor of fourteen — Poisson-Voronoi cells are famously uneven —
## and Sol used to be walled off by an exclusion radius of its own, which left the home territory
## five times the size of anybody else's.  Enforcing one separation for everyone turns the field
## into blue noise: still organic, but every cluster owns roughly the same volume, and Sol owns
## its share on the same terms as the rest.
##
## 0.80, and the figure is where it is because the cost of asking for more is not linear.  The
## sampler is random sequential adsorption, which jams: ask for a separation near the limit and
## the last seeds become nearly impossible to land.  Measured over a tile of 1200, with the
## spread of nearest-neighbour distances as the quality the separation is actually FOR —
##
##   frac   darts   ms    NN spread (CV)
##   0.86   40010   138   0.055
##   0.80   11410    32   0.070
##   0.75    6393    20   0.088
##   0.70    4328    14   0.107
##   0.65    3337    11   0.132
##
## — 0.86 was spending 58 % of its darts on the LAST TENTH of the seeds.  Stepping back one
## notch is four times cheaper for a spread that is still 0.07, against 0.52 for seeds thrown
## down with no separation at all; the cells stay as even as they ever needed to be.  Below
## 0.80 the cost curve has already flattened and only the regularity keeps falling, which is
## the wrong trade in the other direction.
const CLUSTER_SEP_FRAC: float = 0.80
## Thickness of the galactic slab the clusters live in — the same height as one region prism,
## so a cluster is always inside the tile that addresses it (mirrors Game.HEX_HEIGHT_LY).
const HEX_HEIGHT_LY:   float = 6000.0
## The tile's own size, mirroring Game.HEX_SIZE — a flat-top hexagon's circumradius.  Sol sits
## at the centre of its cell, so this is the reach of the player's tile in every direction.
const HEX_SIZE:        float = 2166.666667
const SQRT3:           float = 1.7320508
const HEX_INRADIUS:    float = 0.8660254 * HEX_SIZE   # flat-to-flat half-height
## Stars a cluster holds — real open clusters run from a few hundred to a few thousand.
const CLUSTER_STARS_MIN: int = 250
const CLUSTER_STARS_MAX: int = 6000
const CLUSTER_PICK_PX: float = 16.0

# ── Cluster territory (3D Voronoi) ────────────────────────────────────────────
## Every point of the player's tile belongs to whichever cluster seed sits nearest to it, so the
## seeds partition the prism into that many convex cells with no gaps and no overlap.  That cell
## IS the cluster's territory: a cluster in a sparse corner owns a lot of empty space, one wedged
## between neighbours owns very little.  The cells are built exactly, as polyhedra — see
## _build_cluster_cells — so they can be drawn as the shapes they are and not stood in for.
## Tolerance for a point sitting ON a clipping plane, in light-years.  Coordinates run to a few
## thousand ly, so this is far below anything the geometry cares about and far above the rounding
## that accumulates through a dozen successive clips.
const PLANE_EPS: float = 1.0e-6
## How many of a seed's nearest rivals the cell carver clips in sorted order before handing over
## to its exhaustive sweep.  Cells are bounded by a dozen or two planes in practice, so this is a
## wide margin — and it is only an ordering hint, never a limit on what gets considered.
const CELL_RIVALS_K: int = 48
## Half of √3, the flat-top hexagon's short-axis ratio.
const SQRT3_2: float = 0.8660254
## The home seed's name.  It addresses a cluster like any other, so it must not collide with a
## star name or with the "Cluster C-nnn" series.
const SOL_CLUSTER_NAME: String = "Sol Cluster"

# ── Tile addressing ──────────────────────────────────────────────────────────
#
# The galaxy is partitioned into flat-top hexagonal prisms — "tiles" — of circumradius HEX_SIZE
# and height HEX_HEIGHT_LY, on a lattice whose origin is the GALACTIC CENTRE rather than Sol.
# HEX_SIZE is chosen so that SOL_GC_LY is an exact multiple of it, which puts Sol dead centre of
# its own tile at the start of a run.
#
# The same addressing is what Game's statistical regions use.  It lives here, static, and Game
# calls into it, so there is exactly one implementation and the cluster shell and the region
# grid cannot drift out of alignment with each other.

## Axial (q, r) of the tile containing a Sol-relative position.
static func tile_of(pos: Vector3) -> Vector2i:
	var ax: Array = _galactic_basis()
	var rel: Vector3 = pos - (ax[0] as Vector3) * SOL_GC_LY   # measured from the galactic centre
	var gpx: float = rel.dot(ax[0] as Vector3)
	var gpy: float = rel.dot(ax[1] as Vector3)
	return hex_round((2.0 / 3.0 * gpx) / HEX_SIZE,
		(-1.0 / 3.0 * gpx + SQRT3 / 3.0 * gpy) / HEX_SIZE)

## Sol-relative centre of tile (q, r).
static func tile_center(t: Vector2i) -> Vector3:
	var ax: Array = _galactic_basis()
	var lx: float = HEX_SIZE * (1.5 * float(t.x))
	var ly: float = HEX_SIZE * (SQRT3 / 2.0 * float(t.x) + SQRT3 * float(t.y))
	return (ax[0] as Vector3) * (SOL_GC_LY + lx) + (ax[1] as Vector3) * ly

## The six tiles sharing an edge with `t`, in axial order.
static func tile_neighbours(t: Vector2i) -> Array:
	var out: Array = []
	for d: Vector2i in [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
			Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]:
		out.append(t + d)
	return out

## Round fractional axial coordinates to the nearest hex, via cube rounding.
static func hex_round(q: float, r: float) -> Vector2i:
	var x: float = q
	var z: float = r
	var y: float = -x - z
	var rx: float = round(x)
	var ry: float = round(y)
	var rz: float = round(z)
	var dx: float = absf(rx - x)
	var dy: float = absf(ry - y)
	var dz: float = absf(rz - z)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(int(rx), int(rz))


static var _basis_cache: Array = []
static var _clusters: Array = []
## Total volume of the player's tile (ly³), summed from the cells themselves so the reported
## shares add up to exactly 100%.
static var _tile_volume: float = 0.0
## The home cell, cached for the star generator.  _sol_cell_r_in is the radius that is certainly
## inside it (half the distance to the nearest other seed), _sol_cell_r_out the radius that
## certainly contains it, and the two arrays are the bisector half-spaces that bound it:
## a point p is in the home cell exactly when p·s ≤ |s|²/2 for every other seed s.
static var _sol_cell_r_in:  float = 0.0
static var _sol_cell_r_out: float = 0.0
static var _seed_pos:  PackedVector3Array = PackedVector3Array()
static var _seed_half: PackedFloat32Array = PackedFloat32Array()
## Which rivals actually bound each carved cell — everything else is redundant, so the slice
## only has to clip against these.  Keyed by index into star_clusters(), not a parallel array:
## only the focus is carved, so the indices are sparse.
static var _cell_rivals: Dictionary = {}
## The carved cells, index into star_clusters() -> faces.  Only Sol's own cell and the ones
## bordering it are carved; the rest of the patch is drawn as points and needs no geometry.
static var _focus_cells: Dictionary = {}
## Index of Sol's own cluster, and the position the focus is taken from.
static var _focus_index: int = -1
static var _sol_focus: Vector3 = Vector3.ZERO
## Radius around the focus seed inside which Sol is certainly still in the same cell: half the
## distance to its nearest rival.  A point nearer to its own seed than that cannot be nearer to
## any other, so the expensive check is skipped entirely while Sol is well inside its cluster.
static var _focus_safe_r: float = 0.0
## Last computed cross-section (see cluster_slice) and the height it was cut at.
static var _slice_cache: Array = []
static var _slice_z: float = INF
## The streamed shell: the tile its centre is in, the tiles held to cover it, and each held
## tile's generated clusters.  A tile is generated when the shell first reaches it and evicted
## when it stops doing so.
static var _loaded_centre: Vector2i = Vector2i(0x7FFFFFFF, 0x7FFFFFFF)
static var _loaded_patch: Array = []
static var _tile_cache: Dictionary = {}
## The shell's centre — the seed of the cluster Sol was in when it was built — and whether it
## has been built for this galaxy at all.  A flag rather than "is _clusters empty", because a
## shell can be built and hold nothing, and that must not rebuild on every star_clusters().
static var _shell_centre: Vector3 = Vector3.ZERO
static var _shell_built: bool = false
## Whether the shell holds the home cluster.  The home cell's stars are listed only while it does.
static var _shell_has_home: bool = false
## Whether the run has said which galaxy this is.  Panels are built before start_new_game picks
## the seed, and whatever they asked for generated the whole seven-tile patch against seed 0 —
## which was then thrown away and built again the moment the real seed arrived.  That doubling
## was most of the scene-load cost: 5.9 s of generation for 14 tiles' worth of a 7-tile patch.
static var _seed_set: bool = false
## Set by set_galaxy_seed so the patch is built as part of choosing the galaxy, not lazily on
## first use.  The home cell's bisectors are what in_sol_cell() filters the star catalogue
## against, so anything that reads the catalogue before the clusters exist — seeding
## civilisations, the night sky, the first von Neumann survey — sees a galaxy of sixty
## hand-catalogued stars and nothing else.
static var _patch_pending: bool = false
## Bumped whenever the patch changes, so callers holding an index or a name map can tell.
static var _patch_version: int = 0
## Bumped whenever the focus set is recarved.  The shell now moves with every cluster crossing,
## so the two move together; kept apart because what it guards is WHICH clusters are drawn in
## full, and that is the focus, whatever re-centres it.
static var _focus_version: int = 0

## How many times the shell has been rebuilt.  Anything that indexes clusters by name or
## position has to drop its index when this moves.
static func patch_version() -> int:
	return _patch_version

## Every cluster in the shell: the sphere of CLUSTER_SHELL_LY about the seed of Sol's own cluster.
##
## STREAMED, not global.  Each hex tile generates its own clusters, deterministically from its
## axial coordinates, and the shell is cut from the tiles it reaches.  It follows Sol: when the
## Shkadov thruster carries Sol into another cluster the sphere is re-centred on that one's seed,
## and tiles it stops reaching are evicted, to regenerate identically if it ever reaches them
## again.  In tile order, then generation order, so an index is stable for as long as the shell.
##
## Both the map and Game read this, so they always agree on what exists.
static func star_clusters() -> Array:
	if not _shell_built:
		_ensure_shell(_sol_focus)
	return _clusters


## The centre of the shell — the seed of the cluster Sol was in when it was last built.
static func shell_centre() -> Vector3:
	star_clusters()
	return _shell_centre


## Keep the shell around the cluster `pos` is in.  Called by Game whenever Sol moves; cheap and
## idempotent while Sol stays inside one cluster.
static func set_cluster_origin(pos: Vector3) -> void:
	# Called on every tick that Sol moves, so the common case has to be free.  Inside the safe
	# radius nothing can have changed — see _focus_safe_r — and this returns after one distance
	# test.  Without it the full check is 8 400 distances, and a crossing re-centres the shell.
	if _focus_index >= 0 and _focus_index < _clusters.size():
		if pos.distance_squared_to(_clusters[_focus_index]["pos"] as Vector3) \
				< _focus_safe_r * _focus_safe_r:
			_sol_focus = pos
			return
	# The shell is centred on the seed of Sol's own cluster, so it moves exactly when Sol crosses
	# into another one: the sphere is re-centred on the new seed, the tiles it now reaches are
	# generated, and the focus is recarved with it.
	var moved_cell: bool = _focus_index < 0 or _nearest_seed_changed(pos)
	_sol_focus = pos
	if moved_cell:
		_ensure_shell(pos)


## Whether `p` has left the cell the focus is currently on.
static func _nearest_seed_changed(p: Vector3) -> bool:
	if _focus_index < 0 or _focus_index >= _clusters.size():
		return true
	var here: float = (_clusters[_focus_index]["pos"] as Vector3).distance_squared_to(p)
	for i in range(_clusters.size()):
		if (_clusters[i]["pos"] as Vector3).distance_squared_to(p) < here:
			return true
	return false


## The tile the shell's centre is in.
static func loaded_tile() -> Vector2i:
	return _loaded_centre


## The tiles currently generated: every one that comes within CLUSTER_SHELL_LY + SHELL_SLACK_LY of
## where Sol was when the shell was last built, in sorted order.
static func loaded_tiles() -> Array:
	return _loaded_patch.duplicate()


## The loaded cluster whose territory holds `p` (measured from the origin, ly), or {} when no
## loaded cluster does: `p` is outside the shell, or above or below the slab the clusters fill,
## where there is no cluster at all — a globular in the halo is one of those.
##
## Its territory is its Voronoi cell, so the owner is the nearest seed.  Only seeds in the shell
## are weighed: within about one cell of its surface the true owner can be a seed beyond it, and
## this then names the nearest one inside instead.  A walk over every seed in the shell, so for
## occasional questions (a few landmarks once per shell), not per star per frame.
static func cluster_containing(p: Vector3) -> Dictionary:
	var gz: Vector3 = _galactic_basis()[2]
	if absf(p.dot(gz)) > HEX_HEIGHT_LY * 0.5:
		return {}
	var all_cl: Array = star_clusters()
	if not _shell_built \
			or p.distance_squared_to(_shell_centre) > CLUSTER_SHELL_LY * CLUSTER_SHELL_LY:
		return {}
	var best: Dictionary = {}
	var best_d2: float = INF
	for cl: Dictionary in all_cl:
		var d2: float = (cl["pos"] as Vector3).distance_squared_to(p)
		if d2 < best_d2:
			best_d2 = d2
			best = cl
	return best


## One tile's clusters, whether or not the shell holds it — for names that outlive the shell.
static func tile_clusters(t: Vector2i) -> Array:
	return _tile_cache[t] if _tile_cache.has(t) else _generate_tile(t)


## Every tile whose prism comes within `r` of `pos` (Sol-relative, ly), sorted.
static func tiles_within(pos: Vector3, r: float) -> Array:
	var ax: Array = _galactic_basis()
	var gx: Vector3 = ax[0]
	var gy: Vector3 = ax[1]
	var gz: Vector3 = ax[2]
	var out: Array = []
	# Above or below the slab, the reach left in the plane is what is left of r after climbing
	# back to its face.
	var dz: float = maxf(absf(pos.dot(gz)) - HEX_HEIGHT_LY * 0.5, 0.0)
	if dz > r:
		return out
	var r_in: float = sqrt(r * r - dz * dz)
	var p2 := Vector2(pos.dot(gx), pos.dot(gy))
	var own: Vector2i = tile_of(pos)
	# A tile k steps away has its centre at least 1.5·k·HEX_SIZE from the centre of pos's own,
	# and pos and the far tile's nearest point are each within HEX_SIZE of their centres.
	var rings: int = ceili((r_in + 2.0 * HEX_SIZE) / (1.5 * HEX_SIZE))
	for dq in range(-rings, rings + 1):
		for dr in range(maxi(-rings, -dq - rings), mini(rings, -dq + rings) + 1):
			var t := own + Vector2i(dq, dr)
			var c: Vector3 = tile_center(t)
			if _hex_dist(p2 - Vector2(c.dot(gx), c.dot(gy))) <= r_in:
				out.append(t)
	out.sort()
	return out


## Distance from `q` to a flat-top hexagon of circumradius HEX_SIZE about the origin; 0 inside.
static func _hex_dist(q: Vector2) -> float:
	# Symmetric about both axes, so fold into the first quadrant: its boundary there is the slant
	# from the corner (R, 0) to (R/2, inradius) and the flat top from there back to the axis.
	var a := Vector2(absf(q.x), absf(q.y))
	if a.y <= HEX_INRADIUS and SQRT3 * a.x + a.y <= SQRT3 * HEX_SIZE:
		return 0.0
	var v0 := Vector2(HEX_SIZE, 0.0)
	var v1 := Vector2(HEX_SIZE * 0.5, HEX_INRADIUS)
	var v2 := Vector2(0.0, HEX_INRADIUS)
	return minf(a.distance_to(Geometry2D.get_closest_point_to_segment(a, v0, v1)),
		a.distance_to(Geometry2D.get_closest_point_to_segment(a, v1, v2)))


## Make sure the shell is the sphere about the seed of the cluster `pos` is in.
static func _ensure_shell(pos: Vector3) -> void:
	if not _seed_set:
		return                      # the galaxy is not chosen yet; generating now is wasted work
	# Tiles about Sol, with slack: the sphere is centred on a seed near Sol, not on Sol.
	var tiles: Array = tiles_within(pos, CLUSTER_SHELL_LY + SHELL_SLACK_LY)
	_hold_tiles(tiles)
	# The seed nearest Sol, looked for in the tiles within the slack first: a seed found there is
	# nearer than anything in a tile further out.  Sol's own tile and perhaps a neighbour, rather
	# than all seven.
	var centre: Vector3 = pos
	var best: float = INF
	for pass_tiles: Array in [tiles_within(pos, SHELL_SLACK_LY), tiles]:
		for t: Vector2i in pass_tiles:
			for c: Dictionary in (_tile_cache[t] as Array):
				var d2: float = (c["pos"] as Vector3).distance_squared_to(pos)
				if d2 < best:
					best = d2
					centre = c["pos"]
		if best <= SHELL_SLACK_LY * SHELL_SLACK_LY:
			break
	if best == INF:
		# Nothing in reach: Sol has been carried out of the disc, where there are no clusters.
		# The shell is empty, and stays the same empty shell however far Sol goes — this runs on
		# every tick while there is no focus, and must not rebuild anything each time.
		if _shell_built and _clusters.is_empty():
			return
	var need: Array = tiles_within(centre, CLUSTER_SHELL_LY)
	var short: bool = false
	for t: Vector2i in need:
		if not tiles.has(t):
			tiles.append(t)
			short = true
	if short:
		# Sol further from its seed than the slack: widen the tiles rather than trim the sphere.
		tiles.sort()
		_hold_tiles(tiles)
	if _shell_built and centre == _shell_centre:
		return
	var was_built: bool = _shell_built
	var had_home: bool = _shell_has_home
	_shell_built = true
	_shell_centre = centre
	_loaded_centre = tile_of(centre)
	_shell_has_home = false
	# Cut from the tiles the sphere reaches, in sorted tile order, so the list is a function of
	# the centre alone and not of which tiles happened to be held.
	_clusters = []
	var r2: float = CLUSTER_SHELL_LY * CLUSTER_SHELL_LY
	for t: Vector2i in need:
		for c: Dictionary in (_tile_cache[t] as Array):
			if (c["pos"] as Vector3).distance_squared_to(centre) <= r2:
				_clusters.append(c)
				if bool(c.get("is_home", false)):
					_shell_has_home = true
	_slice_cache = []
	_slice_z = INF
	_patch_version += 1
	_build_cluster_cells()
	# The star catalogue lists the home cell's stars only while the shell holds the home cluster
	# (see _resolved_at), so it is rebuilt when that changes — and on the first shell, which
	# decides it.  The home cell itself comes from the home tile and never moves.
	#
	# The two used to be generated in one go, so the dependency never showed.  With generation
	# deferred until the galaxy seed is known, the catalogue could be built first and keep a
	# home field of zero stars: all_stars() returned the sixty hand-catalogued ones and nothing
	# else, and the sky, the VN swarm and the civilisations seeded into it all followed it down.
	if not was_built or had_home != _shell_has_home:
		_all_full.clear()
		_all_stars.clear()
		_stars_dirty = true


## Hold exactly `tiles` in the cache: evict the rest, and generate the missing ones.
static func _hold_tiles(tiles: Array) -> void:
	_loaded_patch = tiles.duplicate()
	# Evict anything the shell no longer reaches: a tile left behind costs memory and would
	# otherwise accumulate for the whole length of a run that keeps moving.
	var keep: Dictionary = {}
	for t: Vector2i in tiles:
		keep[t] = true
	for t: Vector2i in (_tile_cache.keys() as Array):
		if not keep.has(t):
			_tile_cache.erase(t)
	# The tiles not already held are generated IN PARALLEL.
	#
	# A cold shell is seven full tiles of rejection sampling, on the thread that also has to draw
	# the first frame.  _generate_tile is a pure function of the tile and the galaxy seed: its
	# own RandomNumberGenerator, constants, and the galactic basis, which is warmed below so no
	# worker races to fill the lazy cache.  Nothing it touches is shared and nothing it writes is
	# read until every task is done, so the tiles come out bit-for-bit what generating them one
	# after another gives — which is what verify_tile_threads checks, because a generator that is
	# only MOSTLY deterministic would be worse than a slow one.
	var want: Array = []
	for t: Vector2i in tiles:
		if not _tile_cache.has(t):
			want.append(t)
	if want.size() > 1:
		_galactic_basis()                  # fill the lazy cache on this thread, before the workers
		_gen_want = want
		_gen_out = []
		_gen_out.resize(want.size())
		# High priority: a low-priority group gets about a third of the pool, which on twelve
		# threads ran the seven tiles three at a time — 388 ms of wall time against 229 with all
		# seven at once.  The main thread is blocked waiting either way.
		var gid: int = WorkerThreadPool.add_group_task(
			_gen_tile_task, want.size(), -1, true, "cluster tiles")
		WorkerThreadPool.wait_for_group_task_completion(gid)
		for i in range(want.size()):
			_tile_cache[want[i] as Vector2i] = _gen_out[i]
		_gen_want = []
		_gen_out = []
	for t: Vector2i in tiles:
		if not _tile_cache.has(t):
			_tile_cache[t] = _generate_tile(t)


## One tile's clusters, dart-thrown into its hexagonal prism.
##
## Deterministic from the galaxy seed and the tile's own coordinates, so a tile regenerates
## identically however many times it is entered and left, and two tiles never share a layout.
## Tiles handed to the worker pool, and where each one's result goes.  Written only by
## _hold_tiles before the tasks start and read only after they have all finished, so the
## workers share nothing but the index they were given.
static var _gen_want: Array = []
static var _gen_out: Array = []

## One tile, on whichever thread the pool picked.
static func _gen_tile_task(i: int) -> void:
	_gen_out[i] = _generate_tile(_gen_want[i] as Vector2i)


static func _generate_tile(t: Vector2i) -> Array:
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = CLUSTER_SEED ^ _galaxy_seed ^ (t.x * 0x9E3779B1) ^ (t.y * 0x85EBCA6B)
	var basis: Array = _galactic_basis()
	var gx: Vector3 = basis[0]
	var gy: Vector3 = basis[1]
	var gz: Vector3 = basis[2]
	var half_h: float = HEX_HEIGHT_LY * 0.5
	var centre: Vector3 = tile_center(t)
	# Sol's own neighbourhood is a cluster like any other, seeded at the ORIGIN — the place the
	# run started, which is a fixed point in the galaxy whatever the thruster does to Sol
	# afterwards.  Without it the partition would hand that ground to whichever cluster happened
	# to be nearest, which is wrong twice over: it is already settled, and it is the one piece of
	# the shell the player can see star by star.  It draws no glyph (the Sun is painted there)
	# but it owns territory and reports it like the rest.
	# Every seed carries the MEAN cell volume of its tile up front.  Only the focus is carved,
	# so most clusters never get an exact figure — and the volume is what sizes a cluster's
	# alien population, so a missing one silently emptied the whole shell of inhabitants.
	# The estimate is a good one by construction: CLUSTER_SEP_FRAC packs the seeds as blue
	# noise precisely so that every cell owns roughly the same volume.  _build_cluster_cells
	# overwrites it with the true figure for the cells it carves.
	var mean_vol: float = (1.5 * SQRT3 * HEX_SIZE * HEX_SIZE * HEX_HEIGHT_LY) \
		/ float(maxi(_cluster_count, 1))
	var home_tile: bool = t == tile_of(Vector3.ZERO)
	if home_tile:
		out.append({
			"name":     SOL_CLUSTER_NAME,
			"pos":      Vector3.ZERO,
			"lp":       Vector3.ZERO,
			"dist":     0.0,
			"stars":    0,
			"is_cluster": true,
			"is_home":  true,
			"tile":     t,
			"volume":   mean_vol,
			"color":    Color(1.00, 0.92, 0.70),
		})
	var sep: float = CLUSTER_SEP_FRAC * pow(
		(1.5 * SQRT3 * HEX_SIZE * HEX_SIZE * HEX_HEIGHT_LY) / float(_cluster_count), 1.0 / 3.0)
	var sep_sq: float = sep * sep
	var inv: float = 1.0 / sep
	# The seeds placed so far, bucketed by a flat grid of separation-sized cells over the tile's
	# bounding box, so a dart is only compared against the 27 cells around it.  Each cell is the
	# head of a list threaded through `nxt`.  Flat packed arrays rather than a dictionary of
	# buckets: this is the innermost loop of the generator, run about ten times per seed, and the
	# dictionary — a Vector3i key built and hashed per cell, and a bucket array copied on every
	# insert — was most of its cost.  Any seed within `sep` sits in one of the 27 cells either
	# way, so which darts are kept is exactly what it was.
	var nx: int = int(2.0 * HEX_SIZE * inv) + 1
	var ny: int = int(2.0 * HEX_INRADIUS * inv) + 1
	var nz: int = int(HEX_HEIGHT_LY * inv) + 1
	var nxy: int = nx * ny
	var head := PackedInt32Array()
	head.resize(nxy * nz)
	head.fill(-1)
	var nxt := PackedInt32Array()
	var lps := PackedVector3Array()
	if home_tile:
		var hc: int = int(half_h * inv) * nxy + int(HEX_INRADIUS * inv) * nx + int(HEX_SIZE * inv)
		nxt.append(head[hc])
		head[hc] = 0
		lps.append(Vector3.ZERO)
	var i: int = 0
	var guard: int = 0
	while i < _cluster_count and guard < _cluster_count * 400:
		guard += 1
		# Uniform in the hexagon's bounding box, then rejected to the hexagon itself — the
		# simple way to fill a hexagon evenly rather than getting a ring that thins at the
		# corners.  Coordinates are in the TILE's own frame, offset to the galaxy at the end.
		var px: float = rng.randf_range(-HEX_SIZE, HEX_SIZE)
		var py: float = rng.randf_range(-HEX_INRADIUS, HEX_INRADIUS)
		if SQRT3 * absf(px) + absf(py) > SQRT3 * HEX_SIZE:
			continue                                      # outside a flat-top hex edge
		var zz: float = rng.randf_range(-half_h, half_h)
		var cand := Vector3(px, py, zz)
		var cx: int = int((px + HEX_SIZE) * inv)
		var cy: int = int((py + HEX_INRADIUS) * inv)
		var cz: int = int((zz + half_h) * inv)
		var crowded: bool = false
		for z3 in range(maxi(cz - 1, 0), mini(cz + 2, nz)):
			for y3 in range(maxi(cy - 1, 0), mini(cy + 2, ny)):
				var row: int = z3 * nxy + y3 * nx
				for x3 in range(maxi(cx - 1, 0), mini(cx + 2, nx)):
					var idx: int = head[row + x3]
					while idx >= 0:
						if cand.distance_squared_to(lps[idx]) < sep_sq:
							crowded = true
							break
						idx = nxt[idx]
					if crowded:
						break
				if crowded:
					break
			if crowded:
				break
		if crowded:
			continue                                      # crowds a seed already placed
		var pos: Vector3 = centre + gx * px + gy * py + gz * zz
		var cell: int = cz * nxy + cy * nx + cx
		nxt.append(head[cell])
		head[cell] = lps.size()
		lps.append(cand)
		i += 1
		var n_stars: int = CLUSTER_STARS_MIN + rng.randi() % (CLUSTER_STARS_MAX - CLUSTER_STARS_MIN)
		# Richer clusters read hotter/bluer; sparse ones dimmer.
		var frac: float = float(n_stars - CLUSTER_STARS_MIN) / float(CLUSTER_STARS_MAX - CLUSTER_STARS_MIN)
		out.append({
			# Addressed by TILE and index, not by a bare running number.  A bare index means
			# nothing once more than one tile exists, and the name is what saves bind to.
			# Tile-addressed: a bare running index means nothing once more than one tile
			# exists, and the name is what saves bind to.  The colon keeps a negative q
			# readable — "C--8.4-439" is unambiguous but awful to look at.
			"name":     "Cluster %d:%d-%03d" % [t.x, t.y, i],
			"pos":      pos,
			# Position in the tile's own frame, kept for the Voronoi pass so it never has to
			# re-project the seeds onto the galactic basis.
			"lp":       cand,
			"dist":     pos.length(),
			"stars":    n_stars,
			"is_cluster": true,
			"tile":     t,
			"volume":   mean_vol,
			"color":    Color(0.72, 0.80, 1.00).lerp(Color(1.00, 0.94, 0.82), 1.0 - frac),
		})
	return out


## Build every cluster's Voronoi cell exactly: the convex polyhedron of points inside the
## player's tile that are nearer to that seed than to any other.  Fills in each cluster's
## "volume", the drawable edge list, the tile total and the home cell's bounds.
##
## A cell is the tile prism with one half-space clipped off per rival seed — the bisector plane
## p·(sj−si) = (|sj|²−|si|²)/2 — so it is built by starting from the prism and clipping.  Rivals
## are taken in order of distance and the walk stops as soon as the next bisector lies further
## from the seed than the cell's own farthest corner, since no plane beyond that can reach it:
## about a dozen of the 140 ever matter.
##
## This replaced a Monte-Carlo lattice that only sampled the cells' volumes.  Exact geometry is
## both cheaper here and strictly better: the volumes come out summing to the tile to within
## floating-point noise instead of a fraction of a percent.  What gets DRAWN is a planar
## cross-section — see cluster_slice — because a hundred and forty overlapping polyhedra seen at
## once is not a map of anything.
static func _build_cluster_cells() -> void:
	# Bumped here rather than on the way out, so every path through this function counts —
	# including the ones that bail with no focus at all.  Anything caching a decision that
	# depended on WHICH clusters are drawn in full has to drop it when this moves.
	_focus_version += 1
	# The prism's own volume, not a sum over cells: only the focus is carved now, so summing
	# what was carved would report a tile a hundredth of its real size.
	_tile_volume = 1.5 * SQRT3 * HEX_SIZE * HEX_SIZE * HEX_HEIGHT_LY
	_cell_rivals.clear()
	_focus_cells.clear()
	# No focus until one is found below.  An empty shell — Sol carried out of the disc — has none,
	# and an index left over from the last shell would point past the end of this one.
	_focus_index = -1
	_focus_safe_r = 0.0
	# The cross-section is cut from the focus cells, so a recarved focus invalidates it — on a
	# cluster border inside one tile as much as on a tile border.
	_slice_cache = []
	_slice_z = INF
	var n: int = _clusters.size()
	if n <= 0:
		return
	# GALAXY coordinates, not the tile-local "lp".  With seven tiles loaded, lp is measured from
	# each tile's own centre, so a seed at lp = (0,0,0) in one tile and one in another are the
	# same point as far as a Voronoi carve is concerned — the partition came out nonsense.
	var gp: Array = []
	for i in n:
		gp.append(_clusters[i]["pos"])

	# Only the cells that are DRAWN are carved.  Carving the whole patch cost 9.8 seconds per
	# border crossing at four thousand seeds, and nothing looked at the result: the shell beyond
	# the focus is rendered as points, which need a position and nothing else.
	var focus: int = _nearest_seed(gp, _sol_focus_pos())
	if focus < 0:
		return
	# Carved against the seeds near the focus, not the whole shell — see _carve_local.  Both the
	# rival sort and the carve's exhaustive sweep walk every seed they are given, once per cell,
	# and the focus is twenty-odd cells: across the 8 400 seeds of the shell that was 100 ms of
	# every crossing, for an answer only the nearest few hundred can change.
	var fp0: Vector3 = gp[focus]
	var loc_r: float = CARVE_LOCAL_SPACINGS \
		* pow(_tile_volume / float(maxi(_cluster_count, 1)), 1.0 / 3.0)
	var loc_gp: Array = []
	var loc_idx := PackedInt32Array()
	var loc: Dictionary = {}
	for i in n:
		if (gp[i] as Vector3).distance_squared_to(fp0) <= loc_r * loc_r:
			loc[i] = loc_idx.size()
			loc_idx.append(i)
			loc_gp.append(gp[i])
	var carved: Dictionary = {}
	var first: Array = _carve_local(gp, focus, fp0, loc_r, loc_gp, loc_idx, loc)
	carved[focus] = first
	# Its Voronoi neighbours are exactly the rivals whose bisector actually bounds it, which the
	# carve already worked out — no separate adjacency pass is needed.
	for j: int in (first[1] as PackedInt32Array):
		if j >= 0 and j < n and not carved.has(j):
			carved[j] = _carve_local(gp, j, fp0, loc_r, loc_gp, loc_idx, loc)
	for i: int in carved:
		var res: Array = carved[i]
		_focus_cells[i] = res[0]
		_cell_rivals[i] = res[1] as PackedInt32Array
		_clusters[i]["volume"] = _faces_volume(res[0] as Array)
	_focus_index = focus
	# Half the distance to the nearest rival: the radius the guard in set_cluster_origin uses.
	_focus_safe_r = 0.0
	var fp: Vector3 = gp[focus]
	var nearest: float = INF
	for j: int in (first[1] as PackedInt32Array):
		if j != focus:
			nearest = minf(nearest, fp.distance_to(gp[j] as Vector3))
	if is_finite(nearest):
		_focus_safe_r = nearest * 0.5

	# The home cell's bounds come from the home tile, not from this patch — see _ensure_home_cell.
	# Its figure is written onto the home cluster whenever the shell holds it, so the readouts
	# give the one volume whether or not it is in the focus.
	_ensure_home_cell()
	for i in n:
		if bool((_clusters[i] as Dictionary).get("is_home", false)):
			_clusters[i]["volume"] = _home_volume
			break


## How far about the focus seed, in mean seed spacings, the focus cells are carved against.  The
## focus cells sit within a couple of spacings of it and reach one or two more, so six leaves
## room; a cell that does not fit is carved against the whole shell instead, so this decides
## only how often that happens, never the answer.
const CARVE_LOCAL_SPACINGS: float = 6.0

## Carve cluster `g`'s cell against the seeds within `loc_r` of `centre` (`loc_gp`, with `loc`
## mapping an index into gp to its place there and `loc_idx` back), and against all of `gp` if
## that could have missed a rival.  Returns what _carve_cell does, in gp's indices.
##
## Exact, not an approximation.  A rival's bisector lies half way to it, so it can only cut a
## cell that reaches at least that far: once the cell carved from the near seeds reaches R from
## its seed, no seed more than 2R from that seed can cut it.  So when the seed's distance from
## `centre` plus 2R is inside `loc_r`, every seed that could have cut it was among the near ones,
## and the cell is the one the whole shell gives.
static func _carve_local(gp: Array, g: int, centre: Vector3, loc_r: float, loc_gp: Array,
		loc_idx: PackedInt32Array, loc: Dictionary) -> Array:
	var si: Vector3 = gp[g]
	var t: Vector2i = (_clusters[g] as Dictionary).get("tile", tile_of(si))
	if loc.has(g):
		var l: int = loc[g]
		var m: int = loc_gp.size()
		var res: Array = _carve_cell(loc_gp, l, m,
			_nearest_rivals(loc_gp, l, m, CELL_RIVALS_K), t)
		var reach: float = _verts_radius(_faces_verts(res[0] as Array), si)
		if si.distance_to(centre) + 2.0 * reach <= loc_r:
			var used := PackedInt32Array()
			for j: int in (res[1] as PackedInt32Array):
				used.append(loc_idx[j])
			return [res[0], used]
	var n: int = gp.size()
	return _carve_cell(gp, g, n, _nearest_rivals(gp, g, n, CELL_RIVALS_K), t)


## Whether the home cell's bounds have been worked out for this galaxy.
static var _home_cell_ready: bool = false
## The home cell's own volume (ly³), carved with its bounds.
static var _home_volume: float = 0.0

## Work out the home cell — the bisector planes in_sol_cell() tests, and the radii inside which
## it needs no test and outside which nothing is in it — once per galaxy.
##
## From the HOME TILE's seeds alone, wherever Sol is.  The home seed is the origin, which the
## thruster never moves, and it sits at its tile's centre two thousand light-years from the
## nearest wall while its cell is a few hundred across, so no seed in another tile can bound it:
## the tile alone gives the same cell the whole patch does.  It used to be carved from the loaded
## patch, and that lost it the moment Sol travelled two tiles out and the home tile was evicted.
## in_sol_cell() then held everywhere, so no chunk-generated star was admitted and the catalogue
## fell to the sixty named ones; the swarm skipped its survey, nothing was ever "outside the home
## cell", and the home field could not place a star.
static func _ensure_home_cell() -> void:
	if _home_cell_ready or not _seed_set:
		return                      # no galaxy yet: the cell is empty until there is one
	_home_cell_ready = true
	_seed_pos.clear()
	_seed_half.clear()
	_sol_cell_r_in = 0.0
	_sol_cell_r_out = 0.0
	_home_volume = 0.0
	var ht: Vector2i = tile_of(Vector3.ZERO)
	var cl: Array = _tile_cache[ht] if _tile_cache.has(ht) else _generate_tile(ht)
	var n: int = cl.size()
	var gp: Array = []
	var home: int = -1
	for i in n:
		gp.append((cl[i] as Dictionary)["pos"])
		if home < 0 and bool((cl[i] as Dictionary).get("is_home", false)):
			home = i
	if home < 0:
		return
	var hres: Array = _carve_cell(gp, home, n, _nearest_rivals(gp, home, n, CELL_RIVALS_K), ht)
	_home_volume = _faces_volume(hres[0] as Array)
	for v: Vector3 in _faces_verts(hres[0] as Array):
		_sol_cell_r_out = maxf(_sol_cell_r_out, v.length())
	# Only the rivals that actually BOUND the home cell, not every seed in the tile.  The cell
	# is exactly the intersection of those half-spaces — that is what the carve determined — so
	# this is the same test, not an approximation of it.  The home seed is the origin, so the
	# plane between it and a seed s is p·s = |s|²/2, and the nearest of them is the closest any
	# gets: half that distance is a radius that needs no test at all.
	#
	# It has to be only those: in_sol_cell() runs once per star in the catalogue, and testing six
	# thousand stars against sixteen thousand seeds is a hundred million operations.  That one
	# loop was most of a twenty-two-second scene load.  A dozen planes is what it was always
	# really asking about.
	_sol_cell_r_in = _sol_cell_r_out
	for i: int in (hres[1] as PackedInt32Array):
		if i == home or i < 0 or i >= n:
			continue
		var sp: Vector3 = gp[i]
		_seed_pos.append(sp)
		_seed_half.append(sp.length_squared() * 0.5)
		_sol_cell_r_in = minf(_sol_cell_r_in, sp.length() * 0.5)


## Where the cluster focus sits: Sol itself, wherever the thruster has taken it.
static func _sol_focus_pos() -> Vector3:
	return _sol_focus


## The seed nearest `p`, or -1 if there are none.
static func _nearest_seed(gp: Array, p: Vector3) -> int:
	var best: int = -1
	var best_d: float = INF
	for i in range(gp.size()):
		var d: float = (gp[i] as Vector3).distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


## Index into star_clusters() of the cluster Sol is currently inside, or -1.
static func sol_cluster_index() -> int:
	star_clusters()
	return _focus_index


## The clusters bordering Sol's own — the ones whose bisector bounds its cell.  These are what
## get drawn in full; everything else in the patch is a point.
static func focus_cluster_indices() -> PackedInt32Array:
	star_clusters()
	var out := PackedInt32Array()
	for i: int in _focus_cells:
		out.append(i)
	return out


## The carved cell of cluster `i`, or [] if it is outside the focus.
static func cluster_cell_faces(i: int) -> Array:
	star_clusters()
	return _focus_cells.get(i, [])


## Clip the tile prism down to seed `i`'s cell.  Returns [faces, the rivals that actually cut it].
##
## Two passes, and the split is the whole trick.  Clipping in order of distance collapses the
## cell to roughly its final size in about a dozen planes, where an arbitrary order whittles it
## with three times as many that later turn out redundant — but sorting every rival for every
## cell is what made a large field expensive in the first place.  So pass one takes only the
## nearest CELL_RIVALS_K, in order, and stops the moment a bisector lies further from the seed
## than the cell's own farthest corner.
##
## That stop can never fire for a cell that touches the wall of the tile, because the prism —
## not a rival — is what holds its far corner out.  Pass two therefore sweeps every remaining
## rival that is still within reach of the cell, repeating until a sweep changes nothing.  It is
## exhaustive, so the result does not depend on K being generous; in practice it adds a clip or
## two across the whole field and only tests a couple of dozen rivals per cell.
static func _carve_cell(lp: Array, i: int, n: int, near: PackedInt32Array,
		tile: Vector2i = Vector2i(0x7FFFFFFF, 0x7FFFFFFF)) -> Array:
	var si: Vector3 = lp[i]
	# The seed's own tile, so a cell in a bordering tile is bounded by that tile's prism rather
	# than by the home one.  Passed in when `lp` is not the loaded patch (the home cell).
	var t: Vector2i = tile if tile.x != 0x7FFFFFFF \
		else (_clusters[i] as Dictionary).get("tile", tile_of(si)) as Vector2i
	var faces: Array = _prism_faces(tile_center(t))
	var verts: PackedVector3Array = _faces_verts(faces)
	var reach: float = _verts_radius(verts, si)
	var used := PackedInt32Array()
	var tested: Dictionary = {}
	for j: int in near:
		var sj: Vector3 = lp[j]
		if si.distance_to(sj) * 0.5 > reach:
			break                            # and so does every rival after it — they are sorted
		tested[j] = true
		if not _rival_cuts(verts, si, sj):
			continue
		faces = _clip_faces(faces, sj - si, _bisector_d(si, sj))
		verts = _faces_verts(faces)
		reach = _verts_radius(verts, si)
		used.append(j)
	var changed: bool = true
	while changed:
		changed = false
		for j in n:
			if j == i or tested.has(j):
				continue
			var sj: Vector3 = lp[j]
			# Not marked tested: the cell may yet shrink past this rival's bisector, and then it
			# has to be looked at again.
			if si.distance_to(sj) * 0.5 > reach:
				continue
			tested[j] = true                 # a rival that does not cut never will — cells only shrink
			if not _rival_cuts(verts, si, sj):
				continue
			faces = _clip_faces(faces, sj - si, _bisector_d(si, sj))
			verts = _faces_verts(faces)
			reach = _verts_radius(verts, si)
			used.append(j)
			changed = true
	return [faces, used]

## Right-hand side of the bisector plane p·(sj − si) = d separating two seeds.
static func _bisector_d(si: Vector3, sj: Vector3) -> float:
	return (sj.length_squared() - si.length_squared()) * 0.5

## Whether sj's bisector actually crosses the cell — true when any vertex is on the far side.
static func _rival_cuts(verts: PackedVector3Array, si: Vector3, sj: Vector3) -> bool:
	var nrm: Vector3 = sj - si
	var d: float = _bisector_d(si, sj)
	for v: Vector3 in verts:
		if v.dot(nrm) > d + PLANE_EPS:
			return true
	return false

## The `k` rivals nearest to seed `i`, nearest first.  A single pass with a small sorted buffer,
## so picking 48 out of a thousand costs one distance per rival and a handful of insertions —
## rather than sorting the whole field once per cell.
static func _nearest_rivals(lp: Array, i: int, n: int, k: int) -> PackedInt32Array:
	var want: int = clampi(k, 1, maxi(n - 1, 1))
	var bd := PackedFloat32Array()
	var bi := PackedInt32Array()
	var si: Vector3 = lp[i]
	for j in n:
		if j == i:
			continue
		var d2: float = si.distance_squared_to(lp[j] as Vector3)
		var m: int = bd.size()
		if m >= want and d2 >= bd[m - 1]:
			continue
		var pos: int = m
		while pos > 0 and bd[pos - 1] > d2:
			pos -= 1
		bd.insert(pos, d2)
		bi.insert(pos, j)
		if bd.size() > want:
			bd.remove_at(bd.size() - 1)
			bi.remove_at(bi.size() - 1)
	return bi

## The player's tile as a closed polyhedron: a flat-top hexagonal prism about the origin, its
## faces as ordered vertex loops.  Every Voronoi cell starts life as a copy of this.
## The hexagonal prism of one tile, in GALAXY coordinates — the volume a carve starts from.
## Centred on the tile rather than the origin, because a focus cell can sit in any tile of the
## patch once Sol has drifted.
static func _prism_faces(centre: Vector3 = Vector3.ZERO) -> Array:
	var basis: Array = _galactic_basis()
	var gx: Vector3 = basis[0]
	var gy: Vector3 = basis[1]
	var gz: Vector3 = basis[2]
	var h: float = HEX_HEIGHT_LY * 0.5
	var ring: Array = [
		Vector2(HEX_SIZE, 0.0),
		Vector2(HEX_SIZE * 0.5, HEX_SIZE * SQRT3_2),
		Vector2(-HEX_SIZE * 0.5, HEX_SIZE * SQRT3_2),
		Vector2(-HEX_SIZE, 0.0),
		Vector2(-HEX_SIZE * 0.5, -HEX_SIZE * SQRT3_2),
		Vector2(HEX_SIZE * 0.5, -HEX_SIZE * SQRT3_2),
	]
	# Each corner is lifted into galaxy coordinates through the galactic basis, so the prism is
	# the real volume of the tile rather than an axis-aligned stand-in for it.
	var at := func(p: Vector2, zz: float) -> Vector3:
		return centre + gx * p.x + gy * p.y + gz * zz
	var top := PackedVector3Array()
	var bot := PackedVector3Array()
	for k in range(6):
		top.append(at.call(ring[k] as Vector2, h))
		bot.append(at.call(ring[5 - k] as Vector2, -h))
	var faces: Array = [top, bot]
	for k in range(6):
		var a: Vector2 = ring[k]
		var c: Vector2 = ring[(k + 1) % 6]
		var side := PackedVector3Array()
		side.append(at.call(a, -h))
		side.append(at.call(c, -h))
		side.append(at.call(c, h))
		side.append(at.call(a, h))
		faces.append(side)
	return faces

## Clip a convex polyhedron to the half-space p·n ≤ d.  Each face is trimmed in turn; the points
## where faces crossed the plane form a single convex ring (the body being convex, the cut is one
## polygon), which is wound about its own centroid and added as the cap.
static func _clip_faces(faces: Array, n: Vector3, d: float) -> Array:
	var out: Array = []
	var cut := PackedVector3Array()
	for f: PackedVector3Array in faces:
		var nf := PackedVector3Array()
		var m: int = f.size()
		for i in range(m):
			var a: Vector3 = f[i]
			var b: Vector3 = f[(i + 1) % m]
			var da: float = a.dot(n) - d
			var db: float = b.dot(n) - d
			if da <= PLANE_EPS:
				nf.append(a)
			if (da < -PLANE_EPS and db > PLANE_EPS) or (da > PLANE_EPS and db < -PLANE_EPS):
				var ip: Vector3 = a.lerp(b, da / (da - db))
				nf.append(ip)
				cut.append(ip)
		if nf.size() >= 3:
			out.append(nf)
	var cap: PackedVector3Array = _order_ring(cut, n)
	if cap.size() >= 3:
		out.append(cap)
	return out

## The cut points of one clip, deduplicated and wound into a polygon in the cutting plane.
static func _order_ring(pts: PackedVector3Array, n: Vector3) -> PackedVector3Array:
	var uniq: Array = []
	var seen: Dictionary = {}
	for p: Vector3 in pts:
		var key: Vector3i = _vkey(p)
		if not seen.has(key):
			seen[key] = true
			uniq.append(p)
	var out := PackedVector3Array()
	if uniq.size() < 3:
		return out
	var c: Vector3 = Vector3.ZERO
	for p: Vector3 in uniq:
		c += p
	c /= float(uniq.size())
	var nn: Vector3 = n.normalized()
	var aux: Vector3 = Vector3.RIGHT if absf(nn.x) < 0.9 else Vector3.UP
	var u: Vector3 = aux.cross(nn).normalized()
	var v: Vector3 = nn.cross(u)
	uniq.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return atan2((a - c).dot(v), (a - c).dot(u)) < atan2((b - c).dot(v), (b - c).dot(u)))
	for p: Vector3 in uniq:
		out.append(p)
	return out

## Every distinct vertex of a face set, to 0.01 ly.
static func _faces_verts(faces: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var seen: Dictionary = {}
	for f: PackedVector3Array in faces:
		for p: Vector3 in f:
			var key: Vector3i = _vkey(p)
			if not seen.has(key):
				seen[key] = true
				out.append(p)
	return out

## Farthest any vertex sits from `c` — the radius of a sphere about the seed containing the cell.
static func _verts_radius(verts: PackedVector3Array, c: Vector3) -> float:
	var r: float = 0.0
	for v: Vector3 in verts:
		r = maxf(r, v.distance_to(c))
	return r

## Volume of a convex polyhedron: fan each face into triangles from the vertex centroid (which is
## inside, the body being convex) and sum the tetrahedra.
static func _faces_volume(faces: Array) -> float:
	var c: Vector3 = Vector3.ZERO
	var k: int = 0
	for f: PackedVector3Array in faces:
		for p: Vector3 in f:
			c += p
			k += 1
	if k == 0:
		return 0.0
	c /= float(k)
	var vol: float = 0.0
	for f: PackedVector3Array in faces:
		for i in range(1, f.size() - 1):
			var a: Vector3 = f[0] - c
			var b: Vector3 = f[i] - c
			var e: Vector3 = f[i + 1] - c
			vol += absf(a.dot(b.cross(e))) / 6.0
	return vol

## Position quantised to 0.01 ly, so vertices that arrived by different routes compare equal.
static func _vkey(p: Vector3) -> Vector3i:
	return Vector3i(roundi(p.x * 100.0), roundi(p.y * 100.0), roundi(p.z * 100.0))

## The Voronoi partition cut by a horizontal plane through the tile, `z0` light-years above its
## mid-plane.  Returns one entry per cluster whose territory actually reaches that height —
## {"index": into star_clusters(), "poly": world-space ring, "area": ly²} — and the rings tile
## the hexagon exactly, edge to edge, with no gaps and no overlap.
##
## A cross-section is what makes the partition readable.  The cells are solids, and a hundred and
## forty of them drawn together is a thicket no matter how it is shaded; one plane through them
## is an ordinary Voronoi map, the shape everyone already knows how to read.  Slide the plane and
## the map redraws — cells swell, pinch out and vanish as the height passes their extent, which
## is also the only honest way to see that this is a 3D partition and not a flat one.
##
## The slice is computed straight from the seeds rather than by intersecting the polyhedra.  On
## the plane z = z0, the ground nearer to seed i than to seed j is the half-plane
##     (x, y)·(sj − si)xy ≤ (|sj|² − |si|²)/2 − z0·(sj − si)z
## which is the 3D bisector with z substituted out — still linear, so each cell is the hexagon
## clipped by up to 140 half-planes.  Cells that do not reach this height die within a few clips,
## and there are only ever a couple of dozen that do, so the whole slice costs a few thousand
## polygon clips.  Cached, since the slider changes it and nothing else does.
static func cluster_slice(z0: float) -> Array:
	star_clusters()
	if absf(z0 - _slice_z) < 0.5 and not _slice_cache.is_empty():
		return _slice_cache
	_slice_z = z0
	_slice_cache = []
	var n: int = _clusters.size()
	if n <= 0:
		return _slice_cache
	var basis: Array = _galactic_basis()
	var gx: Vector3 = basis[0]
	var gy: Vector3 = basis[1]
	var gz: Vector3 = basis[2]
	var hexagon := PackedVector2Array([
		Vector2(HEX_SIZE, 0.0),
		Vector2(HEX_SIZE * 0.5, HEX_SIZE * SQRT3_2),
		Vector2(-HEX_SIZE * 0.5, HEX_SIZE * SQRT3_2),
		Vector2(-HEX_SIZE, 0.0),
		Vector2(-HEX_SIZE * 0.5, -HEX_SIZE * SQRT3_2),
		Vector2(HEX_SIZE * 0.5, -HEX_SIZE * SQRT3_2),
	])
	# In-plane galactic coordinates, so cells from different tiles share one frame.  The cells
	# are carved in galaxy coordinates now; slicing in the tile's local frame would put two
	# tiles' seeds on top of each other.
	var flat: Array = []
	for i in n:
		var p: Vector3 = _clusters[i]["pos"]
		flat.append(Vector3(p.dot(gx), p.dot(gy), p.dot(gz)))
	# Only the CARVED cells have a cross-section to draw.  The rest of the patch is rendered as
	# points, which is the whole reason the carve is limited to the focus — see
	# _build_cluster_cells.
	for i: int in _focus_cells:
		var si: Vector3 = flat[i]
		var tc: Vector3 = tile_center((_clusters[i] as Dictionary)["tile"] as Vector2i)
		var cx: float = tc.dot(gx)
		var cy: float = tc.dot(gy)
		var poly := PackedVector2Array()
		for h: Vector2 in hexagon:
			poly.append(Vector2(cx + h.x, cy + h.y))
		# Only the rivals that actually bound the solid cell can bound its cross-section: the
		# rest were already redundant in 3D and stay redundant on any plane through it.  That
		# keeps a slice at a dozen clips per cell no matter how crowded the tile gets.
		for j: int in (_cell_rivals.get(i, PackedInt32Array()) as PackedInt32Array):
			var sj: Vector3 = flat[j]
			var nrm := Vector2(sj.x - si.x, sj.y - si.y)
			var d: float = (sj.length_squared() - si.length_squared()) * 0.5 - z0 * (sj.z - si.z)
			poly = _clip_half_plane(poly, nrm, d)
			if poly.size() < 3:
				break                        # this cell never reaches the plane
		if poly.size() < 3:
			continue
		var ring := PackedVector3Array()
		for p: Vector2 in poly:
			ring.append(gx * p.x + gy * p.y + gz * z0)
		_slice_cache.append({
			"index": i,
			"poly": ring,
			"area": _poly_area(poly),
		})
	return _slice_cache

## Sutherland–Hodgman: the part of a convex polygon satisfying p·n ≤ d.  Winding is preserved, so
## a ring that went in counter-clockwise comes out counter-clockwise.
static func _clip_half_plane(poly: PackedVector2Array, n: Vector2, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var m: int = poly.size()
	if m == 0:
		return out
	if n.length_squared() < 1.0e-18:
		# Two seeds stacked exactly above one another: the constraint has no gradient in the
		# plane, so it either holds everywhere on it or nowhere.  Keeping the polygon whole is
		# the difference between a correct cell and an erased one.
		return poly.duplicate() if -d <= PLANE_EPS else out
	for i in range(m):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % m]
		var da: float = a.dot(n) - d
		var db: float = b.dot(n) - d
		if da <= PLANE_EPS:
			out.append(a)
		if (da < -PLANE_EPS and db > PLANE_EPS) or (da > PLANE_EPS and db < -PLANE_EPS):
			out.append(a.lerp(b, da / (da - db)))
	return out

## Shoelace area of a simple polygon (ly²).
static func _poly_area(poly: PackedVector2Array) -> float:
	var m: int = poly.size()
	if m < 3:
		return 0.0
	var a: float = 0.0
	for i in range(m):
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % m]
		a += p.x * q.y - q.x * p.y
	return absf(a) * 0.5

## Volume of the home cell (ly³) — the territory of the Sol Cluster, and the only part of the
## galaxy where individual stars are placed.
static func sol_cell_volume_ly3() -> float:
	# Carved with the cell's bounds rather than read off the home cluster's entry, which is only
	# in star_clusters() while the shell still holds the home cluster.
	_ensure_home_cell()
	return _home_volume

## Outer reach of the home cell (ly) — no individually-catalogued star lies beyond it.
static func sol_cell_reach_ly() -> float:
	_ensure_home_cell()
	return _sol_cell_r_out

## Whether `p` (measured from the origin, ly) lies in the home cell: nearer to the home seed than
## to any other cluster seed.  `r` is |p|, passed in because the caller always has it.
static func in_sol_cell(p: Vector3, r: float) -> bool:
	if not _home_cell_ready:
		_ensure_home_cell()
	if r <= _sol_cell_r_in:
		return true                        # inside every bisector plane, no test needed
	for i in range(_seed_pos.size()):
		if p.dot(_seed_pos[i]) > _seed_half[i]:
			return false
	return true

## Volume of the player's hexagonal tile (ly³) — the sum of every cluster's territory.
static func tile_volume_ly3() -> float:
	if _clusters.is_empty():
		star_clusters()
	return _tile_volume

## Labels + drop-lines are gated on the object's distance from Sol relative to the
## current VIEW RADIUS (the distance the zoom level reaches — max_display_radius / zoom),
## not its position on screen.  An object is named when its own log-distance is within
## [LABEL_INNER_FRAC × view_radius, view_radius]: i.e. it's inside the current view and
## not tiny relative to its scale.  Because this keys off world distance, every object at
## a given distance is named together — zoom out to galaxy scale and ALL galaxies get
## names, not just the ones near screen centre.  It's also monotonic (each object has one
## contiguous zoom band), so nothing reappears as you keep zooming out.  Selected exempt.
## Naming band as fractions of the current view radius: an object is named when its
## log-distance is within [LABEL_INNER_FRAC, LABEL_OUTER_FRAC] × view_radius.
const LABEL_INNER_FRAC: float = 0.1   # inner edge (× view radius) — small central hole
const LABEL_OUTER_FRAC: float = 3.6   # outer edge (× view radius) — names reach past the rim
## Fraction of the naming band over which names + lines fade in (inner edge) and out
## (outer edge), instead of popping on/off.
const LABEL_FADE: float = 0.25

## 1/ln(10).  _display_radius is the innermost thing on the map — every star position, every
## detail-band test and every perspective divide runs through it — and it was spending two log()
## calls to do one log10, one of them on a constant.
const INV_LN10: float = 0.4342944819032518
## The horizon's display radius, worked out once.  It derives from a constant, and it was being
## recomputed twice per perspective divide, which is four times per projected star per frame.
static var _max_dr_cache: float = 0.0

## Hubble horizon — the radius of the observable universe (c / H₀ ≈ 14.4 Gly).  The map
## scales all the way out to it, so the nearest stars are a speck beside the void and
## the decade rings march off toward the edge of everything.
const HUBBLE_HORIZON_LY: float = 1.44e10

## Cosmic expansion: galaxies outside the gravitationally-bound Local Group recede as
## space expands (the scale factor is pushed from Game over deep time).  Within this
## radius structures are bound and hold together; beyond it, they drift outward until
## they pass the Hubble horizon and wink out — the observable universe slowly emptying.
const LOCAL_GROUP_LY: float = 4.0e6

## Superscript digits for "10ⁿ ly" ring labels (orders of magnitude).
const SUPERSCRIPT: Array = ["⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"]
const HORIZON_COLOR: Color = Color(0.70, 0.45, 0.55, 0.45)

const BG_COLOR:    Color = Color(0.0, 0.0, 0.0, 1.0)
const RING_COLOR:  Color = Color(0.30, 0.45, 0.65, 0.20)
const RING_LABEL:  Color = Color(0.42, 0.56, 0.78, 0.55)
const DROP_COLOR:  Color = Color(0.45, 0.60, 0.85, 0.12)

var _yaw:   float = 0.6
var _pitch: float = 0.95   # default tilt to look down onto the galactic plane (now the map plane)
## Opening zoom.  The map runs from the solar neighbourhood out to the Hubble horizon on one log
## scale, and it used to open at the far end of that — Sol a speck at the centre of the
## observable universe, which is true but useless as a first view.  It now opens ON the
## neighbourhood: the panel spans about thirty light-years top to bottom, so Sol sits at the
## centre with its named neighbours around it out to Procyon, and the rest of the home cell
## trails off into the corners as points.  All sixteen labels are up and spread out at this
## zoom.  Scroll still reaches the horizon in either direction.
var _zoom:  float = 8.0
## Index into all_stars() of the selected star, or -1.
##
## The selection is really a NAME; the index is only where that name sat when it was taken.
## all_stars() is rebuilt and re-sorted as Sol drifts and the telescopes reach further, and the
## index then points at whatever star took its place, or past the end of a shorter list.  So
## every assignment records the name and the catalogue revision it was taken against, and
## _resolve_selection() finds the name again once the revision has moved.
var _selected: int = -1:
	set(v):
		_selected = v
		_sel_star_name = str((_all_stars[v] as Dictionary)["name"]) \
			if v >= 0 and v < _all_stars.size() else ""
		_sel_cat = _catalogue_version
## Index into star_clusters() of the selected cluster, or -1.  Stars and clusters are picked
## from the same click, and selecting one clears the other.  Held by name for the same reason as
## the star: the patch streams, and a re-centred patch puts a different cluster at every index.
var _selected_cluster: int = -1:
	set(v):
		_selected_cluster = v
		_sel_cluster_name = str((_clusters[v] as Dictionary)["name"]) \
			if v >= 0 and v < _clusters.size() else ""
		_sel_patch = _patch_version
var _sel_star_name: String = ""
var _sel_cat: int = -1
var _sel_cluster_name: String = ""
var _sel_patch: int = -1
## Set by Game once the player has held a star outside the home cell — see
## set_home_cluster_selectable.  Closed at the start of a run.
var _home_cluster_selectable: bool = false
## Whether any star carries a colony or a known civilisation.  While nothing does — the whole
## opening of a run — the culling pass can skip a name conversion and two dictionary probes for
## every one of six thousand stars, every frame.
var _marked_stars: bool = false
## name → evolved stellar state at the current _year (see _star_state).
var _state_cache: Dictionary = {}
## Cluster name → 0..1 colonised, pushed from Game so the readout and the sim agree.
var _cluster_frac: Dictionary = {}

var _dragging:   bool = false
var _drag_moved: bool = false
var _last_mouse: Vector2 = Vector2.ZERO

var _font: Font

## GALAXIES with their equatorial coords resolved to cartesian "pos" (built in _ready).
var _galaxies: Array = []
## Named intra-galactic landmarks resolved to cartesian: [{name, pos, kind, color}].
var _landmarks: Array = []
## Reference frame: the world position placed at the centre of the map (Sol by default).  Every
## object is drawn at log(pos − _ref_pos), so switching frames re-lays-out the whole log-scaled
## map around a different origin.  Right-click a star to recentre, empty space to reset.
var _ref_pos:  Vector3 = Vector3.ZERO   # kept level with Sol's drift; see _sync_sol_frame()
var _ref_name: String  = "Sol"
## The "Aim thruster" button, shown only when Shkadov mirrors are standing.
var _thrust_btn: Button = null
## The lineage block in the info box: what a colony's people have become, the request for their
## sequence data, and the list of sequences that could be spliced into them.
## What a colony of ours has become, for the bottom-left readout.
var _lineage_text: String = ""
var _lineage_btn: Button = null
var _breed_opt: OptionButton = null
var _breed_ids: Array = []
## Pushed by Game for the SELECTED world only — see Game.lineage_ui_state.
var _lineage_state: Dictionary = {}
## Orthonormal galactic basis in the equatorial frame + the galactic-centre position (ly).
var _g_x: Vector3 = Vector3.RIGHT   # toward the galactic centre (l=0, b=0)
var _g_y: Vector3 = Vector3.FORWARD # toward l=90 (direction of galactic rotation)
var _g_z: Vector3 = Vector3.UP      # toward the North Galactic Pole (b=90)
var _gc_pos: Vector3 = Vector3.ZERO # galactic centre, relative to Sol

## Interstellar state pushed by Game.gd.
var _colonized: Dictionary = {}      # star name → true
var _factions: Dictionary = {}       # star name → an attitude to us | "allied" | "unknown"

# ── Layer filter ──────────────────────────────────────────────────────────────
## What the map draws, from the checkboxes in the top-right corner.  All on, which is the map
## as it has always been — a filter nobody has touched changes nothing.
##
## Not saved.  It is a way of LOOKING at the map rather than a property of the run: a player who
## hid the empty stars to read their own holdings does not mean that every future session should
## open that way, and a save that came back with half the galaxy missing would read as a bug.
## Somebody else's volume: hot where it is theirs outright, dim where it is still contested.
## Deliberately not any colour a star class or a diplomatic standing uses — this is not a
## holding, it is ground that has been taken.
const FRONT_HELD_COLOR: Color = Color(0.86, 0.26, 0.42, 0.85)
const FRONT_CONTESTED_COLOR: Color = Color(0.70, 0.40, 0.55, 0.45)
## Our own volume, the same marks in the green our own stars are drawn in: solid where a tile is
## mostly ours (by the front's own threshold, so the two sides read alike), fainter where
## settlement has only begun.  The fainter one is the held green greyed the way the front's
## contested colour is its held one greyed.
const REGION_HELD_COLOR: Color = Color(STATUS_COL_HUMAN, 0.85)
const REGION_SETTLING_COLOR: Color = Color(0.46, 0.78, 0.55, 0.45)

var _layers: Dictionary = {"stars": true, "clusters": true, "galaxies": true, "front": true,
	"regions": true}
## Which kinds of star, by STAR_CLASSES id.  Meaningful only while "stars" is on.
var _star_classes: Dictionary = {}

var _missions: Array = []            # [{ target, progress, origin, kind: "colony"|"vn", mission }]
var _avail_energy: float = 0.0       # current energy, for the launch affordability readout
var _dash_phase: float = 0.0         # animates the travel-line dashes
var _cosmic_scale: float = 1.0       # proper-distance multiplier for unbound galaxies (≥1)
var _year: float = 2026.0            # current game year, so stars can be shown at their evolved state
const STELLAR_EPOCH: float = 2026.0  # the game's start year; a star's "age" field is its age then
var _attacks: Array = []             # [{ "target": name, "progress": 0..1, "kind": "laser"|"berserker" }]
var _incoming: Array = []            # [{ "source": name, "target": "sol"|name, "progress": 0..1 }]
var _can_laser: bool = false         # an Orbital Laser is built
var _can_berserker: bool = false     # von Neumann (self-replicating industry) researched
var _can_missile: bool = false       # relativistic missiles/probes (Relativistic Navigation)
var _missile_stock: int = 0          # crafted Missile units in the player's inventory
var _can_fleet: bool = false         # warships (Interstellar Mission Design)
var _fleet_stock: int = 0            # crafted Warships in the player's inventory
var _berserker_stock: int = 0        # crafted Berserker seeds in the player's inventory
var _can_colonize: bool = false      # Relativistic Navigation researched (interstellar flight)
var _intel: Dictionary = {}          # star → {alignment, dyson, telescopes, lasers, detail, diplo, probed}
var _colony_intel: Dictionary = {}   # colonised star → {dyson, telescopes, lasers} (own infrastructure)

## The rival front, as Game hands it over: [[Vector3 pos, float share], …].
##
## POSITIONS, not hex ids.  Game owns the region grid and this panel has no business knowing
## what a hex is; what it needs is somewhere to put a mark.  Empty until the front's signature
## has reached Sol, so an undetected front draws nothing at all — see Game.front_state.
var _front: Array = []
var _front_version: int = 0
## Our own galaxy regions, in the same shape: [[Vector3 pos, float share], …], the share being
## what the galaxy map paints green (Game.held_region_map_cells).
var _held_regions: Array = []
var _held_regions_version: int = 0

## One territory layer's marks, cached like the stars and the clusters behind the same camera
## key: a pure function of the cells, the camera and the frame origin.
class TerritoryMarks:
	var pts: PackedVector2Array = PackedVector2Array()
	var col: PackedColorArray = PackedColorArray()
	var key: Array = []
	var ref: Vector3 = Vector3(INF, INF, INF)

var _front_marks: TerritoryMarks = TerritoryMarks.new()
var _region_marks: TerritoryMarks = TerritoryMarks.new()

# ── The star pass, cached ─────────────────────────────────────────────────────
#
# The same treatment _cl_pts gives the clusters, and for the same reason.  Measured at six
# thousand stars, the per-star loop WAS the map's entire frame cost — 31.5 ms, against 6.9 ms
# for a frame with the map hidden — and it split three ways almost evenly:
#
#   _rel + _project                        11.3 ms
#   name + two dictionary probes + filter  12.4 ms
#   _display_radius + _detail_alpha         7.1 ms
#
# None of it depends on anything but the star, the camera, the frame origin, the selection, who
# holds what, and the filter.  A frame that moves none of those is entitled to the previous
# answer, and that is most frames: a map is read far more than it is turned.
var _st_pts: PackedVector2Array = PackedVector2Array()
var _st_col: PackedColorArray = PackedColorArray()
## The alignment and species views' inhabited points, drawn as dots (VIEW_DOT_PX) in a batch of
## their own: a two-pixel point says nothing in a view whose whole subject is who lives where.
var _st_dots: PackedVector2Array = PackedVector2Array()
var _st_dot_col: PackedColorArray = PackedColorArray()
var _st_vis: Array = []
var _st_key: Array = []
var _st_ref: Vector3 = Vector3(INF, INF, INF)

## ── The view-INDEPENDENT half of the star pass ────────────────────────────────
##
## The cache above is keyed on the camera, so turning the map throws all of it away and the
## whole pass is rebuilt sixty times a second. Measured at six thousand stars that was 32 ms a
## frame, which is most of the reason a turning map ran at 16 fps.
##
## But almost none of that work depends on which way the camera is pointing. Per star the loop
## was redoing:
##
##   pos.distance_to(_ref_pos)          a sqrt
##   _rel(pos)                          three dots, a sqrt and a log
##   _display_radius(d0)                a log
##   _status_color_of(col, fac)         a LINEAR SCAN of STAR_CLASSES comparing strings
##   _star_shown(col, fac)              the same scan again, through star_class_shown
##
## — and every one of those gives the same answer at every yaw. The genuinely camera-dependent
## part is three dot products and a divide, which measured at 5.5 ms for the whole catalogue
## against 32 ms for the loop around it.
##
## So it is split in two. This half is keyed on the catalogue, the frame origin, the selection,
## who holds what and the filter — but NOT on zoom, yaw, pitch or panel size — and survives
## everything the player does with the mouse short of recentring. The half above then projects
## what it produced, and is all a turning frame pays.
##
## Parallel Packed arrays rather than an array of dictionaries: six thousand Dictionary
## allocations per rebuild is the cost this is trying to avoid, and the loop reads them by index.
var _sv_idx: PackedInt32Array = PackedInt32Array()      # index into all_stars()
var _sv_lp: PackedVector3Array = PackedVector3Array()   # _rel(pos), the log-space position
var _sv_d: PackedFloat32Array = PackedFloat32Array()    # distance from the reference frame, ly
var _sv_dr: PackedFloat32Array = PackedFloat32Array()   # _display_radius of that
var _sv_col: PackedColorArray = PackedColorArray()      # the view's colour (_view_color), for the point tiers
## 1 = draws whatever the zoom says (selected, ours, or somebody's), 0 = fades with the band.
var _sv_imp: PackedByteArray = PackedByteArray()
## 1 = too far to be drawn AS a star, so it is a status point and needs no evolved state at all.
var _sv_far: PackedByteArray = PackedByteArray()
var _sv_key: Array = []
var _sv_ref: Vector3 = Vector3(INF, INF, INF)

## The list the star pass walks.  Nothing drawn, nothing walked: with the layer off there is no
## star to draw at all; and while nothing anywhere is marked every star is Uninhabited, so that
## one checkbox answers for the whole catalogue without six thousand lookups to confirm it.
func _drawn_star_list() -> Array:
	if not layer_shown("stars") \
			or (not _marked_stars and not star_class_shown(STAR_CLASS_EMPTY)):
		return []
	return all_stars()

## The nearest star to `mouse` that the star pass in _draw actually puts on the map, within
## `max_px`; its catalogue index, or -1, with the pixel distance appended to `out`.
##
## Picked from the same view cache and the same zoom-band test as the draw, because a click has
## to land only on something visible: the layer and class filters and STAR_RENDER_MAX_LY are
## applied by _ensure_star_view_cache, and the band fades out everything but the selection,
## holdings, alien systems and the near neighbourhood.  Testing the filter alone let a click
## select Deneb, 2 600 ly out and never drawn, or a star a thousand light-years from a frame
## set on the Galactic Centre, where the map draws none.
func _nearest_drawn_star(mouse: Vector2, b: Basis, center: Vector2, px_per_unit: float,
		max_px: float, out: Array) -> int:
	_ensure_star_view_cache(_drawn_star_list(), _cluster_pt_tol(px_per_unit))
	var best: int = -1
	var best_d: float = max_px
	for k in range(_sv_idx.size()):
		var si: int = _sv_idx[k]
		if not (si == _selected or _sv_imp[k] == 1 or _sv_d[k] < STAR_ALWAYS_LY
				or _detail_alpha(_sv_dr[k]) > 0.0):
			continue
		var dd: float = _project(_sv_lp[k], b, center, px_per_unit).distance_to(mouse)
		if dd < best_d:
			best_d = dd
			best = si
	out.append(best_d)
	return best

## Rebuild the view-independent half if anything it depends on has moved.
##
## `tol` is the frame-origin movement tolerance, and it is the one the CALLER is using, not a
## looser one of this cache's own. What is held here is `_rel(pos)` — a position — so letting
## this cache sit on a stale origin while the pass around it rebuilds would have it projecting
## last frame's geometry into this frame's camera. The two have to go stale together.
func _ensure_star_view_cache(star_list: Array, tol: float) -> void:
	var n: int = star_list.size()
	var key: Array = [n, _selected, _marked_stars, _colonized.size(), _factions.size(),
		_marked_version, _filter_version, catalogue_version()]
	if key == _sv_key and _ref_pos.distance_squared_to(_sv_ref) < tol * tol:
		return
	_sv_key = key
	_sv_ref = _ref_pos
	_ensure_star_holders(star_list)
	_sv_idx.clear(); _sv_lp.clear(); _sv_d.clear(); _sv_dr.clear()
	_sv_col.clear(); _sv_imp.clear(); _sv_far.clear()
	var named_view: bool = _view == VIEW_SPECIES or _view == VIEW_INTEL
	for si in range(n):
		var s0: Dictionary = star_list[si]
		var selected: bool = si == _selected
		var d0: float = (s0["pos"] as Vector3).distance_to(_ref_pos)
		var col0: bool = false
		var fac0: String = ""
		if _marked_stars:
			col0 = _st_held[si] == 1
			fac0 = _st_fac[si]
		# Ours and somebody else's are exempt from the cutoff as well as the selection, as
		# STAR_RENDER_MAX_LY says: a colony past it is still a holding the player has to see.
		# Read from the holder arrays, so the exemption costs two indexed reads per star.
		if d0 > STAR_RENDER_MAX_LY and not (selected or col0 or fac0 != ""):
			continue
		if not _star_shown(col0, fac0,
				str(s0["name"]) if (fac0 != "" and not col0 and named_view) else ""):
			continue
		_sv_idx.append(si)
		_sv_lp.append(_rel(s0["pos"]))
		_sv_d.append(d0)
		_sv_dr.append(_display_radius(d0))
		# The species and intel views need the star's name, and only for an inhabited one: the
		# lookup is skipped for the thousands of empty stars and in the other views.
		_sv_col.append(_view_color(col0, fac0,
			str(s0["name"]) if (fac0 != "" and not col0 and named_view) else ""))
		_sv_imp.append(1 if (selected or col0 or fac0 != "") else 0)
		_sv_far.append(1 if (not selected and d0 > STATUS_COLOR_LY) else 0)
## Bumped whenever who-holds-what is pushed in, so a colony lost and another gained between two
## frames — which secession makes an ordinary event rather than a theoretical one — invalidates
## the cached pass even though the counts did not move.
var _marked_version: int = 0
## Who holds each star, by catalogue INDEX, rebuilt only when that changes.
##
## The loop did `str(s0["name"])` and two dictionary probes per star, on every frame on which
## anything anywhere is marked.  None of that answer moves while nobody colonises anything, so
## it is resolved once per change into two flat arrays the loop indexes.  It costs the same walk
## it always did; it just stops paying it sixty times a second.
var _st_held: PackedByteArray = PackedByteArray()   # 1 = ours, 0 = not
var _st_fac: PackedStringArray = PackedStringArray()
var _st_held_version: int = -1
var _st_held_cat: int = -1


## Resolve who holds what, by index, if it is out of date.
func _ensure_star_holders(star_list: Array) -> void:
	# Against the CATALOGUE VERSION as well as the marked one. Length is not enough: the field
	# is filtered by live distance from Sol, so a rebuild can swap stars in and out and leave
	# the count alone — and these arrays are indexed into that list.
	if _st_held_version == _marked_version and _st_held_cat == catalogue_version() \
			and _st_held.size() == star_list.size():
		return
	_st_held_version = _marked_version
	_st_held_cat = catalogue_version()
	var n: int = star_list.size()
	_st_held.resize(n)
	_st_fac.resize(n)
	for i in range(n):
		var nm: String = str((star_list[i] as Dictionary)["name"])
		_st_held[i] = 1 if _colonized.has(nm) else 0
		_st_fac[i] = str(_factions.get(nm, ""))
## Bumped whenever the layer filter changes, so the pass invalidates on the fact rather than on
## a proxy for it.
var _filter_version: int = 0
var _missile_btn: Button = null
var _probe_btn: Button = null
var _vn_btn:         Button = null
var _dlg_mission_row:  HBoxContainer = null
var _contact_btn: Button = null
var _ally_btn: Button = null
var _trade_btn: Button = null
var _war_btn: Button = null

## Launch sub-panel (built in _ready, shown when a colonisable star is selected).
var _launch_ui:     PanelContainer = null
## The selected system's own blocks, drawn in the bottom-left readout beside the star's physics.
##
## They used to be Labels in the action panel, which put WHAT IS THERE and WHAT CAN BE DONE in
## one column, under a heading that repeated the name and distance the readout was already
## showing two corners away. Held as text because the readout is drawn rather than built from
## controls, and computed here rather than in _draw because _intel_block and _colony_infra_block
## walk a system's buildings: once per selection, not once per frame.
var _intel_text:    String  = ""   # known infrastructure of a detected alien system
var _target_text:   String  = ""   # what is at the star: our colony, and what it holds
var _speed_slider:  HSlider = null
var _accel_slider:  HSlider = null   # log₁₀ of max acceleration in m/s²
var _action_hint:   Label   = null   # what the buttons below it do, in the panel they do it in
var _launch_btn:    Button  = null
var _laser_btn:     Button  = null
var _berserker_btn: Button  = null
var _fleet_btn:     Button  = null

## Modal configuration dialog — a launchable/laser button opens it to edit speed, acceleration
## and the number to send (weapons), with a live cost readout and a confirm.
var _dialog_backdrop: ColorRect      = null   # dims the map + eats clicks while the dialog is up
var _action_dialog:  PanelContainer  = null
var _dlg_kind:       String          = ""     # "colonize" | "probe" | "vnprobe" | "berserker" | "missile" | "fleet" | "laser"
## The star or cluster the open dialog was opened on, by name.  The dialog fires at THIS, not at
## whatever is selected when Confirm is pressed: a timeline card can move the selection while the
## dialog is up, and its title would then name one star while the launch went to another.
var _dlg_target:     String          = ""
var _dlg_title:      Label           = null
var _dlg_speed_row:  HBoxContainer    = null
var _dlg_accel_row:  HBoxContainer    = null
var _dlg_count_row:  HBoxContainer    = null
var _dlg_speed_val:  Label            = null
var _dlg_accel_val:  Label            = null
var _dlg_count:      SpinBox          = null
## The default salvo for the weapon the dialog is open on: how many go at ANY system unless the
## player says otherwise.  Game holds it and uses it for every launch of that weapon, the contact
## doctrine's included; the row here is where it is set.
var _dlg_default_row: HBoxContainer   = null
var _dlg_default:    SpinBox          = null
var _weapon_defaults: Dictionary      = {"Missile": 1, "Berserker": 1, "Warship": 1}
## The one weapons button in the action panel, and the panel it opens to choose which weapon:
## missiles, berserkers, an attack fleet or the orbital laser.  Choosing one opens that weapon's own dialog.
var _fire_btn:       Button           = null
var _weapon_picker:  PanelContainer   = null
var _picker_title:   Label            = null
var _dlg_info:       Label            = null
var _dlg_confirm:    Button           = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical   = Control.SIZE_EXPAND_FILL
	# Clip all drawing (stars/labels/lines projected beyond the edges) to the panel rect
	# so nothing bleeds outside the star map into the rest of the UI.
	clip_contents = true
	_font = ThemeDB.fallback_font
	_build_galaxies()
	_build_galaxy()   # galactic basis + procedural star field + intra-galactic landmarks
	_build_launch_ui()
	_build_layer_ui()
	# The star sprites, baked now with the rest of the scene load rather than on the map's first
	# frame, where their tenth of a second was a visible stall on opening it.
	_star_texture()
	_core_texture()
	resized.connect(queue_redraw)

# ── Layer filter: what the map draws ──────────────────────────────────────────
var _layer_ui: PanelContainer = null
var _layer_boxes: Dictionary = {}        # layer id → CheckBox
var _class_boxes: Dictionary = {}        # star class id → CheckBox

# ── Views: what a star's colour says ─────────────────────────────────────────
## The map can be read four ways, chosen at the top of the filter panel.  STARS is the map as it
## always was: a star near enough to be drawn as a body shows its own light, and its rings and
## every point say who holds it.  ALIGNMENT and SPECIES paint every inhabited star, body and point
## alike, in the colour of where it stands with us or of the species that lives there, and grey
## out the uninhabited, so the political shape of the neighbourhood reads at a glance.  INTEL paints
## them by how much is known of each: detected, partly or fully resolved by the telescopes, or
## probed.
##
## The filter below follows the view, and is its legend.  Stars and Alignment list the alignment
## classes: Ours, then everyone else by where they stand with us.  Species lists the species
## instead, Human first, and each box shows or hides that species' systems.  Intel lists what is
## known, from a probe's report down to a bare detection.  Uninhabited is one box shared by all of
## them.  Like the filter, the view is not saved.
const VIEW_STARS: String = "stars"
const VIEW_ALIGNMENT: String = "alignment"
const VIEW_SPECIES: String = "species"
const VIEW_INTEL: String = "intel"
const VIEWS: Array[Dictionary] = [
	{"id": VIEW_STARS, "label": "Stars",
		"tip": "Stars in their own light; rings and far points show who holds each system."},
	{"id": VIEW_ALIGNMENT, "label": "Alignment",
		"tip": "Every inhabited system in the colour of where it stands with us, uninhabited ones greyed. The classes below are the legend."},
	{"id": VIEW_SPECIES, "label": "Species",
		"tip": "Every inhabited system in the colour of the species living there, uninhabited ones greyed. Humanity is green, whichever government holds the system. The species below are the legend."},
	{"id": VIEW_INTEL, "label": "Intel",
		"tip": "Every inhabited system by how much is known of it: a probe's full report, what the telescopes resolve, or only that it is there. Uninhabited ones greyed. The levels below are the legend."},
]
var _view: String = VIEW_STARS
var _view_buttons: Dictionary = {}       # view id → Button
## The race id the species view gives humanity — ours, and any human state that broke away.
const SPECIES_HUMAN: String = "human"
## An uninhabited star in the alignment and species views: grey and faint, so what is inhabited
## stands out of the field.  The alpha scales a point's and a body's opacity.
const VIEW_EMPTY_COL: Color = Color(0.55, 0.58, 0.66, 0.25)
## How big an inhabited star too small to draw as a body is drawn in those two views: a square dot
## this many pixels across, where the Stars view draws a STAR_POINT_W point.
const VIEW_DOT_PX: float = 4.0
## The species at each detected alien system and what each is called, pushed by Game
## (_displayed_species / _species_names): star → race id, race id → name.
var _star_race: Dictionary = {}
var _race_names: Dictionary = {}
## The species view's filter: race id → shown.  Every species starts shown, so one never seen
## before is drawn.  SPECIES_OTHER answers for every species without a box of its own.
var _species_shown: Dictionary = {}
## Its boxes, in the indented list under Stars where the alignment classes are in the other views:
## Human first, then one per species seen, most systems first.  race id → CheckBox.
var _species_box_list: VBoxContainer = null
var _species_boxes: Dictionary = {}
## The species that have a box of their own right now; any other answers to SPECIES_OTHER.
var _species_boxed: Dictionary = {}
const SPECIES_BOX_MAX: int = 10
## The box for every species past SPECIES_BOX_MAX, and any system whose species is not on record.
const SPECIES_OTHER: String = "_other"

## The intel view's levels, most known first, after our own systems.  The thresholds are the ones
## FactionIntel.readout states figures at, so a system's level here is how much of its readout in
## the info box (and the Factions tab) is a figure rather than "unknown".
const INTEL_PROBED: String = "probed"
const INTEL_RESOLVED: String = "resolved"
const INTEL_PARTIAL: String = "partial"
const INTEL_DETECTED: String = "detected"
const INTEL_CLASSES: Array[Dictionary] = [
	{"id": STAR_CLASS_OURS, "label": "Ours", "color": STATUS_COL_HUMAN,
		"tip": "Systems your civilisation holds. Their own reports come home at the speed of light."},
	{"id": INTEL_PROBED, "label": "Probed", "color": Color(1.00, 0.86, 0.45),
		"tip": "A recon probe has reached it: everything there is known, as it is now."},
	{"id": INTEL_RESOLVED, "label": "Resolved", "color": Color(0.55, 0.92, 1.00),
		"tip": "The telescopes resolve everything there, its arsenal included, as it was when the light left."},
	{"id": INTEL_PARTIAL, "label": "Partly resolved", "color": Color(0.38, 0.62, 0.98),
		"tip": "The telescopes resolve some of it, its Dyson swarm at least, but not its arsenal."},
	{"id": INTEL_DETECTED, "label": "Detected", "color": Color(0.52, 0.48, 0.80),
		"tip": "Found, and whose it is known, but too far for the telescopes to resolve anything there."},
]
## Each inhabited system's level, worked out from _intel when the intel view needs it: star → id.
var _intel_level: Dictionary = {}
## The intel view's filter, level id → shown, and its boxes, built once: id → CheckBox.
var _intel_shown: Dictionary = {}
var _intel_box_list: VBoxContainer = null
var _intel_boxes: Dictionary = {}

## How much is known of a detected system, from its entry in Game._alien_intel.
static func intel_class(probed: bool, detail: float) -> String:
	if probed:
		return INTEL_PROBED
	if detail > FactionIntel.RESOLVE_ARSENAL:
		return INTEL_RESOLVED
	if detail > FactionIntel.RESOLVE_DYSON:
		return INTEL_PARTIAL
	return INTEL_DETECTED

## The colour an intel level is drawn in.
static func _intel_color(id: String) -> Color:
	for c: Dictionary in INTEL_CLASSES:
		if str(c["id"]) == id:
			return c["color"]
	return STATUS_COL_UNKNOWN

## Work out every system's intel level.  Only the levels enter the star pass, not the readouts
## they come from, which change with every push as the years pass: the pass is rebuilt when a
## system moves from one level to another, not four times a second.
func _update_intel_levels() -> void:
	var lv: Dictionary = {}
	for star: String in _intel:
		var d: Dictionary = _intel[star]
		lv[star] = intel_class(bool(d.get("probed", false)), float(d.get("detail", 0.0)))
	if lv != _intel_level:
		_intel_level = lv
		_marked_version += 1
		_refresh_view_boxes()
		queue_redraw()

## Which view the map is in: one of VIEWS' ids.
func view_mode() -> String:
	return _view

## Switch the view.  It changes what every star is painted, so it invalidates the star pass the
## way a filter change does.
func set_view(id: String) -> void:
	var known: bool = false
	for v: Dictionary in VIEWS:
		known = known or str(v["id"]) == id
	if not known:
		return
	_view = id
	for vid: String in _view_buttons:
		(_view_buttons[vid] as Button).set_pressed_no_signal(vid == id)
	if _view == VIEW_INTEL:
		_update_intel_levels()
	_refresh_view_boxes()
	_on_filter_changed()

## Push who lives where by species.  Pushed with everything else four times a second, so only a
## real change bumps the star pass.
func set_star_species(star_race: Dictionary, race_names: Dictionary) -> void:
	if star_race == _star_race and race_names == _race_names:
		return
	_star_race = star_race
	_race_names = race_names
	_marked_version += 1
	_refresh_view_boxes()
	queue_redraw()

## The colour a species is painted in the species view.
static func species_color(race_id: String) -> Color:
	if race_id == SPECIES_HUMAN:
		return STATUS_COL_HUMAN
	return Polities.race_color(race_id)

## The colour the current view paints a star, from the facts the culling pass has: whether it is
## ours, what Game says of whoever else is there, and — only asked in the species and intel views,
## and only of an inhabited star — its name.  Alpha below 1 dims it (VIEW_EMPTY_COL).
func _view_color(colonised: bool, faction: String, star_name: String) -> Color:
	if _view == VIEW_STARS or colonised:
		return _status_color_of(colonised, faction)
	if faction == "":
		return VIEW_EMPTY_COL
	if _view == VIEW_SPECIES:
		var rid: String = str(_star_race.get(star_name, ""))
		return species_color(rid) if rid != "" else STATUS_COL_UNKNOWN
	if _view == VIEW_INTEL:
		return _intel_color(str(_intel_level.get(star_name, INTEL_DETECTED)))
	return _status_color_of(colonised, faction)

## The species view's rows: [race id, name, systems], Human first and always, then every other
## species by how many systems it holds, the ones past SPECIES_BOX_MAX folded into SPECIES_OTHER
## with any system whose species is not on record.
func _species_rows() -> Array:
	var counts: Dictionary = {}
	for star: String in _star_race:
		var rid: String = str(_star_race[star])
		counts[rid] = int(counts.get(rid, 0)) + 1
	var human: int = _colonized.size() + int(counts.get(SPECIES_HUMAN, 0))
	counts.erase(SPECIES_HUMAN)
	var others: Array = []
	for rid: String in counts:
		others.append([-int(counts[rid]), str(_race_names.get(rid, "?")), rid])
	others.sort()
	var rows: Array = [[SPECIES_HUMAN, "Human", human]]
	var rest: int = 0
	var rest_kinds: int = 0
	for k in range(others.size()):
		var o: Array = others[k]
		if k < SPECIES_BOX_MAX and str(o[2]) != "":
			rows.append([str(o[2]), str(o[1]), -int(o[0])])
		else:
			rest += -int(o[0])
			rest_kinds += 1 if str(o[2]) != "" else 0
	if rest > 0:
		rows.append([SPECIES_OTHER, "%d other species" % rest_kinds if rest_kinds > 0 else "Unknown species", rest])
	return rows

## Fit the filter list to the view: the alignment classes in Stars and Alignment, the species in
## Species, the intel levels in Intel, with Uninhabited in all of them.
func _refresh_view_boxes() -> void:
	if _species_box_list == null:
		return
	var own_list: bool = _view == VIEW_SPECIES or _view == VIEW_INTEL
	for cls: String in _class_boxes:
		(_class_boxes[cls] as CheckBox).visible = cls == STAR_CLASS_EMPTY or not own_list
	_species_box_list.visible = _view == VIEW_SPECIES
	_intel_box_list.visible = _view == VIEW_INTEL
	if _view == VIEW_SPECIES:
		_refresh_species_boxes()
	elif _view == VIEW_INTEL:
		_refresh_intel_boxes()

## The intel boxes' counts.  The boxes themselves are fixed, built with the panel.
func _refresh_intel_boxes() -> void:
	var counts: Dictionary = {STAR_CLASS_OURS: _colonized.size()}
	for star: String in _intel_level:
		var id: String = str(_intel_level[star])
		counts[id] = int(counts.get(id, 0)) + 1
	for c: Dictionary in INTEL_CLASSES:
		var id: String = str(c["id"])
		(_intel_boxes[id] as CheckBox).text = "%s · %d" % [str(c["label"]), int(counts.get(id, 0))]

## The species boxes, kept and relabelled rather than rebuilt: this runs whenever a system is
## detected or settled, and a box rebuilt under the pointer drops the click.
func _refresh_species_boxes() -> void:
	var rows: Array = _species_rows()
	var want: Dictionary = {}
	var stars_on: bool = bool(_layers.get("stars", true))
	for i in range(rows.size()):
		var rid: String = str(rows[i][0])
		var n: int = int(rows[i][2])
		want[rid] = true
		var cb: CheckBox = _species_boxes.get(rid)
		if cb == null:
			var col: Color = UIPalette.DIM if rid == SPECIES_OTHER else species_color(rid)
			cb = _filter_box(col, func(on: bool) -> void: set_species_shown(rid, on))
			cb.button_pressed = bool(_species_shown.get(rid, true))
			_species_box_list.add_child(cb)
			_species_boxes[rid] = cb
		cb.text = "%s · %d" % [str(rows[i][1]), n]
		cb.disabled = not stars_on
		if rid == SPECIES_HUMAN:
			cb.tooltip_text = "Humanity: your own systems, and any human state that broke away (%d)." % n
		elif rid == SPECIES_OTHER:
			cb.tooltip_text = "Every species without a box of its own above: %d system%s." % [n, "" if n == 1 else "s"]
		else:
			cb.tooltip_text = "%s: %d detected system%s." % [str(rows[i][1]), n, "" if n == 1 else "s"]
		_species_box_list.move_child(cb, i)
	for rid: String in _species_boxes.keys():
		if not want.has(rid):
			var gone: CheckBox = _species_boxes[rid]
			_species_boxes.erase(rid)
			_species_box_list.remove_child(gone)
			gone.queue_free()
	want.erase(SPECIES_OTHER)
	if want != _species_boxed:
		_species_boxed = want
		_filter_version += 1      # a species moving into or out of the catch-all may change its state

## Whether a species' systems are drawn in the species view.  One without a box of its own answers
## to the catch-all's.
func species_shown(race_id: String) -> bool:
	var own: bool = race_id == SPECIES_HUMAN or _species_boxed.has(race_id)
	return bool(_species_shown.get(race_id if own else SPECIES_OTHER, true))

## Show or hide one species (or SPECIES_OTHER) in the species view.
func set_species_shown(race_id: String, on: bool) -> void:
	_species_shown[race_id] = on
	if _species_boxes.has(race_id):
		(_species_boxes[race_id] as CheckBox).set_pressed_no_signal(on)
	_on_filter_changed()

## Whether a layer is drawn.
func layer_shown(id: String) -> bool:
	return bool(_layers.get(id, true))

## Whether a star of this class is drawn.  False for every star while the Stars layer is off, so
## one test answers both halves of the filter.
func star_class_shown(cls: String) -> bool:
	if not bool(_layers.get("stars", true)):
		return false
	return bool(_star_classes.get(cls, true))

## Whether a star is drawn, from the two facts the culling pass already has, and in the species
## and intel views the name of an inhabited one, for its species or its intel level.  Uninhabited
## answers to its own box in every view.
func _star_shown(colonised: bool, faction: String, star_name: String = "") -> bool:
	if (_view != VIEW_SPECIES and _view != VIEW_INTEL) or (not colonised and faction == ""):
		return star_class_shown(star_class(colonised, faction))
	if not bool(_layers.get("stars", true)):
		return false
	if _view == VIEW_INTEL:
		return intel_shown(STAR_CLASS_OURS if colonised
			else str(_intel_level.get(star_name, INTEL_DETECTED)))
	return species_shown(SPECIES_HUMAN if colonised else str(_star_race.get(star_name, "")))

## Whether systems at one intel level (or our own, STAR_CLASS_OURS) are drawn in the intel view.
func intel_shown(id: String) -> bool:
	return bool(_intel_shown.get(id, true))

## Show or hide one intel level in the intel view.
func set_intel_shown(id: String, on: bool) -> void:
	_intel_shown[id] = on
	if _intel_boxes.has(id):
		(_intel_boxes[id] as CheckBox).set_pressed_no_signal(on)
	_on_filter_changed()

## Turn a layer on or off from outside the panel (the console, a test, a future hotkey).
func set_layer_shown(id: String, on: bool) -> void:
	if not _layers.has(id):
		return
	_layers[id] = on
	if _layer_boxes.has(id):
		(_layer_boxes[id] as CheckBox).set_pressed_no_signal(on)
	_on_filter_changed()

## Turn one class of star on or off.
func set_star_class_shown(cls: String, on: bool) -> void:
	if not _star_classes.has(cls):
		return
	_star_classes[cls] = on
	if _class_boxes.has(cls):
		(_class_boxes[cls] as CheckBox).set_pressed_no_signal(on)
	_on_filter_changed()

## Everything that has to happen when the filter moves.
func _on_filter_changed() -> void:
	_filter_version += 1
	# The sub-options mean nothing while the layer above them is off, and a live checkbox that
	# does nothing is worse than a greyed one.
	var stars_on: bool = bool(_layers.get("stars", true))
	for cls: String in _class_boxes:
		(_class_boxes[cls] as CheckBox).disabled = not stars_on
	for rid: String in _species_boxes:
		(_species_boxes[rid] as CheckBox).disabled = not stars_on
	for iid: String in _intel_boxes:
		(_intel_boxes[iid] as CheckBox).disabled = not stars_on
	# A selection that is no longer drawn is dropped rather than left pointing at nothing: the
	# launch panel and the info box both read it, and a ring around a hidden star is a ghost.
	_resolve_selection()
	if _selected >= 0:
		var stars: Array = all_stars()
		if _selected < stars.size():
			var nm: String = str((stars[_selected] as Dictionary)["name"])
			if not _star_shown(_colonized.has(nm), str(_factions.get(nm, "")), nm):
				_selected = -1
				_update_launch_ui()
				star_selected.emit(selected_star())
	if _selected_cluster >= 0 and not layer_shown("clusters"):
		_selected_cluster = -1
		_update_launch_ui()
		star_selected.emit(selected_star())
	# The cached cluster sort is keyed on the view, and this is part of the view now.
	_cl_key = []
	queue_redraw()

## Build the top-right layer filter: what the map draws, and which stars.
##
## It doubles as the legend.  The map is colour-coded by what is in a system and nothing on
## screen said which colour meant what; the class list has to carry those colours anyway, so
## naming each one next to its own swatch costs nothing and answers a question the map was
## leaving open.
func _build_layer_ui() -> void:
	_layer_ui = PanelContainer.new()
	_layer_ui.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_layer_ui.offset_right = -LAUNCH_UI_GAP
	_layer_ui.offset_left = -LAUNCH_UI_GAP
	_layer_ui.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_layer_ui.offset_top = LAUNCH_UI_GAP
	_layer_ui.offset_bottom = LAUNCH_UI_GAP
	_layer_ui.grow_vertical = Control.GROW_DIRECTION_END
	add_child(_layer_ui)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	var mc := MarginContainer.new()
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(m, 8)
	mc.add_child(vb)
	_layer_ui.add_child(mc)

	# The view, above the filter: how stars are coloured, before which of them are drawn.
	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", 2)
	var vgroup := ButtonGroup.new()
	for v: Dictionary in VIEWS:
		var vid: String = str(v["id"])
		var vbtn := Button.new()
		vbtn.text = str(v["label"])
		vbtn.tooltip_text = str(v["tip"])
		vbtn.toggle_mode = true
		vbtn.button_group = vgroup
		vbtn.button_pressed = vid == _view
		vbtn.focus_mode = Control.FOCUS_NONE
		vbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbtn.add_theme_font_size_override("font_size", 11)
		vbtn.toggled.connect(func(on: bool) -> void:
			if on:
				set_view(vid))
		UISound.mark(vbtn, UISound.SELECT)
		vrow.add_child(vbtn)
		_view_buttons[vid] = vbtn
	vb.add_child(vrow)
	vb.add_child(HSeparator.new())

	_layer_boxes["stars"] = _layer_box(vb, "Stars", "stars",
		"Every catalogued and generated star. The classes below refine which of them.")
	# The star classes are indented under the layer they belong to, so the nesting is visible
	# rather than something to be worked out from the wording.
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 14)
	var cvb := VBoxContainer.new()
	cvb.add_theme_constant_override("separation", 1)
	indent.add_child(cvb)
	vb.add_child(indent)
	_species_box_list = VBoxContainer.new()
	_species_box_list.add_theme_constant_override("separation", 1)
	_species_box_list.visible = false
	_intel_box_list = VBoxContainer.new()
	_intel_box_list.add_theme_constant_override("separation", 1)
	_intel_box_list.visible = false
	for ic: Dictionary in INTEL_CLASSES:
		var iid: String = str(ic["id"])
		var ib := _filter_box(ic["color"], func(on: bool) -> void: set_intel_shown(iid, on))
		ib.text = str(ic["label"])
		ib.button_pressed = true
		ib.tooltip_text = str(ic["tip"])
		_intel_box_list.add_child(ib)
		_intel_boxes[iid] = ib
	for c: Dictionary in STAR_CLASSES:
		var cls: String = str(c["id"])
		_star_classes[cls] = true
		# The species view's list stands where the alignment classes do, above the one box all
		# the views share.
		if cls == STAR_CLASS_EMPTY:
			cvb.add_child(_species_box_list)
			cvb.add_child(_intel_box_list)
		var cb := _filter_box(c["color"], func(on: bool) -> void: set_star_class_shown(cls, on))
		cb.text = str(c["label"])
		cb.button_pressed = true
		cb.tooltip_text = str(c.get("tip", ""))
		cvb.add_child(cb)
		_class_boxes[cls] = cb
	_refresh_view_boxes()

	_layer_boxes["clusters"] = _layer_box(vb, "Clusters", "clusters",
		"The generated cluster shell — everything too far to resolve star by star.")
	_layer_boxes["galaxies"] = _layer_box(vb, "Galaxies", "galaxies",
		"The extragalactic layer, out in the far decades.")
	_layer_boxes["regions"] = _layer_box(vb, "Our regions", "regions",
		"Galaxy regions humanity has settled, by how much of each is ours: solid where most of it is, faint where settlement has only begun. The same tiles the galaxy map paints green.")
	_layer_boxes["front"] = _layer_box(vb, "Rival front", "front",
		"Volumes taken by somebody else's self-replicating probes. Solid where they hold it outright and your swarm will not fly there; faint where it is still contested and still yours to race for.")


## One box of the star list, in the colour it stands for: the swatch is the point, since this list
## is the only place the map says what its colours mean.
func _filter_box(col: Color, on_toggled: Callable) -> CheckBox:
	var cb := CheckBox.new()
	cb.add_theme_font_size_override("font_size", 11)
	cb.add_theme_color_override("font_color", col)
	cb.add_theme_color_override("font_hover_color", col)
	cb.add_theme_color_override("font_pressed_color", col)
	cb.toggled.connect(on_toggled)
	return cb

## One top-level layer checkbox.
func _layer_box(parent: Control, label: String, id: String, tip: String) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = label
	cb.button_pressed = true
	cb.tooltip_text = tip
	cb.add_theme_font_size_override("font_size", 12)
	cb.toggled.connect(func(on: bool) -> void: set_layer_shown(id, on))
	parent.add_child(cb)
	return cb


## Build the bottom-docked launch sub-panel (speed slider + Launch button).
func _build_launch_ui() -> void:
	_launch_ui = PanelContainer.new()
	# Docked bottom-right, sitting just clear of the bottom edge and growing UPWARD.
	#
	# It used to pin both offsets (-420 top, -220 bottom), which is a fixed 200 px box however
	# much is in it — the comment claimed it grew with its content but the geometry did not
	# allow that, so a target with a long intel block was squeezed into the same height as an
	# empty one.  Anchoring top and bottom together at the bottom edge and growing toward BEGIN
	# lets the layout push the top edge up by exactly the content's height.
	_launch_ui.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	# LAUNCH_UI_WIDTH is now a FLOOR, not a cap: pinning both horizontal offsets fixed the panel
	# at exactly that width however long its buttons were, so a stock count ran off the edge.
	_launch_ui.custom_minimum_size = Vector2(LAUNCH_UI_WIDTH, 0)
	# Bound to the right edge and grown leftward, the same trick the vertical axis uses below:
	# both offsets meet at one point and the grow direction decides which edge the content moves.
	# The panel's right edge is therefore always LAUNCH_UI_GAP in from the map's, whatever is in
	# it, and everything it gains extends away from that edge.
	_launch_ui.offset_right = -LAUNCH_UI_GAP
	_launch_ui.offset_left = -LAUNCH_UI_GAP
	_launch_ui.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	# Zero height at the bottom margin; grow_vertical expands the TOP edge to fit the content.
	_launch_ui.offset_top = -LAUNCH_UI_GAP
	_launch_ui.offset_bottom = -LAUNCH_UI_GAP
	_launch_ui.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_launch_ui.hide()
	add_child(_launch_ui)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var mc := MarginContainer.new()
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(m, 8)
	mc.add_child(vb)
	_launch_ui.add_child(mc)

	# Guidance about the buttons, in the corner the buttons are in. The star's name, distance and
	# everything else about it is the bottom-left readout's.
	_action_hint = Label.new()
	_action_hint.add_theme_font_size_override("font_size", 11)
	_action_hint.modulate = UIPalette.DIM
	_action_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_hint.custom_minimum_size = Vector2(360, 0)
	_action_hint.text = "Pick an action to set speed / acceleration / number and confirm."
	vb.add_child(_action_hint)

	# ── A colony of our own: what its people have become, and the trade in it ──
	# Only a settled world shows these.  A colony four hundred light-years out is autonomous in
	# every way that matters, and what can usefully cross that gap is its genetic data — so the
	# offer belongs on the system itself, next to the distance that prices it.
	_lineage_btn = Button.new()
	_lineage_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lineage_btn.hide()
	_lineage_btn.pressed.connect(func() -> void:
		var s: String = selected_star()
		if s != "":
			lineage_requested.emit(s))
	vb.add_child(_lineage_btn)

	# Splicing a sequence into a world.  A dropdown rather than a button per
	# life history: the archive grows, and three buttons that are usually absent is a panel that
	# changes shape every time a transfer lands.
	_breed_opt = OptionButton.new()
	_breed_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_breed_opt.fit_to_longest_item = false
	_breed_opt.clip_text = true
	_breed_opt.hide()
	_breed_opt.item_selected.connect(func(i: int) -> void:
		var s: String = selected_star()
		if i > 0 and s != "" and i - 1 < _breed_ids.size():
			lineage_direct_requested.emit(s, str(_breed_ids[i - 1])))
	vb.add_child(_breed_opt)

	# Each action button opens the configuration dialog for that action (speed / acceleration /
	# number to send) with a live cost readout and a confirm — nothing fires on
	# the button press itself.
	_launch_btn = Button.new()
	_launch_btn.text = "Launch colony ship…"
	_launch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_launch_btn.pressed.connect(func(): _open_action_dialog("colonize"))
	vb.add_child(_launch_btn)

	_probe_btn = Button.new()
	_probe_btn.text = "Send recon probe…"
	_probe_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_probe_btn.add_theme_color_override("font_color", UIPalette.COLONIES)
	_probe_btn.pressed.connect(func(): _open_action_dialog("probe"))

	vb.add_child(_probe_btn)

	_vn_btn = Button.new()
	_vn_btn.text = "Seed von Neumann probe…"
	_vn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vn_btn.add_theme_color_override("font_color", UIPalette.HEADER)
	_vn_btn.tooltip_text = "Send a crafted von Neumann Probe. It colonises the star and builds fresh probes there, which leave for the next systems on their own — one launch eventually reaches everything."
	_vn_btn.pressed.connect(func(): _open_action_dialog("vnprobe"))
	vb.add_child(_vn_btn)

	# Every weapon behind one button: it opens a panel to choose which (see
	# _build_weapon_picker), and the choice opens that weapon's own dialog.
	_fire_btn = Button.new()
	_fire_btn.text = "Fire weapon…"
	_fire_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fire_btn.add_theme_color_override("font_color", UIPalette.BAD)
	_fire_btn.pressed.connect(_open_weapon_picker)
	vb.add_child(_fire_btn)

	_contact_btn = _diplo_button("Contact", func(): _emit_message("contact"))
	_ally_btn    = _diplo_button("Alliance", func(): _emit_message("ally"))
	_trade_btn   = _diplo_button("Trade…", func():
		var n := selected_star()
		if n != "":
			trade_requested.emit(n))
	_war_btn     = _diplo_button("Declare war", func(): _emit_message("war"))
	# Aiming the star itself sits with the other things you can do to a selected star.  It only
	# appears once there are mirrors to aim (see set_thruster_state).
	_thrust_btn  = _diplo_button("Aim thruster", func():
		var n := selected_star()
		if n != "":
			thrust_aim_requested.emit(n))
	_thrust_btn.visible = false
	vb.add_child(_contact_btn)
	vb.add_child(_ally_btn)
	vb.add_child(_trade_btn)
	vb.add_child(_war_btn)
	vb.add_child(_thrust_btn)

	_build_action_dialog()
	_build_weapon_picker()

func _diplo_button(label: String, handler: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(handler)
	return b

func _emit_message(kind: String) -> void:
	var n := selected_star()
	if n != "":
		message_requested.emit(n, kind)

# ── Action configuration dialog ────────────────────────────────────────────────

## Build the modal dialog (hidden) that a launchable/laser button opens.  It holds every
## editable control; rows are shown/hidden per action in _open_action_dialog.
func _build_action_dialog() -> void:
	_dialog_backdrop = ColorRect.new()
	_dialog_backdrop.color = UIPalette.SHADE   # dims the map behind the dialog
	_dialog_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP   # modal — eats clicks behind it
	_dialog_backdrop.hide()
	_dialog_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_dialog_backdrop)

	_action_dialog = PanelContainer.new()
	_action_dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	# Grown out from the centre both ways.  The preset is struck while the panel is still empty,
	# so it pins the TOP-LEFT corner to the middle of the map and the content then grew right and
	# down from there: the dialog hung half its width and height off centre.
	_action_dialog.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_action_dialog.grow_vertical = Control.GROW_DIRECTION_BOTH
	_action_dialog.custom_minimum_size = Vector2(380, 0)
	_action_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog_backdrop.add_child(_action_dialog)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	var mc := MarginContainer.new()
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(m, 14)
	mc.add_child(vb)
	_action_dialog.add_child(mc)

	_dlg_title = Label.new()
	_dlg_title.add_theme_font_size_override("font_size", 15)
	_dlg_title.modulate = UIPalette.TITLE
	vb.add_child(_dlg_title)

	# Max speed (γ) — log slider, identical range to the old inline control.
	_dlg_speed_row = _dlg_slider_row("Max speed", -3.0, log(MAX_GAMMA - 1.0) / log(10.0), 0.02, -1.0)
	_speed_slider = _dlg_speed_row.get_meta("slider")
	_dlg_speed_val = _dlg_speed_row.get_meta("value")
	vb.add_child(_dlg_speed_row)

	# Max acceleration — log slider (m/s²).
	_dlg_accel_row = _dlg_slider_row("Max accel", -3.0, 4.0, 0.05, -1.0)
	_accel_slider = _dlg_accel_row.get_meta("slider")
	_dlg_accel_val = _dlg_accel_row.get_meta("value")
	vb.add_child(_dlg_accel_row)

	# Number to send (weapons only) — a spinbox capped at the crafted stock on hand.
	_dlg_count_row = HBoxContainer.new()
	_dlg_count_row.add_theme_constant_override("separation", 8)
	var cl := Label.new()
	cl.text = "Number to send"
	cl.custom_minimum_size = Vector2(120, 0)
	cl.add_theme_font_size_override("font_size", 11)
	_dlg_count_row.add_child(cl)
	_dlg_count = SpinBox.new()
	_dlg_count.min_value = 1
	_dlg_count.max_value = 1
	_dlg_count.step = 1
	_dlg_count.value = 1
	_dlg_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dlg_count.value_changed.connect(func(_v): _update_dialog_info())
	_dlg_count_row.add_child(_dlg_count)
	vb.add_child(_dlg_count_row)

	# The default salvo (weapons only) — how many go at any system unless changed here.  Not capped
	# at the stock on hand: it is a standing order, and the stock is what it is on the day.
	_dlg_default_row = HBoxContainer.new()
	_dlg_default_row.add_theme_constant_override("separation", 8)
	var dl := Label.new()
	dl.text = "Default at any system"
	dl.custom_minimum_size = Vector2(120, 0)
	dl.add_theme_font_size_override("font_size", 11)
	_dlg_default_row.add_child(dl)
	_dlg_default = SpinBox.new()
	_dlg_default.min_value = 1
	_dlg_default.max_value = 1000000
	_dlg_default.step = 1
	_dlg_default.value = 1
	_dlg_default.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dlg_default.value_changed.connect(_on_default_salvo_changed)
	_dlg_default_row.add_child(_dlg_default)
	vb.add_child(_dlg_default_row)

	# Probe orders (von Neumann only): what it does on arrival.  How it treats whoever it finds
	# is the Contact Doctrine's, which is civilisation-wide: there was a Doctrine row here, and
	# nothing ever read what it set.
	_dlg_mission_row  = _make_option_row(vb, "Mission", DoctrineData.PROBE_MISSIONS)

	_dlg_info = Label.new()
	_dlg_info.add_theme_font_size_override("font_size", 11)
	_dlg_info.modulate = UIPalette.TEXT
	_dlg_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dlg_info.custom_minimum_size = Vector2(340, 0)
	vb.add_child(_dlg_info)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	_dlg_confirm = Button.new()
	_dlg_confirm.text = "Confirm"
	_dlg_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dlg_confirm.pressed.connect(_on_dialog_confirm)
	UISound.mark(_dlg_confirm, UISound.SELECT)
	btn_row.add_child(_dlg_confirm)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(_close_action_dialog)
	UISound.mark(cancel, UISound.BACK)
	btn_row.add_child(cancel)
	vb.add_child(btn_row)

## Build a labelled slider row with a right-aligned value readout; the HSlider and value Label
## are stashed as metadata so the caller can wire them up.
func _dlg_slider_row(label: String, lo: float, hi: float, step: float, val: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(96, 0)
	l.add_theme_font_size_override("font_size", 11)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(_v): _update_dialog_info())
	row.add_child(s)
	var v := Label.new()
	v.custom_minimum_size = Vector2(104, 0)
	v.add_theme_font_size_override("font_size", 11)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	row.set_meta("slider", s)
	row.set_meta("value", v)
	return row

## An option row for the dialog: a label and a dropdown, used for a probe's mission.  It
## re-costs the flight when changed, since the mission decides the probe's mass.
func _make_option_row(parent: Control, label: String, entries: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(96, 0)
	l.add_theme_font_size_override("font_size", 11)
	row.add_child(l)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(entries.size()):
		opt.add_item(str((entries[i] as Dictionary)["name"]), i)
	opt.item_selected.connect(func(_i: int) -> void: _update_dialog_info())
	row.add_child(opt)
	row.set_meta("opt", opt)
	parent.add_child(row)
	return row

## Open the dialog for `kind`, showing only the rows that action needs.  Buttons are disabled
## when an action is unavailable, so this only ever opens for a valid, affordable-in-principle move.
func _open_action_dialog(kind: String, target: String = "") -> void:
	if _dialog_backdrop == null:
		return
	var star := target if target != "" else selected_star()
	if star == "" or _colonized.has(star):
		return
	_dlg_kind = kind
	_dlg_target = star
	var is_laser := kind == "laser"
	var wants_count := _counted_weapon(kind)
	_dlg_speed_row.visible  = not is_laser
	_dlg_accel_row.visible  = not is_laser
	_dlg_count_row.visible  = wants_count
	_dlg_default_row.visible = wants_count
	# A von Neumann probe carries its ORDERS: what to do on arrival.  They are copied into every
	# probe it goes on to build, so this is the last moment they can be chosen.
	var is_vn := kind == "vnprobe"
	_dlg_mission_row.visible  = is_vn
	if wants_count:
		var stock: int = {"berserker": _berserker_stock, "fleet": _fleet_stock}.get(kind, _missile_stock)
		var dflt: int = _weapon_default(_weapon_item(kind))
		_dlg_count.min_value = 1
		_dlg_count.max_value = maxi(1, stock)
		_dlg_count.value = mini(dflt, maxi(1, stock))
		_dlg_default.set_value_no_signal(dflt)
		if kind == "missile":
			_dlg_default.tooltip_text = "How many missiles go at any system unless this is changed: here, and in every strike the contact doctrine makes."
		elif kind == "fleet":
			_dlg_default.tooltip_text = "How many warships make up a fleet sent at any system unless this is changed."
		else:
			_dlg_default.tooltip_text = "How many berserker seeds go at any system unless this is changed."
	var titles := {
		"colonize": "Launch colony ship", "probe": "Send recon probe",
		"berserker": "Launch berserkers", "missile": "Fire missiles", "laser": "Fire orbital laser",
		"fleet": "Send attack fleet",
		"vnprobe": "Seed von Neumann probe"}
	_dlg_title.text = "%s  →  %s" % [str(titles.get(kind, "Launch")), star]
	_update_dialog_info()
	if _weapon_picker:
		_weapon_picker.hide()
	_action_dialog.show()
	_dialog_backdrop.show()

func _close_action_dialog() -> void:
	if _dialog_backdrop:
		_dialog_backdrop.hide()
	_dlg_kind = ""
	_dlg_target = ""

## The crafted item a counted weapon launches.
static func _weapon_item(kind: String) -> String:
	match kind:
		"berserker":
			return "Berserker"
		"fleet":
			return "Warship"
	return "Missile"

## Whether `kind` is a weapon sent in numbers, with a default salvo.
static func _counted_weapon(kind: String) -> bool:
	return kind == "berserker" or kind == "missile" or kind == "fleet"

func _weapon_default(item: String) -> int:
	return maxi(1, int(_weapon_defaults.get(item, 1)))

## Game's standing salvo per weapon, pushed on refresh.  Not written into an open dialog: the
## player may be typing in it.
func set_weapon_defaults(d: Dictionary) -> void:
	for item: String in _weapon_defaults.keys():
		_weapon_defaults[item] = maxi(1, int(d.get(item, _weapon_defaults[item])))

## The default salvo was changed in the dialog: it is the player's standing order from now on,
## and this launch follows it as far as the stock on hand allows.
func _on_default_salvo_changed(v: float) -> void:
	if not _counted_weapon(_dlg_kind):
		return
	var item: String = _weapon_item(_dlg_kind)
	var n: int = maxi(1, int(v))
	_weapon_defaults[item] = n
	weapon_default_changed.emit(item, n)
	_dlg_count.value = mini(n, int(_dlg_count.max_value))

## The panel the Fire weapon button opens: one row per weapon, each saying whether it can be
## fired and opening its own dialog when chosen.  Lives on the same backdrop as the dialog, so
## it is modal in the same way and a click outside closes it.
func _build_weapon_picker() -> void:
	_weapon_picker = PanelContainer.new()
	_weapon_picker.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_weapon_picker.grow_horizontal = Control.GROW_DIRECTION_BOTH   # centred: see _build_action_dialog
	_weapon_picker.grow_vertical = Control.GROW_DIRECTION_BOTH
	_weapon_picker.custom_minimum_size = Vector2(380, 0)
	_weapon_picker.mouse_filter = Control.MOUSE_FILTER_STOP
	_weapon_picker.hide()
	_dialog_backdrop.add_child(_weapon_picker)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	var mc := MarginContainer.new()
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(m, 14)
	mc.add_child(vb)
	_weapon_picker.add_child(mc)
	_picker_title = Label.new()
	_picker_title.add_theme_font_size_override("font_size", 15)
	_picker_title.modulate = UIPalette.TITLE
	vb.add_child(_picker_title)
	_missile_btn = _picker_button("Fire missiles…", UIPalette.WARN, "missile")
	vb.add_child(_missile_btn)
	_berserker_btn = _picker_button("Send berserkers…", UIPalette.BAD, "berserker")
	vb.add_child(_berserker_btn)
	_fleet_btn = _picker_button("Send attack fleet…", STATUS_COL_ALLIED, "fleet")
	vb.add_child(_fleet_btn)
	_laser_btn = _picker_button("Fire laser…", UIPalette.TITLE, "laser")
	vb.add_child(_laser_btn)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(_close_action_dialog)
	UISound.mark(cancel, UISound.BACK)
	vb.add_child(cancel)

func _picker_button(label: String, col: Color, kind: String) -> Button:
	var b := Button.new()
	b.text = label
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_color_override("font_color", col)
	b.pressed.connect(func() -> void: _open_action_dialog(kind, _dlg_target))
	return b

## Open the weapon chooser on the selected system.  It holds that system as its target, the way
## the dialog does, so a selection moved while it is up does not redirect the weapon.
func _open_weapon_picker() -> void:
	if _weapon_picker == null:
		return
	var star := selected_star()
	if star == "" or _colonized.has(star):
		return
	_dlg_kind = ""
	_dlg_target = star
	_update_launch_ui()            # each weapon's row, for this system and the stock on hand
	_picker_title.text = "Fire weapon  →  %s" % star
	_action_dialog.hide()
	_weapon_picker.show()
	_dialog_backdrop.show()

## Whether the dialog's target can still be fired at: still on the map — a star in the catalogue
## or a cluster in the loaded patch — and not a colony of ours, which the dialog never opens on.
func _dlg_target_valid() -> bool:
	return _dlg_target != "" and not _colonized.has(_dlg_target) and _target_pos(_dlg_target, [])

## Distance (ly) of the dialog's target from where Sol is, which is what Game prices the launch
## on — the same measure as _selected_dist, for the star the dialog is aimed at.
func _dlg_dist() -> float:
	var out: Array = []
	if not _target_pos(_dlg_target, out):
		return 0.0
	return ((out[0] as Vector3) - SolarSystem.sol_position()).length()

## Clicking the dimmed area outside the dialog cancels it.
func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		UISound.play(UISound.BACK)
		_close_action_dialog()

## Recompute the dialog's live cost/summary readout and enable/disable Confirm on affordability.
func _update_dialog_info() -> void:
	if _dlg_info == null or _dlg_kind == "":
		return
	if _dlg_kind == "vnprobe":
		_gate_vn_missions()
	var dist := _dlg_dist()
	if _dlg_speed_val:
		_dlg_speed_val.text = _fmt_speed(_selected_gamma())
	if _dlg_accel_val:
		_dlg_accel_val.text = _fmt_accel(_selected_accel())
	var affordable := true
	var text := ""
	if _dlg_kind == "laser":
		var lc := StarMapPanel.laser_energy(dist)
		affordable = lc <= _avail_energy
		text = "Light-speed pulse  ·  %s energy%s" % [
			Units.format_si(lc, "J"), "" if affordable else "   ✗ insufficient energy"]
	else:
		var g := _selected_gamma()
		var a := _selected_accel()
		var plan := StarMapPanel.plan_flight(dist, g, a)
		var years := float(plan["years"])
		var per := float(plan["energy"])
		var count := 1
		match _dlg_kind:
			"berserker":
				per *= BERSERKER_MASS_FRAC
				count = int(_dlg_count.value)
			"missile":
				per *= MISSILE_MASS_FRAC
				count = int(_dlg_count.value)
			"fleet":
				per *= FLEET_MASS_FRAC
				count = int(_dlg_count.value)
			"probe":
				per *= PROBE_MASS_FRAC
			"colonize":
				per *= _colony_mass_mult
			"vnprobe":
				per *= DoctrineData.mission_mass_frac(_selected_mission())
		var total := per * float(count)
		affordable = total <= _avail_energy
		var speed_str := _fmt_speed(g)
		if not bool(plan["reaches"]):
			speed_str += " (peaks %s)" % _fmt_speed(float(plan["peak_gamma"]))
		var tail := "" if count <= 1 else "  ·  ×%d = %s total" % [count, Units.format_si(total, "J")]
		# The loss risk, next to the speed that sets it. Stated flatly and with no advice: the
		# player can read a percentage and the slider is right there (VOICE.md).
		# Only for the craft Game rolls it for (Game._flight_survives): a colony ship and either
		# kind of probe.  Weapons are not rolled, and quoting them a risk that never came steered
		# the player to a slower salvo for nothing.
		var risk_str: String = ""
		if _dlg_kind in ["colonize", "probe", "vnprobe"]:
			var risk: float = loss_chance(dist, float(plan["peak_gamma"]))
			risk_str = "  ·  " + ("<0.1% loss risk" if risk < 0.001 \
				else "%.1f%% loss risk" % (risk * 100.0))
		text = "%s  ·  %s  ·  %s travel  ·  %s each%s%s%s" % [
			speed_str, _fmt_accel(a), _fmt_years(years), Units.format_si(per, "J"),
			tail, risk_str, "" if affordable else "   ✗ insufficient energy"]
		if _dlg_kind == "fleet":
			text += "\n" + fleet_odds_text(_intel.get(_dlg_target, {}), count)
		if _dlg_kind == "vnprobe":
			# Say what the orders actually commit to — a probe cannot be recalled or re-tasked.
			var mi: Dictionary = DoctrineData.get_mission(_selected_mission())
			text += "\n%s  %s" % [str(mi["name"]), str(mi["desc"])]
	# Something already in flight, or a standing that has changed under the open dialog.
	var refused: String = _refusal(_dlg_target, _dlg_kind)
	if refused != "":
		text += "\n✗ " + refused
	_dlg_info.text = text
	if _dlg_confirm:
		_dlg_confirm.disabled = not affordable or refused != ""

## The probe orders currently selected in the dialog.
func _selected_mission() -> String:
	if _dlg_mission_row == null:
		return DoctrineData.DEFAULT_MISSION
	var i: int = (_dlg_mission_row.get_meta("opt") as OptionButton).selected
	return str((DoctrineData.PROBE_MISSIONS[maxi(i, 0)] as Dictionary)["id"])

## Offer only the missions Game will fly to the dialog's target.  At a system holding a known
## civilisation a mission that claims it is refused (Game._on_vn_probe_requested), while a
## surveyor or a relay is not — so those stay open and the claiming ones are greyed, and a
## claiming mission left selected from an earlier dialog gives way to the default.
func _gate_vn_missions() -> void:
	if _dlg_mission_row == null:
		return
	var opt: OptionButton = _dlg_mission_row.get_meta("opt")
	var inhabited: bool = _intel.has(_dlg_target)
	for i in range(DoctrineData.PROBE_MISSIONS.size()):
		var mid: String = str((DoctrineData.PROBE_MISSIONS[i] as Dictionary)["id"])
		opt.set_item_disabled(i, inhabited and DoctrineData.mission_claims(mid))
	if opt.is_item_disabled(maxi(opt.selected, 0)):
		for i in range(DoctrineData.PROBE_MISSIONS.size()):
			if str((DoctrineData.PROBE_MISSIONS[i] as Dictionary)["id"]) == DoctrineData.DEFAULT_MISSION:
				opt.select(i)
				break

## Commit the configured action at the star the dialog was opened on (weapons carry the salvo
## count).  A target that has since left the map or become ours is not fired at.
func _on_dialog_confirm() -> void:
	var star := _dlg_target
	if not _dlg_target_valid():
		_close_action_dialog()
		return
	var g := _selected_gamma()
	var a := _selected_accel()
	match _dlg_kind:
		"colonize":
			colonize_requested.emit(star, g, a)
		"probe":
			probe_requested.emit(star, g, a)
		"vnprobe":
			vn_probe_requested.emit(star, g, a, _selected_mission())
		"berserker":
			berserker_requested.emit(star, g, a, int(_dlg_count.value))
		"missile":
			missile_requested.emit(star, g, a, int(_dlg_count.value))
		"fleet":
			fleet_requested.emit(star, g, a, int(_dlg_count.value))
		"laser":
			laser_requested.emit(star)
	_close_action_dialog()

## Animate the in-transit dashed lines + attack pulses while the map is visible.
func _process(delta: float) -> void:
	if visible and (not _missions.is_empty() or not _attacks.is_empty() or not _incoming.is_empty()):
		_dash_phase = fmod(_dash_phase + delta * 24.0, 1.0e6)
		# Carry the calendar forward at the game's own rate between refreshes.  seconds_per_day
		# is the clock both time modes run on, so this tracks the fast rungs as well as the slow
		# ones.  The pause flags cover game over too, which sets SolarSystem.paused.
		if not (SolarSystem.paused or SolarSystem.ui_paused):
			_flight_year += delta / maxf(SolarSystem.seconds_per_day, 1.0e-12) / 365.25
		queue_redraw()

## Resolve each galaxy's RA/Dec/distance into the cartesian frame the stars use, and
## record its comoving direction + base distance so cosmic expansion can push it outward
## later (unbound galaxies only — Local Group members stay put).
func _build_galaxies() -> void:
	_galaxies.clear()
	for g: Dictionary in GALAXIES:
		var entry := g.duplicate()
		var pos := _equatorial_to_xyz(float(g["ra_h"]), float(g["dec_deg"]), float(g["dist"]))
		entry["pos"] = pos
		entry["dir"] = pos.normalized()
		entry["base_dist"] = float(g["dist"])
		entry["bound"] = float(g["dist"]) <= LOCAL_GROUP_LY
		_galaxies.append(entry)

## Build the galactic basis, the seeded procedural star field, and the named landmarks.
func _build_galaxy() -> void:
	# Orthonormal galactic axes expressed in the equatorial cartesian frame the map uses:
	#   _g_x → galactic centre, _g_z → North Galactic Pole, _g_y = _g_z × _g_x (l=90).
	_g_x = _equatorial_to_xyz(GC_RA_H, GC_DEC, 1.0).normalized()
	_g_z = _equatorial_to_xyz(NGP_RA_H, NGP_DEC, 1.0).normalized()
	_g_z = (_g_z - _g_x * _g_z.dot(_g_x)).normalized()   # Gram–Schmidt: make the pole ⟂ the centre
	_g_y = _g_z.cross(_g_x).normalized()
	_gc_pos = _g_x * SOL_GC_LY
	_build_landmarks()

## Resolve named landmarks: clusters/nebulae from equatorial coords.
func _build_landmarks() -> void:
	_landmarks.clear()
	for m: Dictionary in LANDMARKS_EQ:
		_landmarks.append({
			"name":  str(m["name"]),
			"pos":   _equatorial_to_xyz(float(m["ra_h"]), float(m["dec_deg"]), float(m["dist"])),
			"kind":  str(m["kind"]),
			"color": m["color"],
			"cluster": "",
		})
	_landmarks_patch = -1

## The patch_version() each landmark's "cluster" was found against.
var _landmarks_patch: int = -1

## Tie every landmark to the generated cluster whose territory holds it, for the patch as it
## stands: "cluster" is that cluster's name, or "" while none of the loaded ones does.
##
## A landmark is part of the cluster it sits in and loads with it.  They used to be drawn at
## their catalogued places whatever was loaded, so Omega Centauri, 47 Tucanae, M13 and the far
## nebulae stood in empty space well past the edge of the clusters on the map.  The three
## globulars are in the halo, above or below the slab the clusters fill, and so belong to none:
## they are not drawn at all.  Redone only when the patch moves.
func _sync_landmark_clusters() -> void:
	if _landmarks_patch == patch_version() and _landmarks_patch >= 0:
		return
	star_clusters()
	_landmarks_patch = patch_version()
	for m: Dictionary in _landmarks:
		m["cluster"] = str(cluster_containing(m["pos"] as Vector3).get("name", ""))

## How strongly a landmark is drawn at this zoom, and 0 when it is not drawn at all — so not
## picked either: its cluster is not loaded, or the zoom band has faded it out.  The draw and the
## right-click both ask this, so what can be clicked is exactly what is on screen.
func _landmark_alpha(m: Dictionary) -> float:
	_sync_landmark_clusters()
	if str(m.get("cluster", "")) == "":
		return 0.0
	return _detail_alpha(_rel(m["pos"]).length())

## Push the cosmic scale factor (≥1) from Game — proper distance of unbound galaxies
## grows by this as the universe ages.
func set_cosmic_scale(s: float) -> void:
	var ns := maxf(s, 1.0)
	if not is_equal_approx(ns, _cosmic_scale):
		_cosmic_scale = ns
		queue_redraw()

## Push the current game year so every star can be drawn and described at its EVOLVED state
## (a star's "age" field is its age at STELLAR_EPOCH; elapsed game years are added on top).
func set_year(y: float) -> void:
	if absf(y - _year) >= 1.0:
		_year = y
		_state_cache.clear()      # every star's evolved state is a function of the year
		queue_redraw()

## Compact luminosity readout in solar luminosities (SI prefixes at the extremes).
##
## The middle of the range is formatted by choosing the decimal count from the magnitude, which
## is what "%.3g" would have done had GDScript's % operator supported it.  It does not — there is
## no g specifier, and using one throws "unsupported format character" and takes the whole draw
## call with it, so selecting any ordinary main-sequence star broke the info box.  politics_page
## documents the same trap.
func _fmt_lum(l: float) -> String:
	if l >= 1000.0 or (l > 0.0 and l < 0.01):
		return Units.format_si(l, "")
	if l >= 100.0:
		return "%.0f" % l
	if l >= 10.0:
		return "%.1f" % l
	if l >= 1.0:
		return "%.2f" % l
	if l >= 0.1:
		return "%.3f" % l
	return "%.4f" % l

## Current age of a star (years) at the present game year: its epoch age plus elapsed time.
func _star_age_now(s: Dictionary) -> float:
	return float(s.get("age", 5.0)) * 1.0e9 + (_year - STELLAR_EPOCH)

## Evolutionary state of a star right now (phase, luminosity, current mass, colour, …).
## Memoised per year: the draw loop asks for this once per visible star per FRAME, and with the
## whole home cell now inside the catalogue that is thousands of stellar-evolution solves for a
## year that only moves on a game tick.  Cleared by set_year.
func _star_state(s: Dictionary) -> Dictionary:
	var key: String = str(s.get("name", ""))
	if key == "":
		return StellarEvolution.state(float(s.get("mass", 1.0)), _star_age_now(s), s["color"])
	if _state_cache.has(key):
		return _state_cache[key]
	var st: Dictionary = StellarEvolution.state(
		float(s.get("mass", 1.0)), _star_age_now(s), s["color"])
	_state_cache[key] = st
	return st

## Radius (R☉) from which the map draws the Sun in the giant size tier, and below which as a
## remnant.  The authored track's lower red-giant branch is 10 R☉; a white dwarf is 0.013 and an
## extinguished star 0.1.
const SOL_GIANT_RADII: float = 10.0
const SOL_REMNANT_RADII: float = 0.2

## The Sun as _star_screen_radius and _draw_star_body want it: { phase, remnant, color }.
##
## The game's Sun is SolarSystem's — its mass after lifting and its stellar age after husbandry —
## run through StarModel, which is what the 3D Sun, engulfment and the swarm's yield all read.
## A catalogue entry of one solar mass aged by the calendar is a different star: it went red at
## 7.6 billion years however young the player had kept the real one.  Only the size tier is read
## from the phase, so it is named from StarModel's radius rather than rebuilt from its stages.
func _sol_state() -> Dictionary:
	var mass: float = SolarSystem.star_mass_msun
	var age: float = SolarSystem.stellar_age(_year)
	var r: float = StarModel.radius_solar_at(age, mass)
	return {
		"phase": "Red giant" if r >= SOL_GIANT_RADII else "Main sequence",
		"remnant": r < SOL_REMNANT_RADII,
		"color": StarModel.appearance_at(age, mass)["color"],
	}

## Equatorial (RA hours, Dec degrees, distance) → cartesian light-years.
func _equatorial_to_xyz(ra_h: float, dec_deg: float, dist_ly: float) -> Vector3:
	var ra := deg_to_rad(ra_h * 15.0)
	var dec := deg_to_rad(dec_deg)
	return Vector3(
		dist_ly * cos(dec) * cos(ra),
		dist_ly * cos(dec) * sin(ra),
		dist_ly * sin(dec))

# ── Public API ────────────────────────────────────────────────────────────────

## Where the galactic centre is, in the map's frame (ly).
func galaxy_center() -> Vector3: return _gc_pos

## Name of the currently selected star, or "" if none.
func selected_star() -> String:
	_resolve_selection()
	if _selected_cluster >= 0:
		return str(star_clusters()[_selected_cluster]["name"])
	return str(all_stars()[_selected]["name"]) if _selected >= 0 else ""

## Re-find the selection by name once the catalogue or the patch has been rebuilt under it.
##
## Everything that reads _selected or _selected_cluster as an index calls this first.  A star
## that has left the catalogue, or a cluster whose tile has been evicted, is no longer anything
## the map can show, so the selection is dropped — and the launch panel, an open dialog and Game
## are told on the next idle frame rather than from inside whatever asked, which may be _draw.
func _resolve_selection() -> void:
	var lost: bool = false
	if _selected >= 0:
		all_stars()                            # rebuilds now, if it is going to
		if _sel_cat != _catalogue_version:
			var keep: String = _sel_star_name
			_selected = int(_name_to_idx.get(keep, -1))
			lost = _selected < 0
	if _selected_cluster >= 0:
		var cl: Array = star_clusters()
		if _sel_patch != _patch_version:
			var keep_c: String = _sel_cluster_name
			var found: int = -1
			for ci in range(cl.size()):
				if str((cl[ci] as Dictionary)["name"]) == keep_c:
					found = ci
					break
			_selected_cluster = found
			lost = lost or found < 0
	if lost:
		_on_selection_lost.call_deferred()

## The selected object has gone: the panel, any dialog open on it and Game all stop describing it.
## (_update_launch_ui closes a dialog whose own target has gone, which this usually is.)
func _on_selection_lost() -> void:
	_update_launch_ui()
	queue_redraw()
	star_selected.emit(selected_star())

## Push interstellar state from Game.gd: which stars are colonised, the in-flight
## colony missions (target name + 0..1 progress), and current energy for the readout.
## Per-cluster alien-held fractions from Game (cluster name → 0..1).
var _cluster_alien: Dictionary = {}

func set_cluster_aliens(fracs: Dictionary) -> void:
	_cluster_alien = fracs
	queue_redraw()

## Per-cluster colonisation fractions from Game (cluster name → 0..1).
func set_cluster_progress(frac: Dictionary) -> void:
	_cluster_frac = frac
	queue_redraw()

## The calendar the flight tracks are placed against, advanced every frame in _process and
## resynced to the simulation on each push.  Game.year_continuous() is the authority; this only
## carries it between refreshes, which arrive on events rather than on a timer.
var _flight_year: float = 0.0

func set_interstellar_state(colonized: Dictionary, missions: Array, energy: float,
		now_year: float = -1.0) -> void:
	# Bumped only when the HOLDINGS actually moved, not on every push.
	#
	# This is called from the UI pass, and the UI pass runs every frame while anything is in
	# flight — so an unconditional bump invalidated the star cache sixty times a second from the
	# moment the player sent their first ship. Measured at six thousand stars: 7.3 ms a frame
	# idle against 46.8 ms with the push, which is the whole of the "the map goes slow once I
	# launch something" report.
	#
	# A value compare of the whole dictionary is exactly what the cache's own comment says it is
	# avoiding — but it is avoiding it against the wrong alternative. The compare costs a
	# fraction of a millisecond; the rebuild it prevents costs forty.
	var moved: bool = colonized != _colonized
	_colonized = colonized
	if moved:
		_marked_version += 1
		_refresh_view_boxes()          # the Human and Ours boxes count them
	_marked_stars = not _colonized.is_empty() or not _factions.is_empty()
	_missions = missions
	_avail_energy = energy
	if now_year >= 0.0:
		_flight_year = now_year
	_update_launch_ui()
	queue_redraw()

## Where anything in flight — craft or weapon — is on its path right now.
##
## A track that carries its flight window is placed off _flight_year, which moves every frame, so
## it travels instead of holding the position it had when the map was last refreshed.  Anything
## without a window falls back to the pushed figure, which is also the guard against a
## zero-length flight.
##
## A craft under power carries its accel→coast→decel fractions and is placed along that profile,
## so it visibly slows into the target.  A laser pulse or a relativistic round does not: it is
## already at speed when it leaves and crosses the gap linearly.
func _track_progress(d: Dictionary) -> float:
	if not d.has("end_year"):
		return float(d.get("progress", 0.0))
	var sy: float = float(d.get("start_year", 0.0))
	var ey: float = float(d.get("end_year", 0.0))
	if ey <= sy:
		return float(d.get("progress", 0.0))
	var tf: float = clampf((_flight_year - sy) / (ey - sy), 0.0, 1.0)
	if not d.has("accel_time_frac"):
		return tf
	return flight_progress(tf, float(d["accel_time_frac"]), float(d["accel_dist_frac"]))

## Whether the home cluster may be picked at all.  Game latches this the first time the player
## holds a star outside the home cell; until then the Sol cluster is territory the player is
## standing in rather than an object to inspect, and a click near the Sun should fall through to
## the Sun.  A selection already standing is dropped if the right is withdrawn (a new run).
func set_home_cluster_selectable(v: bool) -> void:
	if _home_cluster_selectable == v:
		return
	_home_cluster_selectable = v
	_resolve_selection()
	if not v and _selected_cluster >= 0 \
			and bool((star_clusters()[_selected_cluster] as Dictionary).get("is_home", false)):
		_selected_cluster = -1
		_update_launch_ui()
	queue_redraw()

## Whether a cluster index is one the player may select.
func _cluster_pickable(ci: int) -> bool:
	var cl: Array = star_clusters()
	if ci < 0 or ci >= cl.size():
		return false
	if not layer_shown("clusters"):
		return false
	return _home_cluster_selectable or not bool((cl[ci] as Dictionary).get("is_home", false))

## Push alien presence (star name → an attitude to us, "allied" or "unknown"; see
## Game._displayed_factions) for the class highlights.
func set_star_factions(factions: Dictionary) -> void:
	# Same rule as set_interstellar_state: pushed every frame, so bump only on a real change.
	if factions != _factions:
		_marked_version += 1
	_factions = factions
	_marked_stars = not _colonized.is_empty() or not _factions.is_empty()
	queue_redraw()

## Push in-flight attacks (laser pulses + berserker swarms) for the map animation.
func set_attacks(attacks: Array) -> void:
	_attacks = attacks
	queue_redraw()

## Push incoming hostile relativistic missiles: [{ source, target ("sol"|star), progress }].
func set_incoming(incoming: Array) -> void:
	_incoming = incoming
	queue_redraw()

## Push which weapons are available (Orbital Laser built / berserkers / relativistic missiles /
## warships).
func set_weapon_caps(can_laser: bool, can_berserker: bool, can_missile: bool,
		can_fleet: bool = false) -> void:
	_can_laser = can_laser
	_can_berserker = can_berserker
	_can_missile = can_missile
	_can_fleet = can_fleet
	_update_launch_ui()

## Push the player's crafted-weapon stockpile (Missile / Berserker units on hand).
## Crafted von Neumann Probes on hand, so the Seed button can gate on having one.
var _vn_stock: int = 0

## The button's state is _update_launch_ui's to decide, from the stock AND the target: setting it
## here from the stock alone re-enabled it at our own colonies on every refresh.
func set_vn_stock(n: int) -> void:
	if n == _vn_stock:
		return
	_vn_stock = n
	_update_launch_ui()

## How much the standing order's founder group weighs against the standard one: a colony ship's
## launch energy is scaled by it (Game._on_colonize_requested), so the dialog quotes it too.
var _colony_mass_mult: float = 1.0

func set_colony_mass_mult(m: float) -> void:
	_colony_mass_mult = maxf(m, 0.01)

func set_arsenal(missiles: int, berserkers: int, warships: int = 0) -> void:
	_missile_stock = missiles
	_berserker_stock = berserkers
	_fleet_stock = warships
	_update_launch_ui()

## Push per-system alien intel (light-delayed, telescope-limited) for the info readout.
func set_alien_intel(intel: Dictionary) -> void:
	_intel = intel
	if _view == VIEW_INTEL:
		_update_intel_levels()
	_update_launch_ui()

## Push the rival front: the cells it holds, as Sol-relative positions in light-years with the
## share of each.  Pushed on refresh, which is event-driven, not per frame.
func set_front(cells: Array) -> void:
	# Bumped only on a real change, as set_interstellar_state does: this is pushed on every
	# refresh, and the version is what tells _draw_territory to project every cell again.
	if cells != _front:
		_front_version += 1
	_front = cells
	queue_redraw()

## Push our own regions, the same way: Sol-relative positions with the share of each that is ours.
func set_held_regions(cells: Array) -> void:
	if cells != _held_regions:
		_held_regions_version += 1
	_held_regions = cells
	queue_redraw()


## Push the player's own colony infrastructure (colonised star → {dyson, telescopes, lasers}).
func set_colony_intel(intel: Dictionary) -> void:
	_colony_intel = intel
	_update_launch_ui()

## Whether interstellar colony launches are unlocked (Relativistic Navigation researched).
func set_interstellar_unlocked(unlocked: bool) -> void:
	_can_colonize = unlocked
	_update_launch_ui()

## Distance (ly) of the selected star from where Sol IS, or 0.
##
## Not the catalogue's "dist", which is measured from where Sol began.  Game prices every flight
## from Sol's current position (_star_distance_ly), so a dialog quoting the starting distance
## showed a Shkadov-moved player 4.25 ly to Proxima while charging them for 140.
func _selected_dist() -> float:
	_resolve_selection()
	var pos: Vector3
	if _selected_cluster >= 0:
		pos = star_clusters()[_selected_cluster]["pos"]
	elif _selected >= 0:
		pos = all_stars()[_selected]["pos"]
	else:
		return 0.0
	return (pos - SolarSystem.sol_position()).length()

## Current max Lorentz factor γ from the log speed slider (1 + 10^value).
func _selected_gamma() -> float:
	return 1.0 + pow(10.0, _speed_slider.value) if _speed_slider else 2.0

## Current max acceleration (m/s²) from the log slider.
func _selected_accel() -> float:
	return pow(10.0, _accel_slider.value) if _accel_slider else 0.1

## Refresh the launch sub-panel for the current selection + sliders, or hide it.
func _update_launch_ui() -> void:
	if _launch_ui == null:
		return
	# An open dialog is about its own target, not the selection, so it is kept current — or
	# closed, once that target has left the map or become ours — whatever is selected now.
	if _dialog_backdrop and _dialog_backdrop.visible:
		if _dlg_target_valid():
			_update_dialog_info()
		else:
			_close_action_dialog()
	var star := selected_star()
	if star == "":
		_launch_ui.hide()
		# Nothing is selected, so nothing is known: cleared rather than left behind, because the
		# readout draws whatever is in these and the next selection may be a star with no intel.
		_intel_text = ""
		_target_text = ""
		return
	_launch_ui.show()
	# Known-infrastructure listing for a detected alien system (shown for any selection above).
	_intel_text = _intel_block(star)
	var dist: float = _selected_dist()
	if _colonized.has(star):
		_target_text = "A human colony orbits this star.\n%s" % _colony_infra_block(star)
		_launch_btn.disabled = true
		_launch_btn.text = "Colonised"
		_launch_btn.tooltip_text = "%s is a colony of ours." % star
		# Game seeds no probe at a star that is already ours, so the button is shut here too
		# rather than left as the previous selection had it.
		if _vn_btn:
			_vn_btn.disabled = true
			_vn_btn.text = "Seed von Neumann probe…"
			_vn_btn.tooltip_text = "%s is already a colony." % star
		_show_lineage_block(true)
		_update_weapon_buttons(dist, true)
		return
	_show_lineage_block(false)
	# No energy figure here.  The reserve is the home grid's, and it has nothing to do with the
	# star being looked at: it is a property of the civilisation, not of the target, and shown on
	# an uncolonised system it read as a fact about that system.  What a launch costs and whether
	# it can be paid for belong to the action dialog, where the speed and count that set the cost
	# are actually chosen — see _update_dialog_info.
	# What to do with the buttons is on the buttons' own panel (_action_hint); the readout says
	# what is at the star, and at an uninhabited one there is nothing beyond its physics.
	_target_text = ""
	# A detected civilisation makes the system a neighbour, not a site.  Blocked here rather
	# than refused on confirm, so the map says why before the player commits to anything.
	var inhabited: bool = _intel.has(star)
	if inhabited:
		_launch_btn.disabled = true
		_launch_btn.text = "Inhabited — cannot be colonised"
		_launch_btn.tooltip_text = "%s already holds a civilisation." % star
	elif not _can_colonize:
		# Interstellar flight not yet unlocked — show the target's data but block the launch.
		_launch_btn.disabled = true
		_launch_btn.text = "Colony ship — research Relativistic Navigation"
		_launch_btn.tooltip_text = ""
	elif _refusal(star, "colonize") != "":
		_launch_btn.disabled = true
		_launch_btn.text = "Colony ship — one already en route"
		_launch_btn.tooltip_text = _refusal(star, "colonize")
	else:
		_launch_btn.disabled = false
		_launch_btn.text = "Launch colony ship…"
		_launch_btn.tooltip_text = ""
	if _vn_btn:
		# Open at an inhabited system too: the mission is chosen in the dialog, and Game refuses
		# only a mission that claims the system — a recon or relay probe still flies.  The
		# dialog greys the claiming missions there (_gate_vn_missions).
		_vn_btn.disabled = _vn_stock <= 0 or _refusal(star, "vnprobe") != ""
		_vn_btn.text = "Seed von Neumann probe…"
		if _vn_stock <= 0:
			_vn_btn.tooltip_text = "No von Neumann Probes built. Assemble one in the Production panel."
		elif _refusal(star, "vnprobe") != "":
			_vn_btn.tooltip_text = _refusal(star, "vnprobe")
		elif inhabited:
			_vn_btn.tooltip_text = "Send a crafted von Neumann Probe (%d in stock). %s holds a civilisation: a colonisation probe is refused, recon and relay are not." % [_vn_stock, star]
		else:
			_vn_btn.tooltip_text = "Send a crafted von Neumann Probe (%d in stock)." % _vn_stock
	_update_weapon_buttons(dist, false)

## Why Game would refuse each order at the selected star and at the open dialog's target, as
## star → {action → reason} (see Game.action_refusals).  What is already in flight is Game's to
## know, not the map's, and a button the map left open for an order Game drops without a word
## was a press that did nothing.
var _refusals: Dictionary = {}

func set_action_refusals(r: Dictionary) -> void:
	if r == _refusals:
		return
	_refusals = r
	_update_launch_ui()

## Why `action` would be refused at `star`, or "".
func _refusal(star: String, action: String) -> String:
	return str((_refusals.get(star, {}) as Dictionary).get(action, ""))

## The star or cluster the open dialog or weapon picker is aimed at, or "" with neither open.
## Game sends this one's refusals as well as the selection's, since the two can differ.
func dialog_target() -> String:
	return _dlg_target if _dialog_backdrop and _dialog_backdrop.visible else ""

## Game's answer about the selected world's lineage — see Game.lineage_ui_state.
func set_lineage_state(state: Dictionary) -> void:
	_lineage_state = state
	_update_launch_ui()


## Show or hide the lineage block, and fill it for the selected colony.
##
## The button carries the WAIT, because the wait is the price: a request is two years per
## light-year, out and back at the speed of light, and on a frontier colony that is most of a
## millennium.  Shown on the button rather than in a tooltip for exactly that reason.
func _show_lineage_block(on: bool) -> void:
	if _lineage_btn == null:
		return
	var st: Dictionary = _lineage_state
	if not on or st.is_empty():
		_lineage_text = ""
		_lineage_btn.hide()
		_breed_opt.hide()
		return
	_lineage_text = str(st.get("text", ""))

	var why: String = str(st.get("why", ""))
	var years: float = float(st.get("years", 0.0))
	_lineage_btn.show()
	if bool(st.get("in_flight", false)):
		_lineage_btn.disabled = true
		_lineage_btn.text = "Lineage data in transit…"
		_lineage_btn.tooltip_text = why
	elif why != "":
		_lineage_btn.disabled = true
		_lineage_btn.text = why
		_lineage_btn.tooltip_text = "Only a colony that has written a sequence of its own has anything to send, and only once it has been isolated long enough to be a lineage of its own."
	else:
		_lineage_btn.disabled = false
		_lineage_btn.text = "Request lineage data  (%s round trip)" \
			% Units.format_si(years, "yr")
		_lineage_btn.tooltip_text = "The request goes out and the data comes back at the speed of light, and everything that colony has written comes back together. What arrives is the SEQUENCE: colony ships can be founded carrying it, and any settled world can be spliced for it in a few decades."

	# Splicing a sequence this world does not already carry.
	var targets: Array = st.get("targets", []) as Array
	_breed_ids = []
	_breed_opt.clear()
	if targets.is_empty():
		_breed_opt.hide()
		return
	_breed_opt.add_item("Splice in…")
	for t: Dictionary in targets:
		_breed_opt.add_item(str(t["label"]))
		_breed_ids.append(str(t["id"]))
	_breed_opt.selected = 0
	_breed_opt.show()


## Enable/label the weapon, probe, and diplomacy buttons for the current target.  These now
## only gate on AVAILABILITY (research / crafted stock / not-colonised); the actual energy cost
## and affordability are computed live in the configuration dialog each button opens.
func _update_weapon_buttons(_dist: float, colonised: bool) -> void:
	if _laser_btn == null or _fire_btn == null:
		return
	var star := selected_star()
	var has_intel: bool = _intel.has(star)
	# Diplomacy is available only with a DETECTED alien system; probes/weapons need the tech.
	# A colony of ours can be traded with — it has been mining its own system for centuries and
	# is far too distant to be managed any other way.  Diplomacy stays shut: there is nobody
	# over there to make contact with, ally with or declare war on.
	if _trade_btn:
		# Named for what it is in each case: a consignment to a world of ours, a trade with
		# somebody else's.
		_trade_btn.text = "Ship…" if colonised else "Trade…"
		if colonised:
			_trade_btn.disabled = false
			_trade_btn.tooltip_text = "Send a consignment to this colony and ask for one back. The round trip is two years per light-year."
		else:
			_trade_btn.tooltip_text = ""
	for db: Button in [_contact_btn, _ally_btn, _war_btn] if colonised \
			else [_contact_btn, _ally_btn, _trade_btn, _war_btn]:
		if db:
			db.disabled = colonised or not has_intel
	# One transmission to a system at a time, and only contact and alliance cost energy: a
	# declaration of war is free.  The trade button stays open, since its panel says the same.
	# Cleared first: the cluster's note below and these reasons belong to the system they were
	# written for, not to whatever is selected next.
	for db: Button in [_contact_btn, _ally_btn, _war_btn]:
		if db:
			db.tooltip_text = ""
	if has_intel and not colonised:
		var talk: Array = [[_contact_btn, "message"], [_contact_btn, "transmit"],
			[_ally_btn, "message"], [_ally_btn, "transmit"], [_war_btn, "message"], [_war_btn, "war"]]
		for pair: Array in talk:
			var why: String = _refusal(star, str(pair[1]))
			var b: Button = pair[0]
			if b and why != "" and not b.disabled:
				b.disabled = true
				b.tooltip_text = why
	# A cluster is a volume holding thousands of stars, not a polity.  There is nobody in
	# particular to trade with or ally to, so those are refused outright rather than quietly
	# doing something that could not mean anything.  Weapons still work: they hit a share.
	if _ally_btn:
		# Already an ally: another overture would only spend the energy to hear the same answer.
		if not colonised and str(_factions.get(star, "")) == "allied":
			_ally_btn.disabled = true
			_ally_btn.tooltip_text = "Already allied."
	if _selected_cluster >= 0:
		for db2: Button in [_ally_btn, _trade_btn]:
			if db2:
				db2.disabled = true
				db2.tooltip_text = "A cluster is thousands of stars, not a government. There is nobody here to come to terms with."
	if _probe_btn:
		var probe_why: String = "" if colonised else _refusal(star, "probe")
		_probe_btn.disabled = colonised or not _can_missile or probe_why != ""
		_probe_btn.tooltip_text = probe_why
		if not _can_missile:
			_probe_btn.text = "Recon probe — research"
		elif probe_why == "":
			_probe_btn.text = "Send recon probe…"
		elif _refusal(star, "probed") != "":
			_probe_btn.text = "Recon probe — already probed"
		else:
			_probe_btn.text = "Recon probe — one already en route"
	# The chooser's rows say what each weapon needs, from research and stock alone: the chooser
	# never opens on a colony of ours, and closes if its target becomes one.
	_laser_btn.tooltip_text = ""
	if not _can_laser:
		_laser_btn.disabled = true
		_laser_btn.text = "Laser — build one"
	elif _refusal(star, "laser") != "":
		_laser_btn.disabled = true
		_laser_btn.text = "Laser — a strike is in flight"
		_laser_btn.tooltip_text = _refusal(star, "laser")
	else:
		_laser_btn.disabled = false
		_laser_btn.text = "Fire laser…"
	if not _can_berserker:
		_berserker_btn.disabled = true
		_berserker_btn.text = "Berserkers — research"
	elif _berserker_stock < 1:
		_berserker_btn.disabled = true
		_berserker_btn.text = "Berserkers — craft one"
	else:
		_berserker_btn.disabled = false
		_berserker_btn.text = "Send berserkers…  (%d in stock, %d by default)" % [
			_berserker_stock, _weapon_default("Berserker")]
	if not _can_missile:
		_missile_btn.disabled = true
		_missile_btn.text = "Missile — research"
	elif _missile_stock < 1:
		_missile_btn.disabled = true
		_missile_btn.text = "Missile — craft one"
	else:
		_missile_btn.disabled = false
		_missile_btn.text = "Fire missiles…  (%d in stock, %d by default)" % [
			_missile_stock, _weapon_default("Missile")]
	# An attack fleet takes a government's system for one allied to us: there is none to take in a
	# cluster, and an ally is already ours to count on.
	var standing: String = str((_intel.get(star, {}) as Dictionary).get("diplo", ""))
	if not _can_fleet:
		_fleet_btn.disabled = true
		_fleet_btn.text = "Attack fleet — research"
	elif _selected_cluster >= 0:
		_fleet_btn.disabled = true
		_fleet_btn.text = "Attack fleet — not at a cluster"
	elif standing == "allied":
		_fleet_btn.disabled = true
		_fleet_btn.text = "Attack fleet — already allied"
	elif _fleet_stock < 1:
		_fleet_btn.disabled = true
		_fleet_btn.text = "Attack fleet — build a warship"
	else:
		_fleet_btn.disabled = false
		_fleet_btn.text = "Send attack fleet…  (%d in stock, %d by default)" % [
			_fleet_stock, _weapon_default("Warship")]
	_fleet_btn.tooltip_text = "Warships fight the system's lasers. More than 1 + 2 per laser take it, and it is given a government of its own people allied to us: nothing there is destroyed. Fewer are lost, and the system is at war with us."
	# The one button in the panel: open when any weapon can be fired at this system.
	var armed: Array = []
	for pair: Array in [[_missile_btn, "missiles"], [_berserker_btn, "berserkers"], [_fleet_btn, "an attack fleet"],
			[_laser_btn, "the orbital laser"]]:
		if not (pair[0] as Button).disabled:
			armed.append(pair[1])
	_fire_btn.text = "Fire weapon…"
	if colonised:
		_fire_btn.disabled = true
		_fire_btn.tooltip_text = "%s is a colony of ours." % star
	elif armed.is_empty():
		_fire_btn.disabled = true
		_fire_btn.text = "Fire weapon — none ready" if _can_laser or _can_berserker or _can_missile \
			or _can_fleet else "Fire weapon — research"
		_fire_btn.tooltip_text = "No weapon can be fired: missiles, berserkers and warships have to be researched and crafted, and the laser needs an Orbital Laser built."
	else:
		_fire_btn.disabled = false
		_fire_btn.tooltip_text = "Choose a weapon to fire at %s. Ready: %s." % [star, ", ".join(armed)]

## Multi-line intel block for a detected alien system: temperament, attitude and standing, then a list
## of its known infrastructure (fields the telescopes can't yet resolve read "unknown"; a
## returned probe reveals everything).  Returns "" for a system with no intel.
func _intel_block(star_name: String) -> String:
	if not _intel.has(star_name):
		return ""
	var d: Dictionary = _intel[star_name]
	var probed: bool = bool(d.get("probed", false))
	var lines: Array = []
	# Identity first, its traits second: a detected neighbour has a name and a species long
	# before anyone knows what it is or whether it means harm.  The two traits are apart: what the
	# government is (temperament) and how it regards us (attitude).
	var who: String = str(d.get("faction", ""))
	var race: String = str(d.get("race", ""))
	var head: String = "Alien civilisation" if who == "" else who
	if race != "":
		head += "\nSpecies: %s" % race
	var temper: String = str(d.get("temperament", "unknown"))
	var att: String = str(d.get("attitude", "unknown"))
	head += "\nTemperament: %s · Attitude to us: %s" % [
		"unconfirmed" if temper == "unknown" else temper,
		"unconfirmed" if att == "unknown" else att]
	var diplo: String = str(d.get("diplo", ""))
	if diplo != "":
		head += "  [%s]" % diplo
	lines.append(head)
	# Owed a punishment by the alliance (Game._punish_owed).
	var punish: int = int(d.get("punish", -1))
	if punish >= 0:
		lines.append("Allied punishment pending: %s" % ("no strike yet" if punish == 0
			else "%d strike%s so far" % [punish, "" if punish == 1 else "s"]))
	lines.append("Known infrastructure%s:" % ("" if probed else " (light-delayed)"))
	# What the view resolves is FactionIntel's to say, so this readout and the politics page's
	# Factions tab state the same figures for the same system.
	var r: Dictionary = FactionIntel.readout(d)
	lines.append("  • Dyson swarm: %s" % str(r["dyson"]))
	lines.append("  • Orbital telescopes: %s" % str(r["telescopes"]))
	lines.append("  • Orbital lasers: %s" % str(r["lasers"]))
	lines.append("  • Relativistic missiles: %s" % str(r["missiles"]))
	lines.append("  • Berserker seeds: %s" % str(r["berserkers"]))
	return "\n".join(lines)

## Infrastructure readout for one of the player's own colonies (full detail — it's ours).
func _colony_infra_block(star_name: String) -> String:
	if not _colony_intel.has(star_name):
		return "Colony infrastructure: developing…"
	var d: Dictionary = _colony_intel[star_name]
	# Dated, because it is.  Everything here is what the light leaving that colony carried, so a
	# frontier system is described as it was centuries ago — and the allegiance line is the last
	# thing it said about whether it still answers to anybody at Sol.
	var age: float = float(d.get("report_age", 0.0))
	var head: String = "Colony infrastructure" if age < 1.0 \
		else "Colony infrastructure, as of %s ago" % Units.format_si(age, "yr")
	var out: String = "%s:\n  • Dyson swarm: %d%%\n  • Orbital telescopes: %d\n  • Defensive lasers: %d" % [
		head, int(round(float(d.get("dyson", 0.0)) * 100.0)),
		int(d.get("telescopes", 0)), int(d.get("lasers", 0))]
	var alle: String = str(d.get("allegiance", ""))
	if alle != "":
		out += "\n  • Allegiance: %s" % alle
	return out

## Speed readout from γ as a fraction of c (cruise is capped at 99.99% c).
func _fmt_speed(g: float) -> String:
	return "%.2f%% c" % (beta_from_gamma(g) * 100.0)

## "0.10 m/s² (0.01 g)" style label for the acceleration slider readout.
func _fmt_accel(a: float) -> String:
	var g := a / 9.80665
	if a >= 0.1:
		return "%.1f m/s² (%.2f g)" % [a, g]
	return "%.3f m/s² (%.4f g)" % [a, g]

func _fmt_years(y: float) -> String:
	if y >= 1000.0:
		return "%s yr" % Units.format_si(y, "")
	if y >= 1.0:
		return "%d yr" % int(round(y))
	return "<1 yr"

## Bring a star (or a cluster) into view and select it, as if the player had clicked it.
##
## The map is a Sol-centred orrery on a log-radial scale with no pan, so "go there" means two
## things: zoom out or in until the object's log radius sits comfortably inside the view, and
## turn the view so it is not hiding behind Sol at the centre.  Returns false for a name the map
## cannot resolve — a star outside what is currently rendered — and changes nothing in that case.
func focus_star(star_name: String) -> bool:
	if star_name == "":
		return false
	# The view is aimed from where Sol is, which is where the next frame will be drawn around.
	_sync_sol_frame()
	var target := Vector3.ZERO
	var idx: int = _star_index(star_name)
	if idx >= 0:
		# A star the filter hides is refused, as a hidden cluster is below and as a click on one
		# is: selecting it would leave the info box describing something not on the map.
		if not _star_shown(_colonized.has(star_name), str(_factions.get(star_name, "")), star_name):
			return false
		_selected = idx
		_selected_cluster = -1
		target = _rel(all_stars()[idx]["pos"])
	else:
		var clusters: Array = star_clusters()
		var found: int = -1
		for ci in range(clusters.size()):
			if str(clusters[ci]["name"]) == star_name:
				found = ci
				break
		if found < 0 or not _cluster_pickable(found):
			return false      # the home cluster is not a place to be sent before it is pickable
		_selected = -1
		_selected_cluster = found
		target = _rel(clusters[found]["pos"])

	var radius: float = target.length()
	if radius > 1.0e-6:
		# Turn only in yaw, leaving the player's chosen tilt alone: the pitch is how they have
		# decided to look at the galactic plane, and wrenching it flat to centre one star would
		# throw away the view they set up.  This yaw puts the object out along screen-right,
		# which is as far from Sol's glyph at the centre as the object can be placed.
		var u: Vector3 = target / radius
		if absf(u.x) > 1.0e-9 or absf(u.y) > 1.0e-9:
			_yaw = atan2(-u.x, u.y)
		# Sit it at roughly two thirds of the way out from the centre: comfortably clear of Sol,
		# comfortably inside the edge, and with its neighbourhood on screen around it.
		_zoom = clampf(_max_display_radius() / (radius / FOCUS_VIEW_FRAC), ZOOM_MIN, ZOOM_MAX)
	_update_launch_ui()
	queue_redraw()
	star_selected.emit(selected_star())
	return true


## Where a focused object is placed, as a fraction of the view radius.
const FOCUS_VIEW_FRAC: float = 0.66


## Index of a star by name (-1 if not found).
func _star_index(star_name: String) -> int:
	all_stars()   # ensures the catalogue and its index are current
	return int(_name_to_idx.get(star_name, -1))

## Map position of anything a mission can be addressed to — a catalogued star OR a cluster in
## the outer shell.  Game.gd already indexes both by star_name, so a launch at a cluster works; only
## the RENDERER could not resolve one, which is why those flights drew no path at all.
## Returns false when the star_name matches nothing (an in-flight target that no longer exists).
func _target_pos(target_name: String, out: Array) -> bool:
	var idx := _star_index(target_name)
	if idx >= 0:
		out.append(all_stars()[idx]["pos"])
		return true
	# Rebuilt whenever the patch is: the shell streams with Sol, and an index taken over the
	# old patch has no entry for a cluster in a tile loaded since, so tracks to it drew nothing.
	var cl_all: Array = star_clusters()
	if _cluster_pos.is_empty() or _cluster_pos_patch != _patch_version:
		_cluster_pos.clear()
		for c: Dictionary in cl_all:
			_cluster_pos[str(c["name"])] = c["pos"]
		_cluster_pos_patch = _patch_version
	if _cluster_pos.has(target_name):
		out.append(_cluster_pos[target_name])
		return true
	return false

## Where a flight's track starts: {"sol": true} for one launched from home, which is every mission
## the player sends directly; {"pos", "resolved"} for a probe replicated at a colony, which departs
## from THAT star; {} when the colony cannot be placed at all.
##
## The map places only the stars it resolves around Sol and the clusters in its patch.  A frontier
## colony is neither, and the track used to fall back to Sol's — so the late-game swarm, sending
## from colonies hundreds of light-years out to the clusters beyond them, read as probes pouring
## out of the Sun.  Game records where each one left from (`origin_pos`), and a flight with no
## place to start from is not drawn rather than drawn from the wrong one.
func _mission_source(m: Dictionary) -> Dictionary:
	var origin := str(m.get("origin", ""))
	if origin == "":
		return {"sol": true}
	var opos: Array = []
	if _target_pos(origin, opos):
		return {"pos": opos[0], "resolved": _endpoint_resolved(origin, opos[0])}
	var known: Array = m.get("origin_pos", [])
	if known.size() == 3:
		return {"pos": Vector3(float(known[0]), float(known[1]), float(known[2])), "resolved": false}
	return {}

## Whether a mission endpoint is somewhere the eye can actually resolve: a catalogued star
## inside STATUS_COLOR_LY of the reference frame.
##
## Past that cutoff a star is not drawn as a star at all, only as a status point, and a cluster
## never earns a body at any range.  A probe flying between two such places is a chevron over
## blank sky — it marks a craft at a position the map is not drawing anything at, and in the late
## game the swarm puts thousands of them across the view.  The route itself still draws, so the
## flight is not hidden; only the glyph claiming to be the probe goes away.
func _endpoint_resolved(endpoint_name: String, pos: Vector3) -> bool:
	if endpoint_name != "" and _star_index(endpoint_name) < 0:
		return false   # a cluster: a shell on the map, never a body
	return pos.distance_to(_ref_pos) <= STATUS_COLOR_LY

## Dashed line from `from` to `to` whose dashes flow toward `to`; the leg already
## traversed (≤ progress) is tinted green, the remainder blue, with a ship marker.
## How much of the segment a→b lies inside the panel, as the parameter range [t0, t1] along it.
## False when none of it does.  Liang–Barsky against the padded panel rect.
##
## This is what stops a track being WALKED off-screen.  The map is log-radial, so at any real
## zoom a flight between two stars projects tens of thousands of pixels across a panel sixteen
## hundred wide — and the dash loop below steps the whole of it in fourteen-pixel periods
## whether or not any of it can be seen.  Measured at forty thousand pixels for one track, which
## is three thousand draw calls for a line nobody is looking at.
func _clip_segment(a: Vector2, b: Vector2, pad: float, out: Array) -> bool:
	var t0: float = 0.0
	var t1: float = 1.0
	var dx: float = b.x - a.x
	var dy: float = b.y - a.y
	for side in range(4):
		var pp: float = [-dx, dx, -dy, dy][side]
		var qq: float = [a.x + pad, size.x + pad - a.x, a.y + pad, size.y + pad - a.y][side]
		if absf(pp) < 1.0e-9:
			if qq < 0.0:
				return false          # parallel to this edge and outside it
			continue
		var r: float = qq / pp
		if pp < 0.0:
			if r > t1:
				return false
			t0 = maxf(t0, r)
		else:
			if r < t0:
				return false
			t1 = minf(t1, r)
	if t1 <= t0:
		return false
	out.append(t0)
	out.append(t1)
	return true


func _draw_travel_dashes(from: Vector2, to: Vector2, progress: float) -> void:
	var d := to - from
	var total := d.length()
	if total < 1.0:
		return
	var span: Array = []
	if not _clip_segment(from, to, 16.0, span):
		return                      # none of this track is on the panel
	var dir := d / total
	var period := 14.0          # dash(8) + gap(6)
	var ahead := Color(0.55, 0.80, 1.0, 0.55)
	var done := Color(0.45, 0.95, 0.65, 0.85)
	var vis0: float = float(span[0]) * total
	var vis1: float = float(span[1]) * total
	var s := _dash_start(fmod(_dash_phase, period) - period, period, vis0)
	while s < total and s < vis1:
		var a := maxf(s, 0.0)
		var bend := minf(s + 8.0, total)
		if bend > a:
			var mid := (a + bend) * 0.5 / total
			draw_line(from + dir * a, from + dir * bend, done if mid <= progress else ahead, 1.5)
		s += period
	var ship := from + dir * (total * clampf(progress, 0.0, 1.0))
	if _on_panel(ship, 16.0):
		draw_circle(ship, 3.0, Color(0.85, 0.97, 1.0, 0.95))


## Where the dash walk starts, given the pattern's origin and the first visible offset.
##
## Whole periods from the ORIGIN, never from the clip boundary.  That is the whole of what keeps
## clipping invisible: the dashes have to land exactly where they would have landed had the
## track been walked from one end, or the pattern crawls along the line every time the view
## moves and the visible stretch starts somewhere else.
static func _dash_start(origin: float, period: float, vis0: float) -> float:
	if period <= 0.0 or vis0 <= origin:
		return origin
	return origin + period * floorf((vis0 - origin) / period)


## Whether a projected point is near enough the panel to be worth drawing.
func _on_panel(p: Vector2, pad: float) -> bool:
	return p.x >= -pad and p.y >= -pad and p.x <= size.x + pad and p.y <= size.y + pad

## Colour per probe mission, so a swarm's purpose is readable from the map alone: a survey
## front, a relay network, and a colonisation wave look like three different things because
## they are.
const PROBE_COLOURS: Dictionary = {
	"recon":    Color(0.60, 0.90, 0.95),   # pale cyan — looking
	"comms":    Color(0.70, 0.65, 1.00),   # violet    — listening
	"colonize": Color(0.55, 0.95, 0.60),   # green     — claiming
}

## A von Neumann probe in transit.  Deliberately NOT the colony ship's dashed lane: a solid
## hairline with a forward-pointing chevron at the probe, because the thing that matters about
## a probe is its heading — it is going somewhere and will not stop when it gets there.
## `show_ship` draws the chevron pair that marks the probe itself.  It is turned off for a flight
## whose two ends are both unresolved — see _endpoint_resolved.
func _draw_probe_track(from: Vector2, to: Vector2, progress: float, mission: String,
		show_ship: bool = true) -> void:
	var d := to - from
	var total := d.length()
	if total < 1.0:
		return
	# Nothing of this track is on the panel — and at a deep zoom that is almost all of them.
	# The rasteriser would clip the three lines below anyway, but the chevrons are polylines
	# built per probe and the whole call is wasted either way.
	var span: Array = []
	if not _clip_segment(from, to, 16.0, span):
		return
	var dir := d / total
	var col: Color = PROBE_COLOURS.get(mission, PROBE_COLOURS["colonize"])
	var p := clampf(progress, 0.0, 1.0)
	var head := from + dir * (total * p)
	# Faint hairline over the whole route, brighter along the part already flown.
	draw_line(from, to, Color(col.r, col.g, col.b, 0.16), 1.0, true)
	draw_line(from, head, Color(col.r, col.g, col.b, 0.55), 1.0, true)
	# A short bright wake trailing the probe, so direction reads even when it is barely moving.
	var wake := maxf(0.0, total * p - 14.0)
	draw_line(from + dir * wake, head, Color(col.r, col.g, col.b, 0.95), 1.6, true)
	# The chevrons mark where the probe IS, so they are worth nothing when that is off screen.
	if not show_ship or not _on_panel(head, 24.0):
		return
	# Chevron at the probe, pointing along the heading.
	var n := Vector2(-dir.y, dir.x)
	var tip := head + dir * 5.0
	draw_polyline(PackedVector2Array([
		tip - dir * 6.0 + n * 4.0, tip, tip - dir * 6.0 - n * 4.0]),
		Color(1.0, 1.0, 1.0, 0.95), 1.6, true)
	# Replicating probes travel as a group; a second faint chevron behind says "and more".
	if wake > 0.0:
		var t2 := head - dir * 7.0
		draw_polyline(PackedVector2Array([
			t2 - dir * 4.0 + n * 2.6, t2, t2 - dir * 4.0 - n * 2.6]),
			Color(col.r, col.g, col.b, 0.60), 1.2, true)

## Beyond this far from the observed position a star is never drawn as a star: no body, no
## spectral colour, no rings — just a point in the colour of whoever holds it.  Inside it a star
## still has to earn a body by being drawn large enough, and anything that does not earn one is a
## status point as well, so pulling the zoom back turns the neighbourhood from stars into
## holdings a tier at a time.
const STATUS_COLOR_LY: float = 100.0
## The status palette.  Deliberately the same colours the rings around a star already use, so a
## body and its ring never disagree about what the system is.
const STATUS_COL_EMPTY:    Color = Color(0.92, 0.94, 1.00)   # nobody there, or nothing known
const STATUS_COL_HUMAN:    Color = Color(0.40, 0.95, 0.55)   # ours
const STATUS_COL_UNKNOWN:  Color = Color(1.00, 0.88, 0.30)   # inhabited, attitude unconfirmed
const STATUS_COL_ALLIED:   Color = Color(0.30, 0.92, 0.92)   # inhabited, allied with us
const STATUS_COL_PEACEFUL: Color = Color(0.50, 0.70, 1.00)   # inhabited, friendly
const STATUS_COL_NEUTRAL:  Color = Color(0.76, 0.60, 1.00)   # inhabited, neutral
const STATUS_COL_UNFRIENDLY: Color = Color(1.00, 0.60, 0.22) # inhabited, unfriendly
const STATUS_COL_HOSTILE:  Color = Color(1.00, 0.35, 0.35)   # inhabited, hostile

# ── What a star IS, in one place ──────────────────────────────────────────────
# The filter and the palette ask the same question and must never disagree about the answer, so
# they both go through star_class().  The classes are how each system stands with US — its
# government's attitude (Polities.ATTITUDES), or the standing that outranks it — and not what the
# government is: an aggressive one that is friendly to us is drawn friendly.
## Our own systems.  A class of ALIGNMENT, where they stand with us, so it is not called Human:
## the species view is where humanity is named, and a human state that broke away is listed here
## by how it stands with us, like anyone else.
const STAR_CLASS_OURS:     String = "ours"
const STAR_CLASS_ALLIED:   String = "allied"
const STAR_CLASS_HOSTILE:  String = "hostile"
const STAR_CLASS_UNFRIENDLY: String = "unfriendly"
const STAR_CLASS_NEUTRAL:  String = "neutral"
const STAR_CLASS_FRIENDLY: String = "friendly"
const STAR_CLASS_UNKNOWN:  String = "unknown"
## Nobody there, or nothing known about it — which is almost the whole catalogue.  It is a class
## like the others because without it the filter cannot answer "show me only my holdings": the
## inhabited classes are a few dozen stars against six thousand empty ones.
const STAR_CLASS_EMPTY:    String = "empty"

## Every class, in the order the filter lists them, with the label and the colour each one is
## drawn in.  The panel reads this, so the checkbox list IS the legend.  The other civilisations
## run friendliest first: Allied is a standing (an alliance accepted), the four after it are the
## attitudes of Polities.ATTITUDES.
const STAR_CLASSES: Array[Dictionary] = [
	{"id": STAR_CLASS_OURS,       "label": "Ours",        "color": STATUS_COL_HUMAN,
		"tip": "Systems your civilisation holds."},
	{"id": STAR_CLASS_ALLIED,     "label": "Allied",      "color": STATUS_COL_ALLIED},
	{"id": STAR_CLASS_FRIENDLY,   "label": "Friendly",    "color": STATUS_COL_PEACEFUL},
	{"id": STAR_CLASS_NEUTRAL,    "label": "Neutral",     "color": STATUS_COL_NEUTRAL},
	{"id": STAR_CLASS_UNFRIENDLY, "label": "Unfriendly",  "color": STATUS_COL_UNFRIENDLY},
	{"id": STAR_CLASS_HOSTILE,    "label": "Hostile",     "color": STATUS_COL_HOSTILE},
	{"id": STAR_CLASS_UNKNOWN,    "label": "Unknown",     "color": STATUS_COL_UNKNOWN},
	{"id": STAR_CLASS_EMPTY,      "label": "Uninhabited", "color": STATUS_COL_EMPTY},
]

## Which class a star falls in, from the two facts the culling pass has already established.
## `faction` is what Game._displayed_factions says of it: an attitude, "allied", "unknown", or
## "" for nobody there.
static func star_class(colonised: bool, faction: String) -> String:
	if colonised:
		return STAR_CLASS_OURS
	match faction:
		"allied":
			return STAR_CLASS_ALLIED
		"hostile":
			return STAR_CLASS_HOSTILE
		"unfriendly":
			return STAR_CLASS_UNFRIENDLY
		"neutral":
			return STAR_CLASS_NEUTRAL
		"friendly":
			return STAR_CLASS_FRIENDLY
		"unknown":
			return STAR_CLASS_UNKNOWN
	return STAR_CLASS_EMPTY

## The colour a civilisation in this state is drawn in — for anything outside the map that has to
## agree with it (the politics page's government list).
static func alignment_color(faction: String) -> Color:
	return _class_color(star_class(false, faction))

## The colour of any star drawn as a point: what is there, not what it is.  The hues are the ones
## the rings around a drawn body already use, so the two halves of the map agree.  Takes facts the
## culling pass has already established — it looks both of them up anyway, to decide whether a
## star earns a body at all.
func _status_color_of(colonised: bool, faction: String) -> Color:
	return _class_color(star_class(colonised, faction))

## The colour one class is drawn in.
static func _class_color(cls: String) -> Color:
	for c: Dictionary in STAR_CLASSES:
		if str(c["id"]) == cls:
			return c["color"]
	return STATUS_COL_EMPTY

## Whether a star is named: the frame's chosen set — the name range, the inner band and
## STAR_NAME_BUDGET — or the selection, and nothing else.
##
## WHAT IS LIVING THERE DOES NOT ENTER INTO IT, which is why neither a colonised flag nor a
## faction is a parameter.  The signature is the claim: a label cannot depend on who settled a
## star or who lives there, because the rule is given no way to ask.
##
## Both exemptions were real and both outgrew their reasoning.  A colony was named everywhere on
## the grounds that one cannot act on a system one cannot identify, and that stops holding once
## the swarm has settled tens of thousands of them.  A known civilisation was named everywhere
## because there were a handful and they are what the player is deciding about — true early, and
## not true of a galaxy the simulation has been filling in for a million years.  Either one
## alone buries the map under its own labels, the few worth reading among them.
##
## The selection carries both: it is named whatever the band says, which it was not before.
## That is the escape hatch the whole rule needs — a star outside the name range has no label
## now, so clicking it has to produce one or there is no telling which dot the info box is
## describing.
static func _star_label_shown(selected: bool, in_named_set: bool, alpha: float) -> bool:
	return selected or (in_named_set and alpha > 0.0)


## A star drawn as the sphere it is, from one pre-baked sprite.
##
## The profile is baked into a texture once: a solid photosphere whose brightness falls from a
## hot centre to a darkened limb — real limb darkening, which is what makes a circle read as a
## ball rather than a sticker — wrapped in a corona that fades to nothing at the texture's edge.
## Brightness lives in RGB, so tinting the quad by the star's own colour reproduces the whole
## gradient in a single textured draw.
##
## This replaced a stack of up to fifteen concentric antialiased circles per star.  Godot
## tessellates every one of those into a fan of triangles; the sprite is two triangles whatever
## its size, so a near star costs a fixed one or two draws instead of a count that grew with how
## good it looked, and the gradient comes out smooth instead of banded into shells.  A second
## sprite, a soft white glow, gives the hot core the tint alone cannot, and only stars big enough
## for it to show get that one — which is the whole of the level of detail that remains, the rest
## having moved into the point cloud below.
##
## Baked at 512 px with mipmaps, and sampled through mipmaps.  It was 64 px with none: a star drawn
## close — near the eye, a giant, the selection — is a quad several hundred pixels wide, and from 64
## texels its disc came out soft and its rim stepped; and a distant star drawn a dozen pixels wide
## skipped most of the texels it was shrunk from, so its edge shimmered as the map turned.  At 512
## the biggest star on the map is drawn about 1:1, and the mipmaps give every smaller one a
## pre-filtered copy at its own size.
const STAR_TEX_SIZE:   int   = 512
## Fraction of the sprite's half-width taken by the solid disc; the rest is corona.
const STAR_TEX_DISC:   float = 0.40
## Opacity of the glow just outside the disc, and how fast it falls off (in sprite half-widths
## per e-fold).  The glow is most of what makes a disc read as a light rather than a dot.
const STAR_TEX_CORONA: float = 0.42
const STAR_CORONA_FALL: float = 0.22
## Brightness at the limb relative to the disc centre.  The Sun's is about 0.4 in visible light;
## much higher here, because on a map a star is a light first: at 0.55 a small disc read as dim
## and muddy, its darkened rim taking most of what little area it has.
const LIMB_DARKENING:  float = 0.80
## A star at least this wide on screen also gets the white core highlight.
const STAR_CORE_PX:    float = 3.9
## How far out the core's glow reaches, as a fraction of the star's radius, and how white it is
## at the centre.
const STAR_CORE_FRAC:  float = 0.65
const STAR_CORE_PEAK:  float = 0.75
## The white core is a shining photosphere's, so it goes by the brightness of the star's colour:
## full at or above CORE_HEAT_FULL, none at or below CORE_HEAT_NONE.  Every shining star's colour
## has a channel at 0.9 or more; a black hole's is 0.16 and an extinguished Sol's 0.45, and both
## used to be drawn with a white-hot centre.
const CORE_HEAT_NONE:  float = 0.5
const CORE_HEAT_FULL:  float = 0.9
## How hard a star's colour is pushed toward full saturation where it is drawn: s' = 1 - (1 - s)^k.
## The catalogue's spectral colours are pale tints, and under the white core they read as a field
## of near-white discs; the curve lifts a pale star the most and can never overshoot a vivid one.
const STAR_SATURATION_POW: float = 2.0

static var _star_tex: Texture2D = null
static var _core_tex: Texture2D = null

## Bake a radially symmetric sprite: `profile(u)` gives [brightness, alpha] at `u`, the distance
## from the centre in sprite half-widths.  One quadrant is worked out and mirrored into the other
## three, straight into the image's bytes — set_pixel over every texel of a 512 px sprite was most
## of a second's stall the first time the map was drawn — and mipmaps are built from it.
##
## Returned inside a CanvasTexture that samples it through its mipmaps.  That is the texture's own
## filter, not the panel's, so the map's text and lines are drawn exactly as they were.
static func _bake_radial(profile: Callable) -> Texture2D:
	var n: int = STAR_TEX_SIZE
	var h: int = n / 2
	var c: float = float(h)
	var data := PackedByteArray()
	data.resize(n * n * 4)
	for y in range(h):
		var dy: float = float(y) + 0.5
		var row_lo: int = (h - 1 - y) * n
		var row_hi: int = (h + y) * n
		for x in range(h):
			var dx: float = float(x) + 0.5
			var p: Vector2 = profile.call(sqrt(dx * dx + dy * dy) / c)
			var lum: int = clampi(int(round(p.x * 255.0)), 0, 255)
			var a: int = clampi(int(round(p.y * 255.0)), 0, 255)
			# The same texel in all four quadrants.
			var i0: int = (row_hi + h + x) * 4
			var i1: int = (row_hi + h - 1 - x) * 4
			var i2: int = (row_lo + h + x) * 4
			var i3: int = (row_lo + h - 1 - x) * 4
			data[i0] = lum; data[i0 + 1] = lum; data[i0 + 2] = lum; data[i0 + 3] = a
			data[i1] = lum; data[i1 + 1] = lum; data[i1 + 2] = lum; data[i1 + 3] = a
			data[i2] = lum; data[i2 + 1] = lum; data[i2 + 2] = lum; data[i2 + 3] = a
			data[i3] = lum; data[i3 + 1] = lum; data[i3 + 2] = lum; data[i3 + 3] = a
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	var tex := CanvasTexture.new()
	tex.diffuse_texture = ImageTexture.create_from_image(img)
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return tex

## The core is white all the way out and only its opacity falls, to nothing and with no slope at
## the edge, so it fades into the star's own colour.  It used to be a shrunk copy of the star
## sprite, whose limb-darkened rim and hard edge drew a grey ring around the white.
static func _core_texture() -> Texture2D:
	if _core_tex == null:
		_core_tex = _bake_radial(func(u: float) -> Vector2:
			var v: float = minf(u, 1.0)
			return Vector2(1.0, (1.0 - v * v) * (1.0 - v * v)))
	return _core_tex

static func _star_texture() -> Texture2D:
	if _star_tex == null:
		# A texel and a half of anti-aliasing at the rim, so it is not a staircase at full size;
		# the mipmaps soften it further for a star drawn small.
		var feather: float = 1.4 / float(STAR_TEX_SIZE)
		_star_tex = _bake_radial(func(u: float) -> Vector2:
			var t: float = clampf(u / STAR_TEX_DISC, 0.0, 1.0)
			var lum: float = lerpf(1.0, LIMB_DARKENING, t * t)
			var body: float = clampf((STAR_TEX_DISC - u) / feather, 0.0, 1.0)
			var corona: float = STAR_TEX_CORONA * exp(-maxf(u - STAR_TEX_DISC, 0.0) / STAR_CORONA_FALL)
			var a: float = maxf(body, corona) * clampf((1.0 - u) * 6.0, 0.0, 1.0)
			return Vector2(lum, clampf(a, 0.0, 1.0)))
	return _star_tex

## How much of the white core a star of this colour gets, 0 to 1 (see CORE_HEAT_NONE).
static func core_heat(col: Color) -> float:
	return clampf((col.v - CORE_HEAT_NONE) / (CORE_HEAT_FULL - CORE_HEAT_NONE), 0.0, 1.0)

## A star's colour as the map draws its body: same hue and brightness, more saturated (see
## STAR_SATURATION_POW).
static func _vivid(col: Color) -> Color:
	var s: float = 1.0 - pow(1.0 - clampf(col.s, 0.0, 1.0), STAR_SATURATION_POW)
	return Color.from_hsv(col.h, s, col.v, col.a)

func _draw_star_body(sp: Vector2, rad: float, col: Color) -> void:
	var tex: Texture2D = _star_texture()
	# The solid disc occupies STAR_TEX_DISC of the sprite's half-width, so a quad this wide puts
	# the photosphere's edge at exactly `rad` and leaves the corona hanging outside it.
	var w: float = rad / STAR_TEX_DISC * 2.0
	draw_texture_rect(tex, Rect2(sp - Vector2(w, w) * 0.5, Vector2(w, w)), false, _vivid(col))
	var heat: float = core_heat(col)
	if rad >= STAR_CORE_PX and heat > 0.0:
		var cw: float = rad * STAR_CORE_FRAC * 2.0
		draw_texture_rect(_core_texture(), Rect2(sp - Vector2(cw, cw) * 0.5, Vector2(cw, cw)),
			false, Color(1.0, 1.0, 1.0, STAR_CORE_PEAK * heat * col.a))


## A star drawn smaller than this on screen is not worth a sprite: it goes into the batched point
## cloud instead.  Set where the shading stops being visible, so the rule reads as "if it is too
## small to shade, it is a point".
const STAR_POINT_PX: float = 3.4
## A point-tier star's line width and its least opacity at the edges of the fade band.  At 1.6 px
## and 0.4 the far field read as dust rather than stars.
const STAR_POINT_W:     float = 2.0
const STAR_POINT_ALPHA: float = 0.7

## Zoom response.  REF is the zoom the radii above are quoted at — around a 350 ly view, which is
## the neighbourhood the home cell actually occupies; POW damps it; MIN and MAX stop a star from
## disappearing at the far end of the range (0.4) or swallowing the panel at the near end (80).
const STAR_ZOOM_REF: float = 4.0
const STAR_ZOOM_POW: float = 0.5
const STAR_ZOOM_MIN: float = 0.30
const STAR_ZOOM_MAX: float = 2.20

## At most this many flights are drawn as tracks; the rest are not drawn.  Chosen so a busy
## frontier still reads as busy without the map costing more than the simulation behind it.
const FLIGHT_TRACK_BUDGET: int = 250

## Distance from the view frame of the BUDGET-th nearest flight target — everything beyond it is
## dropped.  INF while there are fewer flights than the budget, which is most of a run.
##
## Cached behind the same movement tolerance the other cuts use, and behind the mission list
## itself: Game pushes that every simulated day, and re-deriving the cut from three thousand
## targets on every push would cost more than it saves.
var _fl_cut: float = INF
var _fl_cut_ref: Vector3 = Vector3(INF, INF, INF)
var _fl_cut_n: int = -1

func _flight_distance_cut() -> float:
	var n: int = _missions.size()
	if n <= FLIGHT_TRACK_BUDGET:
		return INF
	var tol: float = maxf(_fl_cut if is_finite(_fl_cut) else 1.0, 1.0) * 0.02
	if n == _fl_cut_n and _ref_pos.distance_squared_to(_fl_cut_ref) < tol * tol:
		return _fl_cut
	_fl_cut_ref = _ref_pos
	_fl_cut_n = n
	# The k-th nearest by a short insertion buffer, the same shape _kth_nearest uses: the
	# budget is a threshold question and a threshold needs no ordering of the rest.
	var best: PackedFloat32Array = PackedFloat32Array()
	for m: Dictionary in _missions:
		var tp: Array = []
		if not _target_pos(str(m.get("target", "")), tp):
			continue
		var d: float = (tp[0] as Vector3).distance_to(_ref_pos)
		if best.size() >= FLIGHT_TRACK_BUDGET and d >= best[best.size() - 1]:
			continue
		var at: int = best.size()
		while at > 0 and best[at - 1] > d:
			at -= 1
		best.insert(at, d)
		if best.size() > FLIGHT_TRACK_BUDGET:
			best.remove_at(best.size() - 1)
	_fl_cut = best[best.size() - 1] if best.size() >= FLIGHT_TRACK_BUDGET else INF
	return _fl_cut


## Below this zoom no flight tracks are drawn.  Set low on purpose: watching a von Neumann swarm
## work is done from a WIDE view — that is the whole scale of the thing — and forty tracks is a
## couple of hundred draw calls, nothing beside the clusters.  It only exists to stop the tracks
## from being drawn at horizon zoom, where every one of them is a dot on the origin.
const FLIGHT_MIN_ZOOM: float = 1.6
## Below this zoom clusters are batched points rather than eight-call grain glyphs.  Separate
## from the flight gate because they cost twenty times as much.
const CLUSTER_GLYPH_MIN_ZOOM: float = 3.0
## At most this many clusters are drawn with their grain glyph; the rest are batched points.
## Eight draw calls apiece is affordable for the ones nearest the view and nothing else.
const CLUSTER_GLYPH_BUDGET: int = 60

# ── The cluster shell is sorted into its two tiers ONCE PER VIEW, not once per frame ──
# The patch holds eight thousand clusters and all but a handful of them end up as one entry in a
# batched point cloud.  Their screen positions are a function of the VIEW — the frame's origin,
# the zoom, the two view angles and the panel's size — and of nothing that the simulation
# touches, so while the player is neither panning nor zooming the whole sort produces the same
# answer it produced last frame.
#
# That mattered because the map redraws continuously while the simulation runs: Game pushes
# mission progress and the energy readout every simulated day, each push queues a redraw, and
# the cluster sort was half the resulting frame.  Holding the point cloud and the short list of
# glyph-tier indices across frames takes it out of the frame entirely until the view moves.
var _cl_pts := PackedVector2Array()
var _cl_pt_col := PackedColorArray()
## Indices into star_clusters() of the clusters that get a full grain glyph: Sol's neighbourhood,
## the selection, and whatever the distance budget admits.  Short — tens, not thousands — so
## these are re-projected every frame and only the SORT is cached.
var _cl_glyph_idx := PackedInt32Array()
## The frame origin the three buffers above were sorted at, and everything else about the view
## and the galaxy that could change the answer.  INF so the first frame always rebuilds.
var _cl_ref: Vector3 = Vector3(INF, INF, INF)
var _cl_key: Array = []

## ── The view-INDEPENDENT half of the cluster pass ─────────────────────────────
##
## The same split the star field gets, for the same reason and a bigger number: the shell is
## eight thousand clusters and its rebuild measured 23.8 ms a frame while turning, against 0.6 ms
## standing still. Per cluster the loop was redoing a distance, a _display_radius log, a full
## _rel transform (three dots, a sqrt and a log) and a str()-and-probe into _colonized — none of
## which can change when the camera turns.
##
## Everything here is keyed on the patch, the frame origin, the focus set, the selection and who
## has been settled. Zoom, yaw, pitch and panel size are deliberately absent.
##
## All of them, not just the visible ones: the detail-band test that discards most of the shell
## at a deep zoom is a ZOOM test, so it belongs in the per-frame half. Doing the transform here
## for clusters that frame throws away is work the old loop skipped — but this runs when Sol
## moves, and that one runs sixty times a second.
var _cv_idx: PackedInt32Array = PackedInt32Array()      # index into star_clusters()
var _cv_lp: PackedVector3Array = PackedVector3Array()   # _rel(pos)
var _cv_dr: PackedFloat32Array = PackedFloat32Array()   # _display_radius of the distance
var _cv_dist: PackedFloat32Array = PackedFloat32Array() # plain distance from the frame origin
var _cv_col: PackedColorArray = PackedColorArray()      # resolved colour, settled ones included
## 1 = always a full glyph (Sol's own cluster, or one bordering it), whatever the zoom says.
var _cv_focus: PackedByteArray = PackedByteArray()
var _cv_key: Array = []
var _cv_ref: Vector3 = Vector3(INF, INF, INF)

## Rebuild the cluster pass's view-independent half if anything it depends on has moved.
##
## `tol` is the caller's frame-origin tolerance, not a looser one of this cache's own — what is
## held here includes _rel(pos), a position, so this going stale while the pass around it
## rebuilds would project the previous origin's geometry into the current camera.
func _ensure_cluster_view_cache(cl_all: Array, tol: float) -> void:
	var key: Array = [cl_all.size(), _patch_version, _focus_version, _selected_cluster,
		_colonized.size()]
	if key == _cv_key and _ref_pos.distance_squared_to(_cv_ref) < tol * tol:
		return
	_cv_key = key
	_cv_ref = _ref_pos
	_cv_idx.clear(); _cv_lp.clear(); _cv_dr.clear(); _cv_dist.clear()
	_cv_col.clear(); _cv_focus.clear()
	# Which clusters are drawn IN FULL: Sol's own and the ones bordering it, whose cells have
	# been carved.  The set changes the moment Sol crosses a cluster border, so the detailed
	# neighbourhood travels with the star, and _focus_version is what says that it has.
	var focus: Dictionary = {}
	for fi: int in focus_cluster_indices():
		focus[fi] = true
	for ci in range(cl_all.size()):
		var cl: Dictionary = cl_all[ci]
		var dist: float = (cl["pos"] as Vector3).distance_to(_ref_pos)
		var ccol: Color = cl["color"]
		if _colonized.has(str(cl["name"])):
			ccol = STATUS_COL_HUMAN
		_cv_idx.append(ci)
		_cv_lp.append(_rel(cl["pos"]))
		_cv_dr.append(_display_radius(dist))
		_cv_dist.append(dist)
		_cv_col.append(ccol)
		_cv_focus.append(1 if (focus.has(ci) or bool(cl.get("is_home", false))) else 0)

## Margin, in pixels, around the panel within which a star still counts as on screen — room for
## its corona and any ring drawn around it.
const STAR_SCREEN_PAD: float = 24.0
## At most this many stars are drawn with a BODY; the rest go to the point cloud however large
## they would have been.  A deep zoom can otherwise earn every one of six thousand stars a
## shaded sphere at once.  Bodies go to the nearest, so the sky closest to hand is the detailed
## part — and colonies, alien systems and the selected star are exempt.
const STAR_BODY_BUDGET: int = 400

## The on-screen radius of a star: distance from the reference frame carries most of it, then the
## zoom, damped perspective, and its evolutionary phase — a red giant swells, a remnant shrinks
## to almost nothing.  Feeds both the level of detail and the point cut, so everything the map
## decides about a star follows from one number.
func _star_screen_radius(lp: Vector3, b: Basis, star_maxdr: float, st: Dictionary) -> float:
	var rad: float = lerpf(7.5, 1.0, clampf(lp.length() / star_maxdr, 0.0, 1.0))
	# Stars scale with the zoom.  They used to hold their size at every zoom, which meant pulling
	# back to galaxy scale packed six thousand unchanged dots into a quarter of the panel and read
	# as one solid blob — and pushing in on a neighbour never made it any bigger.  Damped by a
	# square root so a 4x zoom doubles a star rather than quadrupling it, and clamped at both ends
	# so nothing vanishes or fills the view.  The level of detail follows for free: zoomed out,
	# stars fall through the tiers into the batched point cloud, which is both what it should look
	# like and the cheapest thing to draw.
	rad *= clampf(pow(_zoom / STAR_ZOOM_REF, STAR_ZOOM_POW), STAR_ZOOM_MIN, STAR_ZOOM_MAX)
	# Foreshortening the spacing while every star stays the same size reads as a warped chart
	# rather than a volume.  Damped and clamped, so a star drifting near the eye swells
	# convincingly without filling the panel.
	rad *= clampf(1.0 + (_persp(lp, b) - 1.0) * 0.6, 0.45, 2.6)
	var ph: String = str(st["phase"])
	if ph in ["Red giant", "Asymptotic giant", "Planetary nebula"]:
		rad *= 1.7
	elif ph == "Supergiant":
		rad *= 2.1
	elif bool(st["remnant"]):
		rad *= 0.55                        # white dwarf / neutron star / black hole: tiny
	return rad

## A laser firing: a faint white beam-trail with a bright white rectangular pulse racing
## to the target.  The pulse grows with the energy (`power`) channelled into the shot.
func _draw_laser_pulse(from: Vector2, to: Vector2, progress: float, power: float,
		count: int = 1) -> void:
	var d := to - from
	var total := d.length()
	if total < 1.0:
		return
	var dir := d / total
	var perp := Vector2(-dir.y, dir.x)
	var head := from + dir * (total * clampf(progress, 0.0, 1.0))
	# The trail clipped to the panel, as the colony and probe tracks are.
	var span: Array = []
	if _clip_segment(from, head, 16.0, span):
		draw_line(from.lerp(head, float(span[0])), from.lerp(head, float(span[1])),
			Color(1.0, 1.0, 1.0, 0.18), 1.0)
	# Rectangular pulse aligned to the beam; length/width scale with channelled energy.
	var half_len := (8.0 + power * 4.0) * 0.5
	var half_wid := (2.0 + power * 1.2) * 0.5
	# The pulse is two polygons at the head, drawn only when the head is near the panel.  At a
	# deep zoom a target a few hundred light-years toward the viewer puts the head tens of
	# thousands of pixels out, where Godot's triangulation of even a quad fails in a good share of
	# orientations and logs an error on every frame.
	if not _on_panel(head, half_len + 24.0):
		return
	var rect := PackedVector2Array([
		head + dir * half_len + perp * half_wid,
		head + dir * half_len - perp * half_wid,
		head - dir * half_len - perp * half_wid,
		head - dir * half_len + perp * half_wid,
	])
	var glow := PackedVector2Array([
		head + dir * (half_len + 3.0) + perp * (half_wid + 2.0),
		head + dir * (half_len + 3.0) - perp * (half_wid + 2.0),
		head - dir * (half_len + 3.0) - perp * (half_wid + 2.0),
		head - dir * (half_len + 3.0) + perp * (half_wid + 2.0),
	])
	draw_colored_polygon(glow, Color(1.0, 1.0, 1.0, 0.25))
	draw_colored_polygon(rect, Color(1.0, 1.0, 1.0, 0.98))
	_draw_salvo_count(head, dir, count, Color(1.0, 1.0, 0.85))

## A von Neumann berserker swarm: a red dashed trail with a menacing red marker.

func _draw_berserker_swarm(from: Vector2, to: Vector2, progress: float, count: int = 1) -> void:
	var d := to - from
	var total := d.length()
	if total < 1.0:
		return
	var dir := d / total
	var period := 12.0
	# Only the stretch on the panel is walked, from the same dash origin, exactly as
	# _draw_travel_dashes does — a track tens of thousands of pixels long is otherwise thousands
	# of draw calls for dashes nobody can see.
	var span: Array = []
	if _clip_segment(from, to, 16.0, span):
		var vis1: float = float(span[1]) * total
		var s := _dash_start(fmod(_dash_phase, period) - period, period, float(span[0]) * total)
		while s < total and s < vis1:
			var a := maxf(s, 0.0)
			var bend := minf(s + 6.0, total)
			if bend > a:
				draw_line(from + dir * a, from + dir * bend, Color(1.0, 0.35, 0.30, 0.5), 1.5)
			s += period
	var head := from + dir * (total * clampf(progress, 0.0, 1.0))
	if not _on_panel(head, 24.0):
		return
	draw_circle(head, 6.0, Color(1.0, 0.30, 0.30, 0.25))
	draw_circle(head, 3.5, Color(1.0, 0.45, 0.35, 0.95))
	_draw_salvo_count(head, dir, count, Color(1.0, 0.55, 0.45))

## An attack fleet: long dashes in the allied colour, for what it goes to make of the system, and
## a chevron at its head pointing the way it flies.
func _draw_attack_fleet(from: Vector2, to: Vector2, progress: float, count: int = 1) -> void:
	var d := to - from
	var total := d.length()
	if total < 1.0:
		return
	var dir := d / total
	var period := 16.0
	var dash_c := Color(STATUS_COL_ALLIED, 0.45)
	var span: Array = []
	if _clip_segment(from, to, 16.0, span):
		var vis1: float = float(span[1]) * total
		var s := _dash_start(fmod(_dash_phase, period) - period, period, float(span[0]) * total)
		while s < total and s < vis1:
			var a := maxf(s, 0.0)
			var bend := minf(s + 10.0, total)
			if bend > a:
				draw_line(from + dir * a, from + dir * bend, dash_c, 1.5)
			s += period
	var head := from + dir * (total * clampf(progress, 0.0, 1.0))
	if not _on_panel(head, 24.0):
		return
	var side := Vector2(-dir.y, dir.x)
	draw_circle(head, 7.0, Color(STATUS_COL_ALLIED, 0.18))
	draw_colored_polygon(PackedVector2Array([head + dir * 6.0, head - dir * 4.0 + side * 4.5,
		head - dir * 1.5, head - dir * 4.0 - side * 4.5]), Color(STATUS_COL_ALLIED, 0.95))
	_draw_salvo_count(head, dir, count, STATUS_COL_ALLIED)

## What an attack fleet of `count` needs at a system, from `intel` (its _intel entry): the lasers
## last seen there and what they take.  Light-delayed, as the readout is, so the fleet meets the
## system as it is when it arrives — which may have built more.
static func fleet_odds_text(intel: Dictionary, count: int) -> String:
	if intel.is_empty():
		return "No civilisation detected there: the fleet will take whatever it finds."
	var lasers_s: String = str(FactionIntel.readout(intel)["lasers"])
	if lasers_s == "unknown":
		return "Its lasers are not resolved: a fleet takes it with more than 1 + 2 per laser."
	var lasers: int = int(lasers_s)
	var need: int = int(fleet_defence(lasers))
	var seen: String = "there" if bool(intel.get("probed", false)) else "last seen there"
	return "%d laser%s %s: it takes more than %d warship%s. %s" % [
		lasers, "" if lasers == 1 else "s", seen, need, "" if need == 1 else "s",
		"This fleet is enough." if count > need else "This fleet is too small and would be lost."]

## Incoming relativistic missile: a faint red trajectory from the hostile source to the
## target, with a sharp bright head and a short trailing streak at the missile's progress.
## `tint` recolours it — an allied strike is the same missile in the allied colour; the default
## (alpha 0) is the hostile red.
func _draw_incoming_missile(from: Vector2, to: Vector2, progress: float, count: int = 1,
		tint: Color = Color(0, 0, 0, 0)) -> void:
	var d := to - from
	var total := d.length()
	if total < 1.0:
		return
	var dir := d / total
	var line_c := Color(1.0, 0.25, 0.22, 0.28)
	var streak_c := Color(1.0, 0.35, 0.28, 0.95)
	var glow_c := Color(1.0, 0.55, 0.35, 0.30)
	var head_c := Color(1.0, 0.85, 0.60, 1.0)
	var count_c := Color(1.0, 0.75, 0.55)
	if tint.a > 0.0:
		line_c = Color(tint, 0.28)
		streak_c = Color(tint, 0.95)
		glow_c = Color(tint, 0.30)
		head_c = Color(tint.lerp(Color.WHITE, 0.6), 1.0)
		count_c = tint.lerp(Color.WHITE, 0.3)
	# Faint full trajectory so the player can trace where it's coming from — the part of it on
	# the panel, as the other tracks are clipped.
	var span: Array = []
	if _clip_segment(from, to, 16.0, span):
		draw_line(from + d * float(span[0]), from + d * float(span[1]), line_c, 1.0, true)
	var p := clampf(progress, 0.0, 1.0)
	var head := from + dir * (total * p)
	if not _on_panel(head, 40.0):
		return
	# Bright leading streak (the missile), tapering back along its path.
	var tail := head - dir * minf(26.0, total * p)
	draw_line(tail, head, streak_c, 2.5, true)
	draw_circle(head, 4.5, glow_c)
	draw_circle(head, 2.4, head_c)
	_draw_salvo_count(head, dir, count, count_c)

# ── Projection ────────────────────────────────────────────────────────────────


## Where salvo labels have already been placed this frame, so a later one can step clear of
## them.  Cleared at the top of _draw.
var _salvo_label_pos: Array[Vector2] = []


## "x N" beside a salvo's head when it is more than one round.
##
## A salvo is drawn as a single track: every round in it shares one flight plan, so drawing each
## separately put identical strokes on identical pixels and the player could not tell ten from
## one.  The number is what actually carries that information, so it is written where they are
## already looking — just off the head, square to the track so it never sits on the line.
func _draw_salvo_count(head: Vector2, dir: Vector2, count: int, col: Color) -> void:
	if count <= 1:
		return
	var perp := Vector2(-dir.y, dir.x)
	# Always place the label on the upper side, whichever way the track runs, so a screenful of
	# salvos reads consistently instead of flipping with the heading.
	if perp.y > 0.0:
		perp = -perp
	var at: Vector2 = head + perp * 9.0 + dir * 4.0
	# Salvos sent a year apart on a century-long flight sit almost on top of one another, and
	# their labels ran together into one unreadable number.  Step a colliding label further out
	# along the track's perpendicular until it is clear of the ones already placed.
	for _try in range(6):
		var clash: bool = false
		for placed: Vector2 in _salvo_label_pos:
			if absf(placed.x - at.x) < 22.0 and absf(placed.y - at.y) < 11.0:
				clash = true
				break
		if not clash:
			break
		at += perp * 11.0
	_salvo_label_pos.append(at)
	var text: String = "x%d" % count
	# A dark backing so the digits stay readable over a crowded star field.
	draw_string(_font, at + Vector2(1.0, 1.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.0, 0.0, 0.0, 0.75))
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)

## Orbit-camera basis from azimuth (_yaw) and elevation (_pitch), with the star
## coordinate Z axis as "up".  Dragging horizontally spins the map about that
## vertical axis like a turntable; dragging vertically raises/lowers the viewpoint.
func _view_basis() -> Basis:
	var ca := cos(_yaw);   var sa := sin(_yaw)
	var ce := cos(_pitch); var se := sin(_pitch)
	var right := Vector3(-sa, ca, 0.0)                 # screen → world right (in XY plane)
	var up    := Vector3(-se * ca, -se * sa, ce)       # screen up (world Z when level)
	var fwd   := Vector3(ca * ce, sa * ce, se)         # toward the viewer (depth)
	return Basis(right, up, fwd)

func _max_dist() -> float:
	all_stars()                        # ensures _max_star_dist matches the current catalogue
	return _max_star_dist

# ── Logarithmic radial scale (to the Hubble horizon) ───────────────────────────
# Distance is mapped through log₁₀(r), so each decade of light-years is one even step
# out from Sol and the whole observable universe fits in the panel.  The direction of
# every star is preserved; only its radius is compressed.  At this scale the nearest
# stars (a single decade or two out) are a tight knot near the centre and the rings run
# all the way to the Hubble horizon — zoom in to resolve the local neighbourhood.

## Real light-years → display radius (log₁₀, clamped so everything inside 1 ly sits at
## the centre and the Sun stays exactly at the origin).
func _display_radius(r_ly: float) -> float:
	return log(maxf(r_ly, 1.0)) * INV_LN10

## A point remapped onto the log radial scale, preserving its 3D direction.
func _log_pos(p: Vector3) -> Vector3:
	var r := p.length()
	if r < 1.0e-6:
		return Vector3.ZERO
	return p * (_display_radius(r) / r)

## A world position in the CURRENT reference frame, rotated into the GALACTIC frame and then
## log-remapped: log(R·(pos − _ref_pos)), where R maps equatorial axes to (galactic centre,
## l=90, pole).  Rotating into the galactic frame lays the Milky Way's disk flat on the map's
## reference plane (z ≈ 0), so the galaxy "lies on the plane" instead of at a random tilt.  The
## reference object still lands at the origin; distances (log radius) are unchanged by rotation.
func _rel(p: Vector3) -> Vector3:
	var v := p - _ref_pos
	return _log_pos(Vector3(v.dot(_g_x), v.dot(_g_y), v.dot(_g_z)))

## Largest display radius shown — the Hubble horizon — used to fit the whole map.
func _max_display_radius() -> float:
	if _max_dr_cache <= 0.0:
		_max_dr_cache = maxf(_display_radius(HUBBLE_HORIZON_LY), 0.001)
	return _max_dr_cache

## Display radius of the farthest catalogued star — used to normalise depth shading so
## the near/far size cue still reads across the tiny local cluster (not the whole void).
func _max_star_display_radius() -> float:
	return maxf(_display_radius(_max_dist()), 0.001)

## Pixels per display-unit so the Hubble horizon fits the panel with a margin.
func _fit_scale(center: Vector2) -> float:
	return (minf(center.x, center.y) * 0.86 / _max_display_radius()) * _zoom

## Opacity (0..1) for an object's name + drop-line, from its log-distance `rd` and the
## current view radius.  Full inside the band [INNER, OUTER] × view_radius and fading
## smoothly to 0 at each edge, so labels ease in/out as you zoom instead of popping.
## 0 means don't draw at all.
func _detail_alpha(rd: float) -> float:
	var view_radius := _max_display_radius() / _zoom
	var hi := view_radius * LABEL_OUTER_FRAC
	var lo := view_radius * LABEL_INNER_FRAC
	if rd <= lo or rd >= hi:
		return 0.0
	var t := (rd - lo) / (hi - lo)          # 0 at inner edge, 1 at outer edge
	return clampf(t / LABEL_FADE, 0.0, 1.0) * clampf((1.0 - t) / LABEL_FADE, 0.0, 1.0)

## Copy of a colour with its alpha scaled by `a` (for fading labels/lines).
func _fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)

## "10ⁿ ly" label for the decade-k ring (k = order of magnitude in light-years).
func _decade_label(k: int) -> String:
	var sup := ""
	for ch in str(k):
		sup += str(SUPERSCRIPT[int(ch)])
	return "10%s ly" % sup

## How far outside the panel a galaxy may sit and still be drawn — enough to keep a glyph whose
## label is on screen, and nothing beyond that.
const GALAXY_SCREEN_PAD: float = 140.0
## Beyond this distance from the origin a small polygon cannot be triangulated reliably; see
## _draw_galaxy_glyph.  Far outside any real panel, so it only ever catches the pathological
## case that the screen cull below has somehow missed.
const POLY_SAFE_PX: float = 50_000.0

## A small tilted-ellipse "disk + core" glyph so galaxies read distinctly from stars.
## `alpha` dims the whole glyph (used as galaxies recede toward the horizon).
##
## Refuses to draw at a position it cannot draw correctly.  draw_colored_polygon triangulates in
## 32-bit floats on ABSOLUTE coordinates, so a 6-pixel ellipse centred a few hundred thousand
## pixels away loses its own area to cancellation and the call fails with "triangulation failed",
## taking the rest of the canvas item's output with it.  At zoom 80 the farthest galaxies project
## to ±300 000 px, which is where this was coming from — the caller culls them now, and this is
## the backstop for any other caller.
func _draw_galaxy_glyph(sp: Vector2, rad: float, col: Color, tilt: float, alpha: float = 1.0) -> void:
	if rad <= 0.0 or not (is_finite(sp.x) and is_finite(sp.y)):
		return
	if absf(sp.x) > POLY_SAFE_PX or absf(sp.y) > POLY_SAFE_PX:
		return
	var pts := PackedVector2Array()
	var ct := cos(tilt)
	var st := sin(tilt)
	for i in range(24):
		var t := TAU * float(i) / 24.0
		var ex := rad * cos(t)            # semi-major
		var ey := rad * 0.45 * sin(t)     # squashed into a disk
		pts.append(sp + Vector2(ex * ct - ey * st, ex * st + ey * ct))
	draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.30 * alpha))
	draw_circle(sp, rad * 0.42, Color(col.r, col.g, col.b, 0.95 * alpha))   # bright core

## Glyph + label for an intra-galactic landmark, distinct per kind:
##   cluster   — a small scatter of dots (a knot of stars)
##   nebula    — a soft translucent blob
##   structure — a faint open ring (spiral arm / bulge region)
func _draw_landmark(sp: Vector2, kind: String, col: Color, alpha: float, label_text: String) -> void:
	var c := _fade(col, alpha)
	match kind:
		"cluster":
			for off in [Vector2(0, -2), Vector2(-2, 1), Vector2(2, 1), Vector2(0, 2), Vector2(-1, -1)]:
				draw_circle(sp + off, 1.1, c)
		"nebula":
			draw_circle(sp, 6.0, _fade(col, alpha * 0.22))
			draw_circle(sp, 3.0, _fade(col, alpha * 0.38))
			draw_circle(sp, 1.2, c)
		_:  # structure — spiral arm / bulge
			draw_arc(sp, 7.0, 0.0, TAU, 28, _fade(col, alpha * 0.6), 1.0, true)
	draw_string(_font, sp + Vector2(9.0, 4.0), label_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(col.r, col.g, col.b, 0.8 * alpha))

## Orthographic projection of a world point onto the camera's right/up axes.
## How far back the eye sits, in units of the current view radius.  Small values give a wide,
## dramatic cone; large values flatten toward the orthographic projection this replaced.  This
## is the only knob that decides how strongly the map reads as a volume rather than a chart.
const CAMERA_DIST_VR: float = 2.6
## Nearest depth a point may be projected at, again in view radii.  Anything closer (or behind
## the eye) is clamped rather than flung off-screen or mirrored through the origin.
const NEAR_CLIP_VR: float = 0.35

## Perspective foreshortening at a point: 1.0 at the focal plane, >1 nearer, <1 further.
## Everything on the map — positions, star radii, track widths — goes through this, which is
## what makes depth readable instead of merely sorted.
func _persp(p: Vector3, b: Basis) -> float:
	var vr: float = _view_radius_now()
	var cam: float = vr * CAMERA_DIST_VR
	var near: float = vr * NEAR_CLIP_VR
	# Depth measured from the eye: the focal plane sits at the origin of the current frame.
	var d: float = maxf(cam - p.dot(b.z), near)
	return cam / d

## Territory: one short mark at the centre of every hex cell somebody holds a share of.  The rival
## front and our own regions both come through here, so the two read the same way and differ only
## in colour.
##
## Solid past FrontData.DENIED_SHARE and faint below it.  For the front that is exactly what is
## closed to the swarm, so the map cannot paint a volume as takeable that the targeting refuses.
## Alpha also rises with the share and fades with the detail band.
func _draw_territory(layer: String, cells: Array, version: int, m: TerritoryMarks,
		held_col: Color, part_col: Color, b: Basis, center: Vector2, px_per_unit: float) -> void:
	if not layer_shown(layer) or cells.is_empty():
		# CLEARED, not merely skipped.  A buffer left full is a stale frame's worth of marks
		# waiting to be drawn the moment the layer comes back on at a different camera, and the
		# key would say it was fresh.
		if not m.pts.is_empty():
			m.pts = PackedVector2Array()
			m.col = PackedColorArray()
			m.key = []
		return
	# The frame origin is on the same movement tolerance the stars and clusters use: a static
	# view is most frames.
	var key: Array = [_zoom, _yaw, _pitch, size.x, size.y, version]
	var tol: float = _cluster_pt_tol(px_per_unit)
	if key != m.key or _ref_pos.distance_squared_to(m.ref) >= tol * tol:
		m.key = key
		m.ref = _ref_pos
		var pts := PackedVector2Array()
		var col := PackedColorArray()
		for e in cells:
			var cell: Array = e
			var cpos: Vector3 = cell[0]
			var share: float = clampf(float(cell[1]), 0.0, 1.0)
			if share <= 0.0:
				continue
			# Same early discard the cluster loop uses: _detail_alpha only wants the LENGTH of
			# the transformed position, which is _display_radius of the plain distance.
			var fa: float = _detail_alpha(_display_radius(cpos.distance_to(_ref_pos)))
			if fa <= 0.0:
				continue
			var fp: Vector2 = _project(_rel(cpos), b, center, px_per_unit)
			if fp.x < -STAR_SCREEN_PAD or fp.y < -STAR_SCREEN_PAD \
					or fp.x > size.x + STAR_SCREEN_PAD or fp.y > size.y + STAR_SCREEN_PAD:
				continue
			var fc: Color = held_col if share >= FrontData.DENIED_SHARE else part_col
			# A mark two pixels wide rather than one, so territory reads as territory at a
			# glance instead of as a sparse dusting of points.
			pts.append(fp)
			pts.append(fp + Vector2(2.0, 0.0))
			col.append(Color(fc.r, fc.g, fc.b, fc.a * fa * (0.45 + 0.55 * share)))
		m.pts = pts
		m.col = col
	if m.pts.size() >= 2:
		draw_multiline_colors(m.pts, m.col, 3.0)


func _project(p: Vector3, b: Basis, center: Vector2, px_per_unit: float) -> Vector2:
	return center + Vector2(p.dot(b.x), -p.dot(b.y)) * px_per_unit * _persp(p, b)


## How far the view frame may drift before the cached cluster point cloud is stale.
##
## A cluster r light-years away sits at log₁₀r on the radial scale, so moving the frame by δ
## shifts it by δ/(r·ln10) scale units, which is that times px_per_unit times the perspective
## factor in pixels.  The nearest cluster that is drawn AT ALL sits at the inner edge of the
## detail band — anything closer has faded to nothing — so that bounds the worst case, and the
## perspective factor is at most the camera distance over the near clip.  Solving for half a
## pixel of error gives the tolerance below, which tightens on its own as the player zooms in.
func _cluster_pt_tol(px_per_unit: float) -> float:
	var r_min: float = pow(10.0, (_max_display_radius() / _zoom) * LABEL_INNER_FRAC)
	var persp_max: float = CAMERA_DIST_VR / NEAR_CLIP_VR
	return (0.5 * r_min / INV_LN10) / maxf(px_per_unit * persp_max, 1.0e-6)


## One cluster drawn in full: a ring of grains around a brighter core, so it reads as a GROUP of
## suns and never gets mistaken for one.
##
## Called off the cached glyph list, which is tens of entries, so the transform is redone here
## every frame rather than cached with the point cloud — and the colour with it, which is why a
## colony landing in the player's own neighbourhood shows up immediately.
##
## The home cluster owns the ground the Sun is standing on, so it draws no grains — they would
## just read as a smudge over the Sol marker.  It stays selectable, and still takes the selection
## ring, so its territory can be read like any other cluster's.
func _draw_cluster_glyph(cl: Dictionary, csel: bool, b: Basis, center: Vector2,
		px_per_unit: float) -> void:
	var cp := _project(_rel(cl["pos"]), b, center, px_per_unit)
	if bool(cl.get("is_home", false)):
		if csel:
			draw_arc(cp, 13.0, 0.0, TAU, 28, Color(1.0, 0.95, 0.6, 0.85), 1.5, true)
		return
	var ccol: Color = cl["color"]
	if _colonized.has(str(cl["name"])):
		ccol = STATUS_COL_HUMAN
	var ca: float = _detail_alpha(_display_radius((cl["pos"] as Vector3).distance_to(_ref_pos)))
	var a: float = 1.0 if csel else maxf(ca, 0.25)
	var seed_h: int = hash(str(cl["name"]))
	for k in range(7):
		var ang: float = float((seed_h >> (k * 3)) % 360) * PI / 180.0
		var rad: float = 2.5 + float((seed_h >> (k * 2)) % 5)
		draw_rect(Rect2(cp + Vector2(cos(ang), sin(ang)) * rad - Vector2(0.8, 0.8),
			Vector2(1.6, 1.6)), Color(ccol.r, ccol.g, ccol.b, 0.45 * a))
	draw_circle(cp, 2.2, Color(ccol.r, ccol.g, ccol.b, 0.9 * a))
	if csel:
		draw_arc(cp, 11.0, 0.0, TAU, 28, Color(1.0, 0.95, 0.6, 0.95), 1.5, true)
	# No label.  Most of them are "Cluster q:r-nnn" and the name tells the player nothing a glyph
	# does not — the selection ring says which one is picked and the info box says what it is,
	# which is where the name was actually being read from anyway.

## View radius for the current zoom.  Computed rather than cached: _persp runs during picking
## as well as drawing, and a per-frame cache would be stale for the first click after a zoom.
func _view_radius_now() -> float:
	return maxf(_max_display_radius() / _zoom, 1.0e-6)

## Signed depth along the view axis (larger = nearer the viewer).
func _depth(p: Vector3, b: Basis) -> float:
	return p.dot(b.z)

# ── Drawing ───────────────────────────────────────────────────────────────────

func _draw() -> void:
	_salvo_label_pos.clear()
	# The frame first, before any pass caches a position against it.  Synced at the end, a frame
	# drawn after Sol moved — a load, or a jump while paused — was built around where Sol had
	# been, with nothing queued to redraw it, while a click already picked around where Sol is.
	_sync_sol_frame()
	# Every pass below compares indices against the selection, so it is made current first.
	_resolve_selection()
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, BG_COLOR)
	draw_rect(full, Color(0.4, 0.5, 0.7, 0.25), false, 1.0)

	var center: Vector2 = size * 0.5
	var b := _view_basis()
	var px_per_unit := _fit_scale(center)
	var star_maxdr := _max_star_display_radius()

	# ── Per-frame constants for the two hot loops ────────────────────────────────
	#
	# _project and _detail_alpha are called once per star and once per cluster — fifteen thousand
	# times a frame on a charted map — and both recompute the same handful of frame constants on
	# every single call. _persp alone re-derives the view radius, the camera distance and the
	# near plane per point, through two nested calls, for three numbers that are fixed for the
	# whole frame.
	#
	# Hoisted here and used INLINE in the two loops below. _project and _detail_alpha remain the
	# definition of record and every other caller still goes through them; verify_starmap_project
	# asserts the inlined arithmetic agrees with both exactly, so they cannot drift apart
	# unnoticed.
	var bx: Vector3 = b.x
	var by: Vector3 = b.y
	var bz: Vector3 = b.z
	var vr_now: float = _view_radius_now()
	var cam_d: float = vr_now * CAMERA_DIST_VR
	var near_d: float = vr_now * NEAR_CLIP_VR
	# _detail_alpha's band uses the UNCLAMPED view radius, which is what it computes itself.
	var band_r: float = _max_display_radius() / _zoom
	var band_hi: float = band_r * LABEL_OUTER_FRAC
	var band_lo: float = band_r * LABEL_INNER_FRAC
	var band_span: float = band_hi - band_lo

	# Order-of-magnitude reference rings: one per decade of light-years, out to the
	# Hubble horizon.  On the log px_per_unit they're evenly spaced (log₁₀(10ᵏ) = k), so each
	# step outward is ×10 the distance — the map's way of showing the px_per_unit of the void.
	var max_k: int = int(ceil(_display_radius(HUBBLE_HORIZON_LY)))
	for k in range(0, max_k + 1):
		var r_ly := pow(10.0, float(k))
		if r_ly > HUBBLE_HORIZON_LY:
			break
		var rd := _display_radius(r_ly)
		var pts := PackedVector2Array()
		for i in range(65):
			var a := TAU * float(i) / 64.0
			pts.append(_project(Vector3(cos(a), sin(a), 0.0) * rd, b, center, px_per_unit))
		draw_polyline(pts, RING_COLOR, 1.0, true)
		draw_string(_font, _project(Vector3(rd, 0.0, 0.0), b, center, px_per_unit) + Vector2(3, -3),
			_decade_label(k), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, RING_LABEL)

	# The Hubble horizon itself — the outermost ring, in its own colour.
	var horizon_rd := _display_radius(HUBBLE_HORIZON_LY)
	var hpts := PackedVector2Array()
	for i in range(65):
		var ha := TAU * float(i) / 64.0
		hpts.append(_project(Vector3(cos(ha), sin(ha), 0.0) * horizon_rd, b, center, px_per_unit))
	draw_polyline(hpts, HORIZON_COLOR, 1.5, true)
	# Raised by the label's own height so it sits clear above the horizon ring.
	var horizon_label_y: float = -3.0 - _font.get_height(10)
	draw_string(_font, _project(Vector3(horizon_rd, 0.0, 0.0), b, center, px_per_unit) + Vector2(3, horizon_label_y),
		"Hubble horizon", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, HORIZON_COLOR)

	# Nearby galaxies — out in the far decades, drawn as tilted disk glyphs.  Unbound
	# galaxies recede with cosmic expansion (proper distance × px_per_unit), fading as they
	# near the Hubble horizon and dropping out entirely once they cross it.
	for g: Dictionary in (_galaxies if layer_shown("galaxies") else [] as Array):
		var eff_d: float = float(g["base_dist"])
		if not bool(g["bound"]):
			eff_d *= _cosmic_scale
		if eff_d >= HUBBLE_HORIZON_LY:
			continue   # receded beyond the observable horizon — gone for good
		var gpos: Vector3 = (g["dir"] as Vector3) * eff_d
		var glp := _rel(gpos)
		var gsp := _project(glp, b, center, px_per_unit)
		# Off the panel entirely.  The log-radial px_per_unit spans ten decades, so at a deep zoom most
		# of the extragalactic layer projects hundreds of thousands of pixels away — drawn anyway
		# until now, glyph, drop-line and label alike, for nothing anyone could see.
		if gsp.x < -GALAXY_SCREEN_PAD or gsp.y < -GALAXY_SCREEN_PAD \
				or gsp.x > size.x + GALAXY_SCREEN_PAD or gsp.y > size.y + GALAXY_SCREEN_PAD:
			continue
		var gcol: Color = g["color"]
		# Dim as it approaches the horizon (redshifting out of sight).
		var horizon_fade: float = clampf(
			(HUBBLE_HORIZON_LY - eff_d) / (HUBBLE_HORIZON_LY * 0.3), 0.0, 1.0)
		var g_alpha := _detail_alpha(glp.length()) * horizon_fade
		if g_alpha > 0.0:
			var gfoot := _project(Vector3(glp.x, glp.y, 0.0), b, center, px_per_unit)
			draw_line(gfoot, gsp, _fade(DROP_COLOR, g_alpha), 1.0)
		var tilt: float = float(hash(str(g["name"])) % 360) * (PI / 360.0)
		_draw_galaxy_glyph(gsp, 6.0, gcol, tilt, horizon_fade)

		if g_alpha > 0.0:
			draw_string(_font, gsp + Vector2(9.0, 4.0), str(g["name"]),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(gcol.r, gcol.g, gcol.b, 0.80 * g_alpha))

	# Named intra-galactic landmarks — clusters, nebulae, spiral arms and the bulge — drawn as
	# distinct labelled glyphs so the galaxy has recognisable features between the nearby stars
	# and the extragalactic layer.
	for m: Dictionary in _landmarks:
		var ma: float = _landmark_alpha(m)
		if ma <= 0.0:
			continue
		_draw_landmark(_project(_rel(m["pos"]), b, center, px_per_unit), str(m["kind"]), m["color"],
			ma, str(m["name"]))

	# The generated cluster shell: everything the player can reach but cannot resolve star by
	# star.  Near enough, each is a soft cloud of grains around a brighter core, so it reads as a
	# GROUP of suns and never gets mistaken for one.  Pulled back, the grains are the single most
	# expensive thing on the map — eight draw calls apiece across six hundred clusters, which is
	# several times the whole star field — and at that size they are a smear anyway.  So below
	# CLUSTER_GLYPH_MIN_ZOOM a cluster is one batched point, coloured by whether it has been taken.
	#
	# The sort into those two tiers is CACHED — see _cl_pts — so what follows runs on the frames
	# where the view moved and not on the rest.
	#
	# The distance cuts are refreshed here, before anything reads one: a no-op unless the frame
	# or the catalogue moved, and the sort below needs the cluster cut on the very first frame.
	_refresh_lod_cuts(_ref_pos)
	# Filtered out entirely rather than drawn and discarded: the sort is the expensive half and
	# there is nothing to sort for a layer nobody is looking at.
	# ── Territory, under everything else: the rival front, then our own regions ──
	#
	# Drawn FIRST so it reads as ground the rest of the map sits on top of: a star inside the
	# front still draws as a star, over the stain that says who holds the volume around it.
	# Ours after theirs, so a tile the two are splitting shows our green over their red.
	_draw_territory("front", _front, _front_version, _front_marks,
		FRONT_HELD_COLOR, FRONT_CONTESTED_COLOR, b, center, px_per_unit)
	_draw_territory("regions", _held_regions, _held_regions_version, _region_marks,
		REGION_HELD_COLOR, REGION_SETTLING_COLOR, b, center, px_per_unit)

	var cl_all: Array = star_clusters() if layer_shown("clusters") else ([] as Array)
	var glyphs_ok: bool = _zoom >= CLUSTER_GLYPH_MIN_ZOOM
	# Everything the sort below depends on besides the frame origin, which gets its own
	# tolerance.  The glyph CUT is in here as well as the patch it was computed from: it has its
	# own, much looser movement tolerance, so it can move on a frame where _ref_pos has not.
	#
	# Colonisation enters as a COUNT.  The colour of a settled cluster is baked into the cached
	# point cloud, and the only thing that can change it is a name entering or leaving
	# _colonized — which moves the count, except in the one case where a colony is lost and
	# another gained between two frames.  That leaves a one-pixel point the wrong colour until
	# the next time the view moves; the glyph tier, which is the neighbourhood the player is
	# actually reading, re-derives its colours every frame and is never stale.  The alternative
	# is a value compare of sixteen thousand entries per frame, for that.
	var cl_key: Array = [_zoom, _yaw, _pitch, size.x, size.y, glyphs_ok, cl_all.size(),
		_patch_version, _focus_version, _cluster_glyph_cut, _selected_cluster, _colonized.size()]
	var cl_tol: float = _cluster_pt_tol(px_per_unit)
	if cl_key != _cl_key or _ref_pos.distance_squared_to(_cl_ref) >= cl_tol * cl_tol:
		_cl_ref = _ref_pos
		_cl_key = cl_key
		_cl_pts = PackedVector2Array()
		_cl_pt_col = PackedColorArray()
		_cl_glyph_idx = PackedInt32Array()
		_ensure_cluster_view_cache(cl_all, cl_tol)
		# What a turning frame actually pays. The distance, the log-space position and the
		# colour were all settled above and survive any amount of turning and zooming.
		for k in range(_cv_idx.size()):
			var ci: int = _cv_idx[k]
			var csel: bool = ci == _selected_cluster
			# Decided from the cached radius, BEFORE the projection: at a deep zoom none of eight
			# thousand clusters is in the band, and this is what stops them being projected.
			var cdr: float = _cv_dr[k]
			var ca: float = 0.0
			if cdr > band_lo and cdr < band_hi:
				var ct: float = (cdr - band_lo) / band_span
				ca = clampf(ct / LABEL_FADE, 0.0, 1.0) * clampf((1.0 - ct) / LABEL_FADE, 0.0, 1.0)
			if ca <= 0.0 and not csel:
				continue
			var clp: Vector3 = _cv_lp[k]
			var cs: float = px_per_unit * (cam_d / maxf(cam_d - clp.dot(bz), near_d))
			var cp := Vector2(center.x + clp.dot(bx) * cs, center.y - clp.dot(by) * cs)
			if cp.x < -20.0 or cp.y < -20.0 or cp.x > size.x + 20.0 or cp.y > size.y + 20.0:
				continue
			# A grain ring costs eight draw calls, and the patch holds sixteen thousand clusters,
			# so only the ones that are actually the player's neighbourhood get one.  The focus
			# set is drawn at any zoom — it is a handful of clusters and it is the thing the
			# player is in the middle of — while the rest fall back to the distance budget that
			# keeps a wide view from costing five thousand draw calls.
			#
			# The home cluster is glyph tier too, even though its glyph is only ever a selection
			# ring: see _draw_cluster_glyph.
			if csel or _cv_focus[k] == 1 \
					or (glyphs_ok and _cv_dist[k] <= _cluster_glyph_cut):
				_cl_glyph_idx.append(ci)
				continue
			var ccol: Color = _cv_col[k]
			_cl_pts.append(cp)
			_cl_pts.append(cp + Vector2(1.0, 0.0))
			_cl_pt_col.append(Color(ccol.r, ccol.g, ccol.b, maxf(ca, 0.45)))
	# Glyphs first and the cloud over them, which is the order the single interleaved loop
	# produced: every glyph was drawn as the loop reached it and the batch went out at the end.
	for ci: int in _cl_glyph_idx:
		if ci < cl_all.size():
			_draw_cluster_glyph(cl_all[ci] as Dictionary, ci == _selected_cluster,
				b, center, px_per_unit)
	if _cl_pts.size() >= 2:
		draw_multiline_colors(_cl_pts, _cl_pt_col, 1.6)

	# Stars: six thousand of them now that the whole home cell is charted, so the pass that picks
	# what to draw matters more than the drawing.  Three things keep it cheap.
	#
	# The catalogue is fetched ONCE.  all_stars() was being called twice per star per frame here
	# and a third time in the draw loop below — eighteen thousand static calls a frame for an
	# array that does not change between them.
	#
	# Who holds each star is resolved by index into flat arrays (_ensure_star_holders), not by
	# its name and two dictionary probes per star, so the distance cutoff can exempt colonies
	# and alien systems without paying for those lookups on every star it discards.
	#
	# Anything off the panel is dropped before it costs anything at all.
	#
	# And the far majority never reach the sort at all.  A star small enough to be a bare point
	# has no body to overlap anything, so it is batched straight into a point cloud — one
	# draw_multiline_colors call for the lot — and only the few hundred stars that get a drawn
	# BODY go into `vis` to be depth-sorted.  That is
	# a sort of a couple of hundred entries instead of six thousand, and a couple of hundred
	# per-frame Array allocations instead of six thousand.
	var star_list: Array = _drawn_star_list()
	var star_n: int = star_list.size()
	var vis: Array = []
	var pt_seg := PackedVector2Array()      # the point cloud: two vertices per star
	var pt_col := PackedColorArray()
	var dot_seg := PackedVector2Array()     # the political views' inhabited dots, likewise
	var dot_col := PackedColorArray()
	var dots: bool = _view != VIEW_STARS
	# Everything the pass below depends on, besides the frame origin, which gets its own
	# movement tolerance the way the cluster cache's does.  Who holds what enters as two COUNTS:
	# a name entering or leaving moves one of them, except in the single case where a colony is
	# lost and another gained between two frames — the same trade the cluster cache documents,
	# against a value compare of six thousand entries every frame.  _marked_version covers the
	# swap, and is bumped by the pushes that can cause one.
	var st_key: Array = [_zoom, _yaw, _pitch, size.x, size.y, _selected, star_n,
		_marked_stars, _colonized.size(), _factions.size(), _marked_version,
		_filter_version, _star_body_cut, star_maxdr, catalogue_version()]
	# The frame origin gets a movement TOLERANCE rather than going in the key, exactly as the
	# cluster cache does: a Shkadov-driven Sol moves _ref_pos every single frame, and an exact
	# compare would rebuild the whole pass for a displacement far under one pixel.
	var st_tol: float = _cluster_pt_tol(px_per_unit)
	if st_key != _st_key or _ref_pos.distance_squared_to(_st_ref) >= st_tol * st_tol:
		_st_key = st_key
		_st_ref = _ref_pos
		_ensure_star_view_cache(star_list, st_tol)
		# Everything below is what a turning frame actually pays: the camera-dependent half.
		# The distance, the log-space position, the status colour and the filter were all settled
		# by _ensure_star_view_cache and survive any amount of turning and zooming.
		for k in range(_sv_idx.size()):
			var si: int = _sv_idx[k]
			var d0: float = _sv_d[k]
			var selected: bool = si == _selected
			# Zoom-dependent, so it stays here. The band decides what has faded out entirely.
			var a0: float = 1.0
			if not selected:
				a0 = 0.0
				var sdr: float = _sv_dr[k]
				if sdr > band_lo and sdr < band_hi:
					var stt: float = (sdr - band_lo) / band_span
					a0 = clampf(stt / LABEL_FADE, 0.0, 1.0) \
						* clampf((1.0 - stt) / LABEL_FADE, 0.0, 1.0)
			var important: bool = _sv_imp[k] == 1
			if a0 <= 0.0 and not (important or d0 < STAR_ALWAYS_LY):
				continue
			var lp0: Vector3 = _sv_lp[k]
			# Off the panel entirely.  The log scale puts a colossal distance range on screen at
			# once, so at any real zoom most of the catalogue projects well outside it — a tenth
			# of the catalogue survives this, which is why what happens ABOVE it is what matters.
			var ss: float = px_per_unit * (cam_d / maxf(cam_d - lp0.dot(bz), near_d))
			var sp0 := Vector2(center.x + lp0.dot(bx) * ss, center.y - lp0.dot(by) * ss)
			if sp0.x < -STAR_SCREEN_PAD or sp0.y < -STAR_SCREEN_PAD \
					or sp0.x > size.x + STAR_SCREEN_PAD or sp0.y > size.y + STAR_SCREEN_PAD:
				continue
			# Past STATUS_COLOR_LY a star stops being drawn AS a star.  At that range its spectral
			# class is not the useful fact about it — whether anyone lives there is — so it becomes
			# a single point coloured by who holds it, and nothing else: no body, no corona, no
			# alien or colony ring.  That is also what makes the map affordable, because it is the
			# overwhelming majority of the catalogue: the evolved state and the screen radius below
			# are never even computed for them, and they cost one shared draw call between the lot.
			if _sv_far[k] == 1:
				var fc: Color = _sv_col[k]
				if dots and important:
					dot_seg.append(sp0 - Vector2(VIEW_DOT_PX * 0.5, 0.0))
					dot_seg.append(sp0 + Vector2(VIEW_DOT_PX * 0.5, 0.0))
					dot_col.append(Color(fc, 1.0))
					continue
				pt_seg.append(sp0)
				pt_seg.append(sp0 + Vector2(1.0, 0.0))
				pt_col.append(Color(fc.r, fc.g, fc.b, maxf(a0, STAR_POINT_ALPHA) * fc.a))
				continue
			# Evolved state and screen radius are resolved HERE and carried forward, so the draw
			# loop below never asks for either a second time.  Both are needed to decide the tier,
			# and only the near stars — the ones still drawn AS stars — ever get this far.
			var s0: Dictionary = star_list[si]
			var st0: Dictionary = _star_state(s0)
			var rad0: float = _star_screen_radius(lp0, b, star_maxdr, st0)
			# Point tier: too small for a body, or past the body budget, and with no ring or label
			# to hang off it — so it needs neither sorting nor a draw call of its own.  The budget
			# is what keeps a deep zoom affordable: the log scale can put the whole neighbourhood
			# on screen at a size that earns every star a body, and six thousand bodies is eighty
			# thousand circles.  Bodies go to the nearest stars, by a distance cut that is only
			# redone when the viewpoint has moved appreciably, so the choice is stable frame to
			# frame and never flickers.
			# Being a colony or an alien system is no longer a reason to keep a body.  A settled
			# world still has to be big enough on screen to be worth drawing as a world, and when
			# it is not it becomes a green point like any other holding — which is the whole
			# reason the status palette exists.  It stays exempt from the ZOOM BAND above, so it
			# never disappears; it just stops pretending to be a sphere at a zoom where nothing
			# could be.
			if not selected and (rad0 < STAR_POINT_PX or d0 > _star_body_cut):
				if dots and important:
					dot_seg.append(sp0 - Vector2(VIEW_DOT_PX * 0.5, 0.0))
					dot_seg.append(sp0 + Vector2(VIEW_DOT_PX * 0.5, 0.0))
					dot_col.append(Color(_sv_col[k], 1.0))
					continue
				pt_seg.append(sp0)
				pt_seg.append(sp0 + Vector2(1.0, 0.0))
				# A point reports STATUS, near or far.  A one-pixel dot cannot say anything useful
				# about a photosphere, and the spectral colours it used to carry made a wide view a
				# field of indistinguishable specks — which is exactly the view the player is in
				# when looking for who is out there.
				var pc: Color = _sv_col[k]
				pt_col.append(Color(pc.r, pc.g, pc.b, maxf(a0, STAR_POINT_ALPHA) * pc.a))
				continue
			# Depth is carried in the entry, not recomputed inside the comparator: _depth on both
			# sides of every comparison was thousands of calls a frame for a number that never
			# changes during the sort.
			vis.append([si, lp0, maxf(a0, 0.0), lp0.dot(b.z), rad0, st0, sp0, d0, _sv_col[k]])
		_st_vis = vis
		_st_pts = pt_seg
		_st_col = pt_col
		_st_dots = dot_seg
		_st_dot_col = dot_col
	# Reused when nothing the pass depends on has moved, which is most frames: a map is read far
	# more often than it is turned.
	vis = _st_vis
	pt_seg = _st_pts
	pt_col = _st_col
	dot_seg = _st_dots
	dot_col = _st_dot_col
	# The whole anonymous background in one call.
	if pt_seg.size() >= 2:
		draw_multiline_colors(pt_seg, pt_col, STAR_POINT_W)
	# Over the background, so a holding is never hidden behind an empty star's point.
	if dot_seg.size() >= 2:
		draw_multiline_colors(dot_seg, dot_col, VIEW_DOT_PX)
	vis.sort_custom(func(x: Array, y: Array) -> bool: return float(x[3]) < float(y[3]))
	# Which stars get labelled, decided once for the whole frame.  Candidates are the ones inside
	# the name range that have cleared the inner edge of the view; the biggest of those win, so
	# the labels that survive the cap are the ones the eye was going to land on anyway.  `vis` is
	# a couple of hundred entries, so this costs nothing worth measuring.
	var name_inner: float = _view_radius_now() * NAME_BAND_INNER
	var name_cand: Array = []
	for e: Array in vis:
		if float(e[7]) > NAME_RANGE_LY:
			continue
		if (e[1] as Vector3).length() < name_inner:
			continue
		name_cand.append([float(e[4]), int(e[0])])
	name_cand.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
	var named: Dictionary = {}
	for k in range(mini(name_cand.size(), STAR_NAME_BUDGET)):
		named[int((name_cand[k] as Array)[1])] = true

	for e: Array in vis:
		var i: int = int(e[0])
		var s: Dictionary = star_list[i]
		var lp: Vector3 = e[1]
		var sp: Vector2 = e[6]
		# A selected star keeps full opacity; everything else fades in/out with the view radius.
		var alpha: float = e[2]
		# Lines and names both stop close to home, at their own ranges.  Either one per star reads
		# as depth or as a label for a few dozen neighbours and as clutter for a few thousand,
		# and the home cell now holds a few thousand — so past the neighbourhood a star is a bare
		# point of light.
		var show_line: bool = i == _selected or float(e[7]) <= LINE_RANGE_LY
		if alpha > 0.0 and show_line:
			# Drop line to the reference plane conveys the star's height above/below it.
			var foot := _project(Vector3(lp.x, lp.y, 0.0), b, center, px_per_unit)
			draw_line(foot, sp, _fade(DROP_COLOR, alpha), 1.0)
			draw_circle(foot, 1.5, _fade(DROP_COLOR, alpha))

		# Radius and evolved state came from the culling pass — giants swell and redden, compact
		# remnants shrink to a dim point, so the map visibly ages over time.
		var rad: float = float(e[4])
		# A body is the one thing on the map with room to show a star's own light, so it does:
		# spectral class, evolved phase, the reddening of a giant.  Its rings carry the status.
		# The alignment and species views give that up for the view's own colour, which is
		# their point: every inhabited body painted by who lives there, the rest greyed.
		var col: Color = (e[5] as Dictionary)["color"] if _view == VIEW_STARS else (e[8] as Color)
		if i == _selected:
			draw_circle(sp, rad + 6.0, Color(1.0, 1.0, 1.0, 0.22), true, -1.0, true)
			draw_arc(sp, rad + 6.0, 0.0, TAU, 40, Color(0.9, 0.95, 1.0, 0.9), 1.5, true)
		_draw_star_body(sp, rad, col)
		# Alien presence highlight, in the class colour of STAR_CLASSES — red hostile, orange
		# unfriendly, violet neutral, blue friendly, cyan allied, yellow still unknown — or the
		# view's own colour in the species and intel views.  The HIGHLIGHT is unconditional — it costs one
		# ring and says somebody is there; the NAME is not, and goes by the same band every
		# star's does.
		var fac: String = str(_factions.get(str(s["name"]), ""))
		var ring_col: Color = Color(0, 0, 0, 0)
		if fac != "":
			ring_col = _status_color_of(false, fac) if _view == VIEW_STARS else (e[8] as Color)
			draw_circle(sp, rad + 3.0, Color(ring_col, 0.26))
			draw_arc(sp, rad + 5.5, 0.0, TAU, 32, Color(ring_col, 0.95), 2.0, true)
		# Colonised stars get a steady green ring (named regardless of zoom).
		var colonised: bool = _colonized.has(str(s["name"]))
		if colonised:
			draw_arc(sp, rad + 4.0, 0.0, TAU, 32, Color(0.4, 0.95, 0.55, 0.9), 1.5, true)
		# A known civilisation is named wherever it is: there are a handful of them, they are
		# the thing the player is deciding about, and one cannot be acted on without being
		# identified.
		#
		# A COLONY OF OURS IS NOT EXEMPT.  It used to be, on the same reasoning, and that
		# reasoning stops holding the moment there is more than a handful: the swarm settles
		# tens of thousands of systems, and naming every one of them at every zoom and every
		# distance buries the map under its own labels — including the few names that were
		# worth reading.  Settling a star is not a reason to see its name from the far side of
		# the galaxy, so a colony earns its label on exactly the terms any other star does: the
		# name range, the inner band and the budget.  Selecting one still names it, which is how
		# a colony outside the band is identified.
		if _star_label_shown(i == _selected, named.has(i), alpha):
			var lbl_col: Color = Color(0.88, 0.93, 1.0, 0.95) if i == _selected \
				else Color(0.78, 0.84, 0.96, 0.6)
			if fac != "":
				lbl_col = Color(ring_col.lerp(Color.WHITE, 0.25), 0.95)
			if colonised:
				lbl_col = Color(0.6, 0.95, 0.7, 0.95)
			# Brightness follows the band like any other star's.  A civilisation's label is
			# already in its ring's colour; the colour carries the distinction and does not need
			# the label held at full strength to make it.
			var la: float = 1.0 if i == _selected else alpha
			draw_string(_font, sp + Vector2(rad + 4.0, 4.0), str(s["name"]),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, _fade(lbl_col, la))

	# Sol's projected position under the current reference frame — the origin of our own missions
	# and the default target of incoming attacks (only at screen centre in the Sol frame).
	#
	# SolarSystem.sol_position(), not Vector3.ZERO.  Those are the same point only until a
	# Shkadov thruster runs: after that the origin is where Sol STARTED and sol_position() is
	# where it is now.  Drawn at the origin, the Sun slid off the centre of its own map while the
	# frame stayed correctly locked to the moving star — 391 px adrift after 5 ly, 1 876 px after
	# 200 — and every launch and incoming strike was drawn from the place Sol used to be.
	var sol_px := _project(_rel(SolarSystem.sol_position()), b, center, px_per_unit)

	# In-transit colony missions: an animated dashed line from Sol to the target star,
	# with dashes flowing toward the destination and a marker at the ship's progress.
	#
	# All three flight loops are skipped below FLIGHT_MIN_ZOOM.  Every track is a dashed line, a
	# head marker and a handful of glyphs, drawn per craft per frame — and pulled back far enough
	# they collapse into a scribble over the middle of the map that says nothing about where
	# anything is going, while costing more than the entire star field.
	var show_flights: bool = _zoom >= FLIGHT_MIN_ZOOM
	# Only the nearest FLIGHT_TRACK_BUDGET flights are drawn as tracks.
	#
	# A track is a handful of draw calls — a dashed lane or a hairline with chevrons — and that
	# is already close to the floor for what it is.  Measured at about 45 microseconds each, so
	# three thousand of them is a seventh of a second a frame, and the late-game swarm runs to
	# tens of thousands.  There is no drawing them all: a budget is the only thing that bounds
	# it, and it is the same answer the star field and the cluster shell already give.
	#
	# The cut is the BUDGET-th nearest target, by distance from the view's own frame — so it is
	# the flights around whatever the player is looking at that survive, not the ones that
	# happen to be early in the list.  One pass, no sort.
	var fl_cut: float = _flight_distance_cut() if show_flights else 0.0
	for m: Dictionary in (_missions if show_flights else []):
		var tpos: Array = []
		if not _target_pos(str(m.get("target", "")), tpos):
			continue
		if (tpos[0] as Vector3).distance_to(_ref_pos) > fl_cut:
			continue
		var dst := _project(_rel(tpos[0]), b, center, px_per_unit)
		var dst_res: bool = _endpoint_resolved(str(m.get("target", "")), tpos[0])
		var src: Dictionary = _mission_source(m)
		if src.is_empty():
			continue                       # nowhere to draw it from, and it did not leave the Sun
		var src_px := sol_px
		var src_res: bool = _endpoint_resolved("", SolarSystem.sol_position())
		if not src.has("sol"):
			src_px = _project(_rel(src["pos"]), b, center, px_per_unit)
			src_res = bool(src["resolved"])
		# A colony ship and a self-replicating probe are not the same object and should not
		# read as the same line.
		if str(m.get("kind", "colony")) == "vn":
			_draw_probe_track(src_px, dst, _track_progress(m),
				str(m.get("mission", "colonize")), src_res or dst_res)
		else:
			_draw_travel_dashes(src_px, dst, _track_progress(m))

	# In-flight attacks: a white laser pulse racing out at light speed, or a red von
	# Neumann berserker swarm crawling toward its target.
	for atk: Dictionary in (_attacks if show_flights else []):
		var apos: Array = []
		if not _target_pos(str(atk.get("target", "")), apos):
			continue
		var adst := _project(_rel(apos[0]), b, center, px_per_unit)
		var ap := _track_progress(atk)
		var an: int = int(atk.get("count", 1))
		# The alliance's, from the ally that fired it, in the allied colour.
		if str(atk.get("kind", "")) == "allied":
			var spos: Array = []
			if _target_pos(str(atk.get("source", "")), spos):
				_draw_incoming_missile(_project(_rel(spos[0]), b, center, px_per_unit), adst, ap, an,
					STATUS_COL_ALLIED)
			continue
		match str(atk.get("kind", "")):
			"laser":
				_draw_laser_pulse(sol_px, adst, ap, float(atk.get("power", 1.0)), an)
			"missile":
				_draw_incoming_missile(sol_px, adst, ap, an)   # relativistic kinetic missile
			"fleet":
				_draw_attack_fleet(sol_px, adst, ap, an)       # warships, in the allied colour
			_:
				_draw_berserker_swarm(sol_px, adst, ap, an)

	# Incoming relativistic missiles: a red streak from the hostile source toward the target
	# (Sol, or one of our colonies), with a bright head at the missile's progress.
	for inc: Dictionary in (_incoming if show_flights else []):
		var ipos: Array = []
		if not _target_pos(str(inc.get("source", "")), ipos):
			continue
		var src_px := _project(_rel(ipos[0]), b, center, px_per_unit)
		var tgt_name := str(inc.get("target", "sol"))
		var tgt_px := sol_px
		if tgt_name != "sol":
			var itg: Array = []
			if _target_pos(tgt_name, itg):
				tgt_px = _project(_rel(itg[0]), b, center, px_per_unit)
		var ip := _track_progress(inc)
		var inn: int = int(inc.get("count", 1))
		match str(inc.get("kind", "missile")):
			"berserker":
				_draw_berserker_swarm(src_px, tgt_px, ip, inn)   # slow red replicating swarm
			"laser":
				_draw_laser_pulse(src_px, tgt_px, ip, 1.0, inn)   # white light-speed pulse
			_:
				_draw_incoming_missile(src_px, tgt_px, ip, inn)   # relativistic kinetic missile

	# The Sun — drawn with the same body as every other star, at its position in the current
	# reference frame (map centre only while the frame IS Sol), and as the game's own Sun is:
	# see _sol_state.
	var sol_lp := _rel(SolarSystem.sol_position())
	var sol_st := _sol_state()
	# Same radius rule and the same shaded body as everything else in the catalogue, so the Sun
	# is a lit sphere at the map centre, swells when it leaves the main sequence, and shrinks to
	# a point once the frame is recentred somewhere far away.
	var sol_rad := _star_screen_radius(sol_lp, b, star_maxdr, sol_st)
	_draw_star_body(sol_px, sol_rad, sol_st["color"])
	draw_string(_font, sol_px + Vector2(sol_rad + 4.0, 4.0), "Sol",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.92, 0.7))

	# Title + controls hint.
	draw_string(_font, Vector2(14, 24), "Star Map", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.9, 0.95, 1.0))
	draw_string(_font, Vector2(14, 42), "Drag rotate · scroll zoom · click select · right-click set frame",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.68, 0.8))
	draw_string(_font, Vector2(14, 58), "Log scale · rings = orders of magnitude (ly) · out to the Hubble horizon",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.5, 0.58, 0.72))
	# The individually-catalogued sky: the home cell, charted in full, and how many suns are in
	# it.  Past its edge there are no single stars to resolve at all, only the cluster shell.
	draw_string(_font, Vector2(14, 106),
		"Home cluster charted: %s stars to %s ly" % [
			Units.format_si(float(all_stars().size()), ""),
			Units.format_si(sol_cell_reach_ly(), "")],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.55, 0.72, 0.66))
	# Current reference frame — the object at the map's centre (Sol unless recentred).  A
	# crosshair marks the frame origin (always the centre), labelled with the frame's name.
	var frame_col := Color(0.7, 0.85, 0.7) if _ref_name == "Sol" else Color(0.95, 0.85, 0.55)
	draw_string(_font, Vector2(14, 90),
		"Frame: %s%s" % [_ref_name, "" if _ref_name == "Sol" else "  ·  right-click empty space to reset"],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, frame_col)
	var frame_px := _project(_rel(_ref_pos), b, center, px_per_unit)
	draw_line(frame_px - Vector2(7, 0), frame_px + Vector2(7, 0), _fade(frame_col, 0.7), 1.0)
	draw_line(frame_px - Vector2(0, 7), frame_px + Vector2(0, 7), _fade(frame_col, 0.7), 1.0)
	draw_arc(frame_px, 10.0, 0.0, TAU, 24, _fade(frame_col, 0.5), 1.0, true)
	# Cosmic expansion readout — once space has stretched noticeably.
	if _cosmic_scale > 1.01:
		draw_string(_font, Vector2(14, 74),
			"Cosmic expansion ×%s — unbound galaxies receding" % Units.format_si(_cosmic_scale, ""),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.78, 0.55, 0.62))

	# Selected-cluster info box — the same slot the star readout uses, so only one is ever up.
	if _selected_cluster >= 0:
		var cl: Dictionary = star_clusters()[_selected_cluster]
		# A cluster is taken a piece at a time, so it reports a FRACTION rather than a flag.
		var frac: float = clampf(float(_cluster_frac.get(str(cl["name"]), 0.0)), 0.0, 1.0)
		var stars: float = float(cl["stars"])
		var status: String
		if frac >= 1.0:
			status = "Wholly settled"
		elif frac > 0.0:
			status = "%d%% colonised  (%s of %s stars)" % [
				int(round(frac * 100.0)),
				Units.format_si(stars * frac, ""), Units.format_si(stars, "")]
		else:
			status = "Uncolonised"
		var home: bool = bool(cl.get("is_home", false))
		var clines: Array
		if home:
			clines = [
				str(cl["name"]),
				"Home territory",
				"Sol and the catalogued neighbourhood",
			]
		else:
			clines = [
				str(cl["name"]),
				"Open cluster",
				"%s light-years" % Units.format_si(
					((cl["pos"] as Vector3) - SolarSystem.sol_position()).length(), ""),
				"%s stars" % Units.format_si(stars, ""),
				status,
			]
		# Voronoi territory: the part of the home tile that lies nearer to this cluster than to
		# any other.  A cluster out on its own owns a great deal of empty space; one wedged
		# between neighbours owns almost none.  Reported as a volume and as the width of the
		# equivalent sphere, which is the number that says how far its writ actually runs.
		var vol: float = float(cl.get("volume", 0.0))
		var tile_vol: float = tile_volume_ly3()
		if vol > 0.0 and tile_vol > 0.0:
			clines.append("Territory %s ly³  (%.1f%% of tile)" % [
				Units.format_si(vol, ""), 100.0 * vol / tile_vol])
			clines.append("≈ %s ly across  ·  %s suns" % [
				Units.format_si(2.0 * pow(vol * 3.0 / (4.0 * PI), 1.0 / 3.0), ""),
				Units.format_si(stars_in_volume(cl["pos"] as Vector3, vol), "")])
		if home:
			# The one territory whose stars are placed one by one rather than counted in bulk.
			clines.append("%s charted individually" % Units.format_si(
				float(all_stars_full().size()), ""))
			clines.append("charted in full to %s ly" % Units.format_si(sol_cell_reach_ly(), ""))
		if not home:
			# Who else is in there.  A share, like everything else about a cluster: the systems
			# are not resolved individually, so neither are their inhabitants.
			var alien: float = clampf(float(_cluster_alien.get(str(cl["name"]), 0.0)), 0.0, 1.0)
			if alien > 0.0:
				clines.append("Inhabited: %s of %s stars (%.1f%%)" % [
					Units.format_si(stars * alien, ""), Units.format_si(stars, ""),
					alien * 100.0])
			else:
				clines.append("No civilisations detected")
			# Too far to resolve individually — this is what you get INSTEAD of picking a star.
			clines.append("Beyond individual resolution;")
			clines.append("settled — and defended — a share at a time.")
		_draw_info_box(clines)
	# Selected-star info box.
	elif _selected >= 0:
		var s: Dictionary = all_stars()[_selected]
		# From where Sol is now, which is what a launch to it is priced on — see _selected_dist.
		var lines: Array = [str(s["name"]),
			"%.2f light-years" % ((s["pos"] as Vector3) - SolarSystem.sol_position()).length(),
			"Spectral type %s" % str(s["spectral"])]
		# Live stellar state at the current game year — phase, power output, mass, lifespan.
		var st: Dictionary = _star_state(s)
		var zams: float = float(s.get("mass", 1.0))
		lines.append("Phase: %s" % str(st["phase"]))
		lines.append("Output: %s  (%s Lsun)" % [
			Units.format_si(float(st["lum_w"]), "W"), _fmt_lum(float(st["lum_lsun"]))])
		lines.append("Mass now: %.2f Msun  ·  usable %s" % [
			float(st["mass_msun"]), Units.format_si(StellarEvolution.total_usable_mass_kg(zams), "kg")])
		var msl: float = float(st["ms_life"])
		var age_now: float = _star_age_now(s)
		if str(st["phase"]) == "Main sequence":
			lines.append("Main-sequence span %s  ·  leaves in %s" % [
				Units.format_si(msl, "yr"), Units.format_si(maxf(msl - age_now, 0.0), "yr")])
		else:
			lines.append("Main-sequence span %s  ·  ends as %s" % [
				Units.format_si(msl, "yr"), StellarEvolution.remnant_kind(zams)])
		var sfac: String = str(_factions.get(str(s["name"]), ""))
		match sfac:
			"hostile":
				lines.append("⚠ Hostile to us")
			"unfriendly":
				lines.append("▽ Unfriendly to us: trades dear, never allies")
			"neutral":
				lines.append("○ Neutral toward us")
			"friendly":
				lines.append("◇ Friendly to us")
			"allied":
				lines.append("◆ Allied with us")
			"unknown":
				lines.append("? Inhabited — attitude to us unknown")
		# Who is there and what they hold, under the star they hold it at. These used to be three
		# labels in the action panel two corners away, which asked the player to read the system
		# in one place and act on it in another, and repeated the name and distance to do it.
		var tint: Dictionary = {}
		for blk: Array in [[_intel_text, UIPalette.WARN], [_target_text, UIPalette.TEXT],
				[_lineage_text, UIPalette.GOOD]]:
			var body: String = str(blk[0])
			if body == "":
				continue
			for ln: String in body.split("\n"):
				if ln.strip_edges() == "":
					continue
				tint[lines.size()] = blk[1]
				lines.append(ln)
		_draw_info_box(lines, tint)

## How wide the readout has to be for `lines`: the longest of them, never below INFO_BOX_MIN_W
## and never wider than the map it sits in.
##
## Its own function because it is the part with a failure mode. The box was a fixed 320 px while
## it held a star's physics, whose lines are all about the same length; it now also carries the
## blocks naming a civilisation's buildings and a colony's lineage, which are as long as the
## names in them, and a fixed width clips those instead of growing to them.
func info_box_width(lines: Array) -> float:
	var w: float = INFO_BOX_MIN_W
	for li in range(lines.size()):
		w = maxf(w, _font.get_string_size(str(lines[li]), HORIZONTAL_ALIGNMENT_LEFT, -1,
			12 if li == 0 else 11).x + 20.0)
	return minf(w, maxf(INFO_BOX_MIN_W, size.x - 2.0 * INFO_BOX_INSET))


## The bottom-left readout, shared by the star and cluster selections so they cannot drift apart.

## `tint` colours the lines that are not ordinary body text, by index — a detected
## civilisation's infrastructure, our own colony's, what its people have become.
##
## The width is MEASURED rather than fixed at 320 px. It was fixed while the box held a star's
## physics, whose lines are all about the same length; it now also carries blocks naming
## buildings and lineages, and a fixed width clips those instead of growing. Bound to the left
## edge, so what it gains extends to the right, away from the edge it is docked to — the mirror
## of the action panel in the other corner.
func _draw_info_box(lines: Array, tint: Dictionary = {}) -> void:
	var w: float = info_box_width(lines)
	var h: float = 16.0 * lines.size() + 16.0
	var box := Rect2(Vector2(INFO_BOX_INSET, size.y - h - INFO_BOX_INSET), Vector2(w, h))
	draw_rect(box, Color(0.06, 0.08, 0.14, 0.92))
	draw_rect(box, Color(0.4, 0.55, 0.8, 0.5), false, 1.0)
	for li in range(lines.size()):
		var col: Color = Color(0.92, 0.96, 1.0) if li == 0 else Color(0.7, 0.78, 0.9)
		if tint.has(li):
			col = tint[li]
		draw_string(_font, box.position + Vector2(10, 19 + li * 16), str(lines[li]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if li == 0 else 11, col)


# ── Input ─────────────────────────────────────────────────────────────────────

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_dragging = true
					_drag_moved = false
					_last_mouse = mb.position
				else:
					if _dragging and not _drag_moved:
						_try_select(mb.position)
					_dragging = false
				accept_event()
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_zoom = clampf(_zoom * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
					queue_redraw()
				# Swallow the wheel press AND its release — the solar-system camera zooms
				# on the *released* "zoom in/out" action (camera_3d.gd), so accepting only
				# the press let the release leak through and zoom the background.
				accept_event()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_zoom = clampf(_zoom / ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
					queue_redraw()
				accept_event()
			MOUSE_BUTTON_RIGHT:
				# Recentre the reference frame: right-click a star, nebula, or galaxy (incl. the
				# Galactic Centre) → centre on it; right-click empty space → reset to Sol.
				if mb.pressed:
					_try_set_frame(mb.position)
				accept_event()
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
				accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var d := mm.position - _last_mouse
		_last_mouse = mm.position
		if d.length() > 1.5:
			_drag_moved = true
		_yaw -= d.x * ROT_SENS
		_pitch = clampf(_pitch + d.y * ROT_SENS, MIN_PITCH, MAX_PITCH)
		queue_redraw()
		accept_event()

## Recentre the reference frame on whatever the player right-clicked — the nearest star, nebula/
## cluster landmark, or galaxy (including the Galactic Centre) — else reset to Sol (empty space).
## Positions re-lay-out around the new origin.
func _try_set_frame(mouse: Vector2) -> void:
	_sync_sol_frame()
	var center: Vector2 = size * 0.5
	var b := _view_basis()
	var px_per_unit := _fit_scale(center)
	var best_pos: Vector3 = Vector3.ZERO
	var best_name: String = ""
	var best_d: float = INF
	# Stars (tight tolerance — they're dense), and only the ones drawn: see _nearest_drawn_star.
	var hit: Array = []
	var si: int = _nearest_drawn_star(mouse, b, center, px_per_unit, PICK_PX, hit)
	if si >= 0:
		best_d = float(hit[0])
		best_pos = all_stars()[si]["pos"]
		best_name = str(all_stars()[si]["name"])
	# Nebulae / clusters (labelled markers — looser tolerance), while they are drawn.
	for m: Dictionary in _landmarks:
		if _landmark_alpha(m) <= 0.0:
			continue
		var dm := _project(_rel(m["pos"]), b, center, px_per_unit).distance_to(mouse)
		if dm < FRAME_PICK_PX and dm < best_d:
			best_d = dm
			best_pos = m["pos"]
			best_name = str(m["name"])
	# Galaxies, including the Galactic Centre (Sgr A*) — at their current (expansion-adjusted)
	# spot, while their layer is shown.
	for g: Dictionary in (_galaxies if layer_shown("galaxies") else [] as Array):
		var eff_d: float = float(g["base_dist"])
		if not bool(g["bound"]):
			eff_d *= _cosmic_scale
		if eff_d >= HUBBLE_HORIZON_LY:
			continue
		var gpos: Vector3 = (g["dir"] as Vector3) * eff_d
		var dg := _project(_rel(gpos), b, center, px_per_unit).distance_to(mouse)
		if dg < FRAME_PICK_PX and dg < best_d:
			best_d = dg
			best_pos = gpos
			best_name = str(g["name"])
	if best_name != _ref_name and (best_name != "" or _ref_name != "Sol"):
		UISound.play(UISound.ROW)
	if best_name != "":
		_ref_pos = best_pos
		_ref_name = best_name
	else:
		# Empty space → back to the Sol frame, wherever Sol has got to: under a Shkadov thruster
		# the star is no longer at the origin it started from.
		_ref_pos = SolarSystem.sol_position()
		_ref_name = "Sol"
	queue_redraw()

## Hold the Sol frame on Sol as it moves.  Everything on the map is drawn relative to _ref_pos,
## so this is the whole of what a moving star means for the view: the neighbourhood slides past.
func _sync_sol_frame() -> void:
	if _ref_name == "Sol" and not _ref_pos.is_equal_approx(SolarSystem.sol_position()):
		_ref_pos = SolarSystem.sol_position()
		# The level-of-detail cuts are NOT invalidated here.  They used to be, and that was the
		# whole problem: Sol drifting a hundredth of a light-year forced a full redo every
		# frame.  _refresh_lod_cuts compares against its own tolerance and will redo them when
		# the reference has actually moved far enough to change which objects are selected.


## Show or hide the aiming button, and say where the star is headed.  Called by Game whenever the
## star's state changes.
func set_thruster_state(has_mirrors: bool, drift_ly: float, aim: String) -> void:
	if _thrust_btn:
		_thrust_btn.visible = has_mirrors
		_thrust_btn.tooltip_text = ("Push Sol towards this star" if aim == ""
			else "Now aimed at %s — %.2f ly travelled" % [aim, drift_ly])
	queue_redraw()


## Pick the nearest projected star to the click (within PICK_PX); clicking empty space clears it.
func _try_select(mouse: Vector2) -> void:
	# In the frame the map is drawn in: see the top of _draw.
	_sync_sol_frame()
	var center: Vector2 = size * 0.5
	var b := _view_basis()
	var px_per_unit := _fit_scale(center)
	# A hidden star is not clickable.  The filter, the render cutoff and the zoom band all have to
	# reach the pick as well as the draw, or clicking apparently empty space selects something
	# that is not on screen — and the launch panel then opens on a target the player cannot see.
	var hit: Array = []
	var best: int = _nearest_drawn_star(mouse, b, center, px_per_unit, PICK_PX, hit)
	var best_d: float = float(hit[0])
	# Clusters are picked from the same click.  Past STAR_RENDER_MAX_LY there are no stars to
	# compete with, so a generous radius just makes them easy to hit.
	var best_c: int = -1
	var best_cd: float = CLUSTER_PICK_PX
	var clusters: Array = star_clusters()
	for ci in range(clusters.size()):
		if not _cluster_pickable(ci):
			continue
		var clp: Vector3 = _rel(clusters[ci]["pos"])
		# Faded out of the zoom band, a cluster is not drawn, so it is not there to click either.
		if ci != _selected_cluster and _detail_alpha(clp.length()) <= 0.0:
			continue
		var cd := _project(clp, b, center, px_per_unit).distance_to(mouse)
		if cd < best_cd:
			best_cd = cd
			best_c = ci
	# Whichever is genuinely nearer the cursor wins; a hit on one clears the other.
	if best_c >= 0 and (best < 0 or best_cd <= best_d):
		_selected = -1
		_selected_cluster = best_c
	else:
		_selected = best
		_selected_cluster = -1
	# A click that lands on something is a row picked out of the sky; one on nothing is silent.
	if _selected >= 0 or _selected_cluster >= 0:
		UISound.play(UISound.ROW)
	_update_launch_ui()
	queue_redraw()
	star_selected.emit(selected_star())
