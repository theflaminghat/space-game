class_name LaunchPlanner

## Pure, stateless launch math — the single source of truth for trajectory cost and
## time, shared by the interactive LaunchPanel and the AutomationPanel's executor so
## the two can never drift.  Every function is static and takes the world state it
## needs (orbital angles, multipliers) as arguments rather than reading any UI.
##
## A launch is a constant-acceleration (brachistochrone) transfer; the chosen fuel
## fixes the acceleration.  Costs scale with the trajectory's Δv budget and how well
## the launch window is phased.

## Orbit radii (AU) for every launch endpoint.  The Sun is a close solar orbit
## (Parker-probe class) — shedding Earth's orbital speed to fall in makes it costly.
const PLANET_ORBIT_AU := {
	"Mercury": 0.387, "Venus": 0.723, "Earth": 1.0,   "Mars": 1.524,
	"Jupiter": 5.203, "Saturn": 9.537, "Uranus": 19.191, "Neptune": 30.069,
	"Sun": 0.05,
	# Traffic to the belt lands at Ceres, its hub (see asteroid_belt.gd).
	"Asteroid Belt": 2.7675,
	# And to the Kuiper belt at Quaoar, its hub, at its mean distance (see kuiper_belt.gd).
	"Kuiper Belt": 43.331,
}

## Key a body's display name to its entry in the orbital-angle map Game supplies (which is keyed
## by body id: "asteroid_belt", not "asteroid belt").
static func _angle_key(name: String) -> String:
	return heliocentric_body(name).to_lower().replace(" ", "_")

const AU_METERS:        float = 1.495978707e11
const LIGHT_SPEED:      float = 2.998e8    # m/s
const LOCAL_ORBIT_DAYS: int   = 30         # surface-to-orbit insertion baseline
const V_EARTH_KMS:      float = 29.78      # circular heliocentric speed at 1 AU
const SURFACE_TO_ORBIT_DV: float = 9.0     # Δv every launch pays; the 1.0× baseline
const PHASE_ENERGY_WEIGHT: float = 1.0     # extra fuel a worst-case window adds

## The planet a launch endpoint circles the Sun with: the endpoint itself, or a moon's parent.
## Accepts a moon's display name ("Luna", what the LaunchPanel passes) or its capitalised body id
## ("Earth Moon 0", what the automation executor passes).  Without this every moon fell through
## to the 1 AU default and was costed as if it orbited where Earth does.
static func heliocentric_body(name: String) -> String:
	if PLANET_ORBIT_AU.has(name):
		return name
	var id: String = name.to_lower().replace(" ", "_")
	for mid: String in PlanetData.MOON_NAMES:
		if mid == id or str(PlanetData.MOON_NAMES[mid]) == name:
			return mid.substr(0, mid.find("_moon_")).capitalize()
	return name

static func orbit_au(name: String) -> float:
	return float(PLANET_ORBIT_AU.get(heliocentric_body(name), 1.0))

## Mean motion (rad/day) of a circular orbit at semi-major axis a_au.
static func mean_motion(a_au: float) -> float:
	return TAU / (365.25 * pow(a_au, 1.5))

## Heliocentric Hohmann transfer Δv (km/s) between two circular orbits (AU).
static func hohmann_delta_v(r1: float, r2: float) -> float:
	if is_equal_approx(r1, r2):
		return 0.0
	var vc1: float = V_EARTH_KMS / sqrt(r1)
	var vc2: float = V_EARTH_KMS / sqrt(r2)
	var dv1: float = absf(vc1 * (sqrt(2.0 * r2 / (r1 + r2)) - 1.0))
	var dv2: float = absf(vc2 * (1.0 - sqrt(2.0 * r1 / (r1 + r2))))
	return dv1 + dv2

## Cost multiplier from the trajectory's total Δv vs a bare surface-to-orbit launch.
static func difficulty_factor(origin: String, target: String) -> float:
	var total_dv: float = SURFACE_TO_ORBIT_DV \
		+ hohmann_delta_v(orbit_au(origin), orbit_au(target))
	return total_dv / SURFACE_TO_ORBIT_DV

## Straight-line distance the ship crosses (AU): the live separation between origin and
## target at the chosen start offset, falling back to a representative separation.
static func transfer_distance_au(origin: String, target: String,
		angles: Dictionary, offset_days: float) -> float:
	var r1: float = orbit_au(origin)
	var r2: float = orbit_au(target)
	# A moon rides its planet's orbital angle.
	var ol := _angle_key(origin)
	var tl := _angle_key(target)
	if angles.has(ol) and angles.has(tl):
		var a1: float = float(angles[ol]) + mean_motion(r1) * offset_days
		var a2: float = float(angles[tl]) + mean_motion(r2) * offset_days
		var p1 := Vector2(r1 * sin(a1), r1 * cos(a1))
		var p2 := Vector2(r2 * sin(a2), r2 * cos(a2))
		return maxf(p1.distance_to(p2), 0.001)
	return maxf((r1 + r2 + absf(r2 - r1)) * 0.5, 0.001)

## Launch-window energy multiplier (≥ 1.0): how far the real planet configuration at
## departure is from the ideal Hohmann phase.  1.0 when origin == target.
static func path_energy_factor(origin: String, target: String,
		angles: Dictionary, offset_days: float) -> float:
	if origin == target:
		return 1.0
	var ol := _angle_key(origin)
	var tl := _angle_key(target)
	# A planet and its own moon share a heliocentric orbit — there is no window to phase.
	if ol == tl:
		return 1.0
	if not (angles.has(ol) and angles.has(tl)):
		return 1.0
	var a1: float = orbit_au(origin)
	var a2: float = orbit_au(target)
	var ang1: float = float(angles[ol]) + mean_motion(a1) * offset_days
	var ang2: float = float(angles[tl]) + mean_motion(a2) * offset_days
	var ideal_lead: float = PI * (1.0 - pow((a1 + a2) / (2.0 * a2), 1.5))
	var lead: float  = fposmod(ang2 - ang1, TAU)
	var ideal: float = fposmod(ideal_lead, TAU)
	var diff: float = absf(lead - ideal)
	diff = minf(diff, TAU - diff)
	return 1.0 + PHASE_ENERGY_WEIGHT * (diff / PI)

## Transit time in days.  Local orbit insertion (origin == target) is a fixed
## baseline; an interplanetary transfer is a brachistochrone floored at light-time.
## `dur_mult` folds in the origin's infrastructure discount (a Space Elevator).
static func duration_days(origin: String, target: String, arrival: String,
		accel: float, angles: Dictionary, offset_days: float, dur_mult: float) -> int:
	if origin == target:
		if arrival == "orbit":
			return maxi(1, int(round(LOCAL_ORBIT_DAYS * dur_mult)))
		return 0
	var d_m: float = transfer_distance_au(origin, target, angles, offset_days) * AU_METERS
	var t_s: float = maxf(2.0 * sqrt(d_m / accel), d_m / LIGHT_SPEED)
	return maxi(1, int(round(t_s / 86400.0 * dur_mult)))

## True when a transfer is pinned at the light-travel-time floor (for UI tagging).
static func is_light_limited(origin: String, target: String, accel: float,
		angles: Dictionary, offset_days: float) -> bool:
	var d_m: float = transfer_distance_au(origin, target, angles, offset_days) * AU_METERS
	return 2.0 * sqrt(d_m / accel) <= d_m / LIGHT_SPEED

## Rockets (vehicle mass) a mission needs: base × Δv difficulty × origin cost discount.
static func rockets(mission_idx: int, origin: String, target: String, cost_mult: float) -> int:
	var base: float = float(MissionData.MISSION_TYPES[mission_idx].get("rockets", 1))
	return maxi(1, int(ceil(base * difficulty_factor(origin, target) * cost_mult)))

## Vehicle mass a mission consumes, in grams of "Rocket" — the count of launch vehicles times
## what one really weighs.  This is what gets drawn from the origin world's inventory.
static func rocket_mass(mission_idx: int, origin: String, target: String, cost_mult: float) -> float:
	return float(rockets(mission_idx, origin, target, cost_mult)) * MissionData.ROCKET_UNIT_MASS_G

## Energy a launch expends: the vehicle mass it has to accelerate, at real specific launch
## energy, scaled by how badly the departure window is phased.  Launching into a poor alignment
## costs propellant AND grid energy — the same penalty the calendar colours warn about.
static func energy_cost(mission_idx: int, origin: String, target: String,
		angles: Dictionary, offset_days: float, cost_mult: float) -> float:
	return rocket_mass(mission_idx, origin, target, cost_mult) 		* MissionData.LAUNCH_ENERGY_PER_GRAM 		* path_energy_factor(origin, target, angles, offset_days)

## Launch-window quality, 0 (worst phasing) to 1 (ideal Hohmann alignment).  Drives the
## calendar's red-to-green day colouring, and is the inverse of the energy penalty above.
static func window_quality(origin: String, target: String,
		angles: Dictionary, offset_days: float) -> float:
	var f: float = path_energy_factor(origin, target, angles, offset_days)
	if PHASE_ENERGY_WEIGHT <= 0.0:
		return 1.0
	return clampf(1.0 - (f - 1.0) / PHASE_ENERGY_WEIGHT, 0.0, 1.0)

## Propellant a mission burns, in GRAMS — the only thing a launch consumes.  It is derived, not
## authored: take the trajectory's energy requirement and divide by the usable energy a gram of
## the chosen propellant delivers.  Everything that makes a launch harder — Δv difficulty, a
## badly phased departure window — raises that energy, and the propellant mass follows exactly.
static func propellant_mass(mission_idx: int, origin: String, target: String,
		angles: Dictionary, offset_days: float, cost_mult: float, fuel_id: String) -> float:
	var density: float = MissionData.fuel_energy_density(fuel_id)
	if density <= 0.0:
		return 0.0
	return energy_cost(mission_idx, origin, target, angles, offset_days, cost_mult) / density
