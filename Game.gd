extends Node

# ── Timescale ─────────────────────────────────────────────────────────────────
## Real seconds per in-game day at 1×.  Time itself runs at this one rate for the whole run: the
## game never decides the speed for the player.  How fast a run moves is the player's to choose
## from the top bar, and the faster settings are earned by getting there.
## The base clock rate lives on SolarSystem, which owns the clock and the blur threshold that
## is expressed against it.  Kept here as a name so the speed ladder below reads normally.
const TIMESCALE_BASE:  float = SolarSystem.TIMESCALE_BASE
## Below this threshold switch from day-by-day to year-based fast mode.
const FAST_THRESHOLD:  float = 5e-4

## The speed ladder: what each button multiplies the base rate by, and the year the run has to
## reach before it can be pressed.  The rungs keep pace with the eras they have to cross — the
## century after 2026 at 100×, and the hundred million years after that at a billion× — so deep
## time stays crossable in minutes while the opening decades still run day by day.
const SPEED_TIERS: Array = [
	{"mult": 1.0,     "year": 1945,      "label": "1×"},
	{"mult": 2.0,     "year": 1945,      "label": "2×"},
	{"mult": 5.0,     "year": 1960,      "label": "5×"},
	{"mult": 20.0,    "year": 1990,      "label": "20×"},
	{"mult": 100.0,   "year": 2026,      "label": "100×"},
	{"mult": 1.0e3,   "year": 2100,      "label": "1k×"},
	{"mult": 1.0e4,   "year": 2500,      "label": "10k×"},
	{"mult": 1.0e5,   "year": 10000,     "label": "100k×"},
	{"mult": 1.0e7,   "year": 100000,    "label": "10M×"},
	{"mult": 1.0e9,   "year": 10000000,  "label": "1B×"},
	{"mult": 1.0e12,  "year": 1000000000, "label": "1T×"},
]

# ── Planet type lookup ────────────────────────────────────────────────────────
## Maps each planet name to the type string used by BuildingData.allowed_types.
const PLANET_TYPES: Dictionary = {
	"sun":     "star",
	"mercury": "rocky",  "venus":   "rocky",    "earth":   "rocky",   "mars":    "rocky",
	# The main belt: a world of scattered microgravity rubble with no air, weather or ground
	# to speak of.  Its own body type decides what can be built there (BuildingData).
	"asteroid_belt": "belt",
	"jupiter": "gas_giant", "saturn": "gas_giant", "uranus": "gas_giant", "neptune": "gas_giant",
	# The Kuiper belt: the same kind of world past Neptune, rock and ice (kuiper_belt.gd).  Last,
	# as this table is in order outward from the Sun and the launch lists are built from it.
	"kuiper_belt": "belt",
}

## Cosmetic moons (spawned in planet.gd as "<planet>_moon_<n>") are also buildable, rocky
## bodies.  Their display names live in PlanetData.MOON_NAMES.
## Generic anorthositic-regolith crust (grams) so a moon's mines yield the same ores a
## rocky planet does.  Shared by every moon (they have no individual PlanetData entry).
const MOON_COMPOSITION: Dictionary = {
	"crust": {
		"SiO2":  4.5e24, "Al2O3": 2.6e24, "CaO":   1.6e24, "FeO":  1.5e24,
		"MgO":   6.0e23, "TiO2":  3.0e23, "Na2O":  1.0e23, "UO2":  1.0e19, "ThO2": 3.0e19,
		# Four billion years of solar wind, implanted grain by grain into an airless regolith and
		# never blown away: ~10 ppb, which is why the Moon is the place you go for fusion fuel.
		"He3":   1.0e17,
	},
}

# ── Extinction-event thresholds ────────────────────────────────────────────────
## The Sun's end is no longer a date on the calendar: lighten the star and it arrives later.
## These read the star's current state, so a run that never touches Sol gets the same figures it
## always did (7.59 B and 8.21 B).  See star_model.gd and SolarSystem's star section.
## Actual extinction is driven by dynamic engulfment in _check_extinction_events; the two dates
## themselves are methods further down (sun_red_giant_year / sun_nebula_year).

## Orbital semi-major axes (AU) for each planet — used to determine engulfment order.
const PLANET_ORBIT_AU: Dictionary = {
	"mercury": 0.387, "venus":   0.723, "earth":   1.000, "mars":    1.524,
	"asteroid_belt": 2.10,   # the belt's INNER edge: the photosphere takes it from there out

	"jupiter": 5.203, "saturn":  9.537, "uranus": 19.191, "neptune": 30.069,
	"kuiper_belt": 36.0,     # the belt's inner edge (KuiperBelt.INNER_AU), as for the main belt
}
## Physical radius of the present-day Sun in AU (kept with the rest of its physics).
const SUN_RADIUS_BASE_AU: float = StarModel.SUN_RADIUS_BASE_AU

# ── Population model ────────────────────────────────────────────────────────────
# Population follows logistic growth toward a carrying capacity (K) that is set by
# the resources actually available.  Earth's biosphere provides a fixed natural
# capacity; every colonized world adds habitat that must be sustained by energy
# and mineral output (Liebig's law of the minimum — the scarcer one caps it).
# The step is integrated analytically on the game-day clock so it stays exact and
# stable whether a frame covers one day or millions of years.
const POP_GROWTH_PER_YEAR: float = 0.03      # intrinsic logistic growth rate
const EARTH_NATURAL_K:     float = 1.0e10    # people Earth supports unconditionally
const COLONY_HABITAT_K:    float = 5.0e9     # max people one fully-supplied colony houses
const ENERGY_PER_CAPITA:   float = 200.0     # Watts of output per sustained off-world person
const MINERALS_PER_CAPITA: float = 0.5 * Units.MASS_SCALE   # grams/s per sustained off-world person
## ── Food ─────────────────────────────────────────────────────────────────────
## Everything a person eats, by mass.  These are nutritionally interchangeable: a gram of
## beef feeds exactly as well as a gram of wheat, and what separates them is what it cost
## to grow.  A world eats from whatever it happens to be holding, drawn in proportion.
const FOOD_TYPES: Array = ["Wheat", "Rice", "Vegetables", "Fish", "Beef", "Pork", "Chicken", "Algae"]
## Grams eaten per person per game-day — a real 2 kg daily diet, in the same real grams the
## rest of the mass economy uses.  Earth's 2.3 billion therefore eat 4.6e12 g/day, which is
## what the starting agriculture is sized to just barely cover.
const FOOD_PER_CAPITA:     float = 2000.0
## Yearly death rate of the fraction of a population that goes unfed.  A person survives
## roughly seven weeks without food, so a world that is feeding nobody loses its population
## on that timescale rather than instantly — long enough to see a famine coming and act.
const STARVATION_RATE:     float = 7.3
## Food landed with a colony's founders.  Ten years of eating for the seed population: time
## to raise hydroponics before the larder runs out, and not a gram more.
const COLONY_SEED_FOOD:    float = COLONY_SEED_POP * FOOD_PER_CAPITA * 3652.5
const MIN_POPULATION:      float = 1.0e5     # floor short of outright extinction
const COLONY_SEED_POP:     float = 1.0e6     # founding population of a new (or re-settled) colony
const COLONY_FULL_POWER:   float = 2.0e11    # local power (W) that fully supplies a colony's habitat
## Per-world population: world_name → people.  "earth" always present; colonies added on
## arrival, removed when destroyed.  stats["current_population"] mirrors the sum of these.
var world_pop: Dictionary = {"earth": 2_300_000_000.0}
## Climate: accumulated atmospheric CO₂ deterministically lowers Earth's carrying
## capacity (no hidden risk roll — just a shrinking ceiling).  CO2_K_HALF is the CO₂
## mass that halves it; CO₂ also naturally sequesters, so cutting emissions lets the
## climate (and the population ceiling) recover.
const CO2_K_HALF:            float = 2.0e19
const CO2_SEQUESTRATION_DAYS: float = 80_000.0   # carbon-cycle time constant (~150 yr half-life)

## The calendar year: an int, until it passes Years.FLOAT_AT, and a float from there (see Years).
## Untyped for that reason.  Below the threshold it is the int it always was, so nothing a run
## short of the degenerate era does — a save, a roll, a key — has changed.  Every assignment goes
## through Years.held, so a float handed in below the threshold (a console, a test) is the int it
## would have been typed into, and an int that has climbed past it is a float.
var year = 2026:
	set(value):
		year = Years.held(value)
var month: int = 0
var day: int = 0
var time_accum: float = 0.0
## The most real time one fast-mode frame may count, in seconds.  Godot hands _process no more
## than max_physics_steps_per_frame physics ticks of time a frame — 8 at 60 Hz, 0.133 s — so a
## frame slower than that lost the rest: at the half-second frames of a late galaxy every rung ran
## at a quarter of its label.  The cap is there so that a day-by-day clock, whose work grows with
## the time it is given, cannot fall further behind with every slow frame.  A fast-mode frame
## costs the same whether it covers a year or a billion (the spans are closed forms), so there it
## is raised to this; the second is the most a hitch (a load, a dragged window) is allowed to jump.
const FAST_FRAME_MAX_SECONDS: float = 1.0
## The engine's own cap, read at _ready and put back when the clock leaves fast mode.
var _normal_physics_steps: int = 8
var days_per_month: Array[int] = [31,28,31,30,31,30,31,31,30,31,30,31]
var stats := {
	"year": 1945,
	"current_population": 2_300_000_000,
	"ai_autonomy": 0.2,
	"existential_risk": 0.12,
	"colony_count": 0
}
var planet_buildings: Dictionary = {}

## Saves store the roster as COUNTS ("Coal Plant": 2000) rather than two thousand copies of the
## string.  A single-structure catalogue means a developed world holds tens of thousands of
## entries, and writing them out one by one made saves ~20x larger and turned every autosave
## into a multi-second freeze while JSON.stringify chewed through them.
func _buildings_to_counts() -> Dictionary:
	var out: Dictionary = {}
	for planet: String in planet_buildings:
		var tally: Dictionary = {}
		for b in planet_buildings[planet]:
			tally[b] = int(tally.get(b, 0)) + 1
		out[planet] = tally
	return out

## Rebuild the in-memory roster from a save.  Accepts BOTH shapes: the compact counts written
## above, and the old flat list, so existing saves still load.
func _buildings_from_counts(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for planet: String in raw:
		var v = raw[planet]
		var lst: Array = []
		if v is Dictionary:
			for b: String in v:
				for _i in range(SaveSchema.whole(v[b], 0)):   # a count that is not a number: none
					lst.append(b)
		elif v is Array:
			lst = (v as Array).duplicate()
		out[planet] = lst
	return out
## Buildings under construction, per planet: planet → Array of {building, work, progress}.
## Construction advances at the planet's Manufacturing Capacity (work-units/day), so a
## world's industrial power sets how fast it can raise new structures.  Materials are
## paid when a build is queued; the structure appears only when its work is complete.
var build_queue: Dictionary = {}
var current_planet: String = ""
var science_multiplier: float = 1.0   # science produced per compute per second
var policies: Dictionary = {}         # policy_id -> bool or float
var active_launches: Array = []
var _next_launch_id: int = 1
## Craft in the air, by launch id.  Every entry is dropped when its launch arrives or the run
## is replaced, which it was not: the dictionary used to be written and never read, so it
## collected a dead reference per mission for the length of a run.
var _launch_satellites: Dictionary = {}
## The launch whose planned path is drawn across the solar system, or -1.  The player picks it
## by clicking the flight in the launch list.
var _path_launch: int = -1
## Solar Satellites that have arrived at the Sun and joined the Dyson swarm.  The
## swarm renderer (init_planets.gd) reads this to light up one collector each.
var solar_satellites_deployed: int = 0
## The swarm's geometry — a Walker star of rings round the Sun, and how big a panel of each level
## is — is DysonSwarm's (dyson_swarm.gd), which the renderer reads too.  Collectors fill it ring by
## ring, the ecliptic ring last.
## Solar Satellites launched toward the swarm but not yet arrived — so each new launch
## reserves the next free slot for its rocket to fly to.
var _pending_swarm: int = 0
# An inner-lane collector beams back ~100 GW; solar flux falls as 1/r², so each lane
# outward delivers proportionally less — the swarm's power grows with diminishing returns.
const SWARM_SAT_POWER: float = 1.0e11          # watts from ONE innermost-lane collector
## Each thing the player launches, and each panel drawn on the swarm ring, is not one collector
## but a COLLECTOR ARRAY — a shell segment of this many elements, deployed and station-kept as a
## unit.  It has to be: at one collector per launch the finished megastructure came to 47 TW,
## which a few thousand fusion plants would beat.
##
## A full ring is ~9.5e23 W: a quarter of a percent of the Sun, about 1.5 % of the sphere at
## 0.1 AU covered in collector, and — at ~1 kg/m² — roughly 2 % of Mercury disassembled, which
## is the canonical way anyone proposes building one.
##
## That looks wildly over-provisioned against a planet: it is ten billion times what feeding
## Earth under lamps costs.  It is not sized for a planet.  A galaxy of 1.5e11 stars at
## COLONY_HABITAT_K each holds ~7.5e20 people, and feeding THEM under lamps costs ~9e24 W —
## so one home-star swarm covers about a tenth of a settled galaxy's appetite, and the rest has
## to come from swarms around other stars.  That is the scale this number answers to.
const SWARM_COLLECTORS_PER_PANEL: float = 2.0e10

## Total collector slots across all lanes (the swarm cap).
func _swarm_max() -> int:
	return DysonSwarm.max_panels()

## Universe background temperature (K) at the current year — falls as cosmic expansion
## stretches the CMB (T ∝ 1/scale).  A colder sink lets radiators shed heat more easily.
func _universe_temperature() -> float:
	return maxf(CMB_TEMP_2026 / _cosmic_scale(), 1.0e-12)

## Radiating-capacity multiplier from the cold of space: grows slowly as the universe
## cools, so deep-time civilisations can shed far more heat than a 2026 one.
func _thermal_coldness() -> float:
	return maxf(1.0, sqrt(_cosmic_scale()))

## Usable fraction of generated power given the heat it makes and what can be radiated.
## At or under capacity everything is usable; over it, the surplus is curtailed on a
## diminishing curve (never below a floor, so the grid never fully collapses from heat).
func _thermal_efficiency(heat_load: float, capacity: float) -> float:
	if heat_load <= capacity or heat_load <= 0.0:
		return 1.0
	return maxf(THERMAL_EFF_FLOOR, sqrt(capacity / heat_load))

## How much power the beam network can move: the narrower of what can be sent and what can be
## caught.  Building one side alone buys nothing, which is the point -- a beam is an aperture at
## each end, and the missing one is always the binding constraint.
func _link_capacity() -> float:
	return BASE_LINK_W + minf(_bld_beam_send, _bld_beam_recv)

## Accumulate entropy exported to the cold universe: dS = Q / T, where Q is the heat
## actually radiated this slice and T the (falling) universe temperature.  A pure counter.
func _accumulate_entropy(delta_days: float) -> void:
	if delta_days <= 0.0:
		return
	var radiated_w: float = minf(float(_cached_prod.get("energy", 0.0)), _cached_radiator_cap)
	if radiated_w <= 0.0:
		return
	var joules: float = radiated_w * delta_days * DAY_SECONDS
	entropy_exported += joules / _universe_temperature()

## One-shot notices (VOICE: report the numbers, no editorial) when the grid runs hot or the
## labour force can no longer staff built industry.  Each fires once, then re-arms on recovery.
func _check_thermal_labor_alerts() -> void:
	var cap: float = _cached_radiator_cap
	var raw_load: float = _thermal_ratio * cap
	if _thermal_ratio > 1.15:
		if not _heat_alerted:
			_heat_alerted = true
			var usable_pct: int = int(round(_thermal_efficiency(raw_load, cap) * 100.0))
			_announce("Thermal limit",
				"Power draw %s exceeds radiating capacity %s. Usable output curtailed to %d%%." % [
					Units.format_si_verbose(raw_load, "Watts"),
					Units.format_si_verbose(cap, "Watts"), usable_pct],
				"heat_%s" % year)
	elif _thermal_ratio < 1.02:
		_heat_alerted = false

	var staffing: float = _mc_staffing()
	if staffing < 0.6:
		if not _labor_alerted:
			_labor_alerted = true
			_announce("Labour shortfall",
				"Labour force staffs %d%% of built manufacturing capacity. Remainder idle." % \
					int(round(staffing * 100.0)),
				"labor_%s" % year)
	elif staffing > 0.8:
		_labor_alerted = false

## The name of the building that IS a swarm panel, so the two routes to a collector — launch one
## or assemble one in place — land in the same lane and the same cap.  Its BASE name: the tiers
## above it are panels too, and are recognised by the marker below rather than by name.
const SWARM_BUILDING: String = DysonSwarm.BUILDING

## How many swarm panels one standing `building_name` is: its definition's `swarm_panels`
## marker, which every tier of the array carries and nothing else does.
func _swarm_panels_of(building_name: String) -> int:
	return int((_bdef_cache.get(building_name, {}) as Dictionary).get("swarm_panels", 0))

## Swarm panels assembled in solar orbit rather than flown there.  planet_buildings holds one
## entry per structure, repeats and all, so this sums over entries.
##
## By the MARKER, not the name.  It counted entries named exactly "Swarm Collector Array", so an
## array upgraded to II left the swarm — its panel out of the sky and its power off the grid —
## and one standing at II or III had never been in it.
##
## Per KIND, off the roster tally, not per entry.  _swarm_power() reaches this about a dozen times
## a frame (every compute and production read goes through _combine_production), and a full swarm
## is a few thousand entries on the Sun: walking them was 2.5 ms a call and most of a frame.
##
## `active_only` counts the copies the Active slider has switched on.  A standing array holds its
## slot in a lane whether or not it is running, so the lane geometry and the cap count every one;
## only a running one beams power, so _swarm_power counts these.
func _swarm_built(active_only: bool = false) -> int:
	var n: int = 0
	var tally: Dictionary = _planet_tally("sun")
	var act: Dictionary = active_buildings.get("sun", {}) if active_only else {}
	for b: String in tally:
		var k: int = int(tally[b])
		if active_only:
			k = clampi(int(act.get(b, k)), 0, k)
		n += k * _swarm_panels_of(b)
	return n

## Built swarm panels by level: entry 0 is level I, and so on up DysonSwarm.top_level().  A tier's
## level is its definition's, so a retrofit moves an array up a column without changing the total.
func _swarm_built_levels(active_only: bool = false) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(DysonSwarm.top_level())
	var tally: Dictionary = _planet_tally("sun")
	var act: Dictionary = active_buildings.get("sun", {}) if active_only else {}
	for b: String in tally:
		var per: int = _swarm_panels_of(b)
		if per <= 0:
			continue
		var k: int = int(tally[b])
		if active_only:
			k = clampi(int(act.get(b, k)), 0, k)
		var lv: int = clampi(int((_bdef_cache.get(b, {}) as Dictionary).get("level", 1)), 1, out.size())
		out[lv - 1] += k * per
	return out

## Every panel in the swarm by level, entry 0 level I: the launched Solar Satellites are level I.
## Capped at the swarm's size as swarm_panels() is, the smallest given up first.  The renderer draws
## each panel at its level's size (DysonSwarm.side_fraction), and _swarm_power() prices each by its
## area.
func swarm_panel_levels(active_only: bool = false) -> PackedInt32Array:
	var out: PackedInt32Array = _swarm_built_levels(active_only)
	out[0] += solar_satellites_deployed
	var over: int = -_swarm_max()
	for n: int in out:
		over += n
	for lv in range(out.size()):
		if over <= 0:
			break
		var cut: int = mini(over, out[lv])
		out[lv] -= cut
		over -= cut
	return out

## Swarm panels queued for construction but not yet standing.  Counted against the cap so the
## player cannot queue ten thousand arrays into a swarm with room for four.  A retrofit is not
## one: it enlarges an array that is already a panel, so it adds nothing to the count.
func _swarm_queued() -> int:
	var n: int = 0
	for job: Dictionary in (build_queue.get("sun", []) as Array):
		if not job.has("upgrade_from"):
			n += _swarm_panels_of(str(job.get("building", "")))
	return n

## Every panel in the swarm, however it got there: flown out as a Solar Satellite or built in
## place.  One accessor because the lane geometry, the power curve and the cap do not care which
## route a collector took, and splitting them would have the renderer light up one set and the
## grid bill for the other.
func swarm_panels() -> int:
	return mini(solar_satellites_deployed + _swarm_built(), _swarm_max())

## Slots left in the swarm, counting everything already committed to one — standing, in flight,
## and queued for construction.
func swarm_room() -> int:
	return maxi(0, _swarm_max() - swarm_panels() - _pending_swarm - _swarm_queued())

## Total power the swarm beams to the grid.  Collectors fill lane by lane (inner first),
## and flux ∝ 1/r², so each successive lane contributes less than the one inside it.  A panel
## collects by its area: each level is LEVEL_OUTPUT_MULT times the one below, as every other
## structure's tier is, and the biggest panels take the first slots (DysonSwarm.level_of_index).
## The whole yield scales with the Sun's CURRENT luminosity — SWARM_SAT_POWER is calibrated to
## today's 1 L☉, so a swelling red giant (~2700 L☉ at the tip, ~4000 on the AGB) is a colossal
## windfall, and the output collapses again after the helium flash and the final envelope ejection.
##
## Only the panels that are running: flown satellites have no switch, and a built array idled on
## the Active slider stops paying upkeep and stops collecting with it.
func _swarm_power() -> float:
	var total: float = 0.0
	var levels: PackedInt32Array = swarm_panel_levels(true)
	var lane: int = 0
	var room: int = DysonSwarm.PER_PLANE   # slots left in `lane`
	for lv in range(levels.size(), 0, -1):
		var n: int = levels[lv - 1]
		var area: float = DysonSwarm.level_area(lv)
		while n > 0 and lane < DysonSwarm.PLANES:
			var here: int = mini(n, room)
			total += float(here) * area * pow(DysonSwarm.INNER_AU / DysonSwarm.lane_au(lane), 2.0)
			n -= here
			room -= here
			if room <= 0:
				lane += 1
				room = DysonSwarm.PER_PLANE
	return total * SWARM_SAT_POWER * SWARM_COLLECTORS_PER_PANEL \
		* SolarSystem.sun_luminosity_lsun(float(year))
var colonized_planets: Array = []     # planets that have received a completed Colony Ship

## Interstellar colonies and in-flight colony ships (from the star map).
## colonized_stars: [star_name…];  interstellar_missions: [{target, start_year, end_year, speed_c}]
var colonized_stars: Array = []
var interstellar_missions: Array = []
## Founding year of each interstellar colony (star name → year), for its deterministic
## infrastructure growth (see _colony_infra_at).
var _colony_year: Dictionary = {}

## ── Autonomous von Neumann colonisation ──────────────────────────────────────
## A self-replicating colony probe: on arrival it colonises the star (the normal arrival path)
## and, if replication is unlocked, launches fresh probes to nearby uncolonised stars — spreading
## hands-free.  Probes ride in `interstellar_missions` tagged {"vn": true} so they render and
## resolve like colony ships; only the replication + hands-free seeding are extra.
## Von Neumann colonisation is autonomous and prolific, so its individual colony/region events are
## NOT put on the timeline (that flooded it).  Instead we announce only when the grand total of
## settled systems + regions crosses a milestone.  _vn_milestone_idx = how many we've passed.
var _vn_milestone_idx: int = 0
## The first entry is 1, deliberately.  A von Neumann colonisation is otherwise SILENT — the
## whole point of the milestone list is that a swarm settling hundreds of systems must not file
## hundreds of timeline cards — but that left the player who sent the very first probe with no
## confirmation that anything had happened at all, through a transit that can run centuries.  One
## card the first time it works closes the loop; the rest stay quiet.
const VN_MILESTONES: Array = [1, 5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000]
## How many replications the simulation PROCESSES in one year.
##
## Not a limit on how many probes may exist or how many a civilisation may send — there is no
## such limit, and there should not be: a machine that copies itself without bound is the whole
## idea.  This bounds only how much of the queue is worked through per tick; a lineage that does
## not get its turn keeps it and goes next year.  Growth stays exponential, the frame cost does
## not.
##
## There WAS a population cap (VN_MAX_INFLIGHT, twelve probes) and it was the bug: twelve was the
## entire throughput of the swarm however large it grew, so expansion ran at a flat — in fact
## decaying, as flights lengthened — few hundred stars per thousand years instead of compounding,
## and any colony that happened to arrive while those twelve were out launched nothing at all and
## was never revisited.  Three hundred and sixty-nine colonies had never seeded anything after
## fifteen thousand years.
## A TIME budget, in milliseconds of one year-tick, not a count.
##
## What a replication costs swings by more than twenty times with how settled the neighbourhood
## is: under a millisecond for a frontier colony with empty sky around it, fifteen for one deep
## inside the bubble whose search has to look everywhere to conclude there is nowhere to go.  A
## fixed count is therefore either far too slow in the late game or pointlessly small in the
## early one, whereas a time budget spends the same and gets through as many as it can.
const VN_LAUNCH_MS: float = 8.0
## Never fewer than this per tick, however slow they are, so the queue always advances.
const VN_LAUNCH_MIN: int = 2
## There is no cap on colonies.  Every star a probe reaches inside the detailed radius becomes a
## world the simulation runs individually, however many that ends up being — the frontier is the
## point of the game and it does not stop because a counter said so.
##
## What made a cap necessary was a quadratic: every world asked "is this star ours?" by scanning
## an Array of every world, so the population step grew with the square of the roster.  Answered
## from a set (see _col_star_set) the cost is linear and small, and the step runs once a frame
## rather than once a simulated year.
const VN_REPLICATE_COUNT: int  = 2           # probes launched per successful arrival
## Furthest a probe will be sent to an individual STAR.
##
## Without one, target choice was greedy and unbounded: a colony took its own nearest unclaimed
## star at any range and marked it en route, locking out a colony that was genuinely closer and
## had simply not been reached in the queue yet.  Measured over six thousand colonies, 29% of
## probes in flight had been sent from substantially further than a colony that was already
## nearer, and the mean flight ran a third longer than it needed to.
##
## CLUSTERS are exempt (see _finish_targets).  A cluster is what a probe reaches when individual
## stars have run out — it is a destination of last resort by design, and capping the hop to one
## would strand the swarm at the edge of the resolved sky with nowhere legal to go.
var vn_hop_limit_ly: float = VN_HOP_LIMIT_LY
## The shipped cap.  A var above rather than a bare const so the comparison harness can sweep it.
const VN_HOP_LIMIT_LY: float = 250.0

## What the player is told when a craft fails to arrive, which is nothing about why.
##
## There is no telemetry to receive: the craft was crossing at a sizeable fraction of c, so it
## was arriving very nearly with its own light, and whatever happened happened in a moment with
## nobody left to report it. The expected arrival passes and the sky stays quiet — that is the
## whole observation, and the report says exactly that and stops (VOICE.md).
func _announce_flight_lost(target: String, probe: bool) -> void:
	if target == "":
		return
	_announce("No arrival at %s" % target,
		"%s is overdue at %s. No signal. The interstellar medium is not empty at these speeds." % [
			"The probe" if probe else "The colony ship", target],
		"flight_lost_%s_%s" % [target, year])


## Whether a craft crossing `dist_ly` at `gamma` arrives.
##
## The hazard model itself lives in StarMapPanel beside plan_flight, because the launch dialog
## has to quote the risk before the player commits — see StarMapPanel.loss_chance.
##
## Rolled ONCE, at launch, and recorded on the mission. Two reasons, and they are not
## interchangeable: the outcome has to survive a save, and a per-tick roll would turn a long
## flight from a risk into a certainty.
##
## The player is told nothing now. The craft is drawn on its projected course for the whole
## crossing, because that is what is believed — the same rule the lagged colony reports follow —
## and the silence at the far end is the only evidence there ever is.
##
## `craft` names the kind of flight ("colony", "vn", "probe") and goes into the roll's tag.  A
## colony ship and a recon probe can leave for one star in one year, and with the same draw a
## lost probe meant the colony ship beside it was lost too.  The kind is enough to tell them
## apart: a star never has two flights of one kind in the air at once (each launch refuses a
## second), and the answer is stored on the mission, so a reload never asks again.
func _flight_survives(dist_ly: float, gamma: float, target: String, launch_year,
		craft: String = "colony") -> bool:
	return _roll("flight_loss_" + craft, launch_year, target.hash()) \
		>= StarMapPanel.loss_chance(dist_ly, gamma)

## How far a colony surveys its OWN neighbourhood before sending the next generation.
## A probe that has landed is THERE: it can see the stars around it, which is the whole premise
## of an autonomous swarm.  Sized to hold a few hundred sampled stars at the modelled density,
## so a hop is always available without generating chunks the swarm will never look at.
const VN_SURVEY_LY: float = 150.0
## How many established lineages are revisited per year by _vn_resume.  Small: the in-flight cap
## is the real throttle, and this only decides how quickly a stalled frontier notices it can move
## again.  Three a year clears a hundred lineages in a human lifetime.
const VN_RESUME_PER_YEAR: int  = 3
const VN_RESUME_INTERVAL: float = 25.0      # game-years between resume passes
const VN_GAMMA:          float = 4.0         # cruise Lorentz factor for auto-probes (~0.97c)
const VN_ACCEL:          float = 1.0         # m/s² acceleration for the flight plan
const VN_MASS_FRAC:      float = 0.05        # probes are light — a fraction of a colony ship's energy

## ── Statistical galaxy regions (frontier aggregation) ────────────────────────
## Colonies within DETAILED_RADIUS_LY of Sol are simulated individually (world_pop, the detailed
## path).  Beyond it, colonisation is aggregated into REGION cells — each cell holds a colonised
## count and a total population that grow by cheap closed-form steps and diffuse to neighbours, so
## the galaxy can fill hands-free without a per-colony cost explosion.  _regions: cell id → record.
var _regions: Dictionary = {}
var _region_last_year: float = 2026.0
## The year the seeded clusters were last advanced (see _settle_clusters).
var _cluster_last_year: float = 2026.0
const DETAILED_RADIUS_LY:   float = 2500.0   # inside this radius = individual colonies; outside = regions
const HEX_HEIGHT_LY:        float = 6000.0   # prism height (ly): one tile spans the galaxy's full thickness
## Hex circumradius.  Sized so BOTH landmarks land on tile centres: the lattice is anchored on
## the galactic centre (tile "0,0"), and Sol lies SOL_GC_LY away along the +x galactic axis where
## centres fall every 3*HEX_SIZE — so 26 000 / (3 x 4) puts Sol exactly on tile "-8,4".
## 2166.67 rather than a round 2000 is the closest such size; tiles are ~4333 ly corner-to-corner
## and 3753 ly flat-to-flat.
const HEX_SIZE:             float = 2166.666667
const HEX_SQRT3:            float = 1.7320508
const HEX_AREA_LY2:         float = 1.5 * HEX_SQRT3 * HEX_SIZE * HEX_SIZE   # flat-top hex face area (ly²)
## Hex neighbours: the 6 flat-top in-plane hex directions (q,r).  A tile is a single tall prism —
## no vertical stacking — so there are no layer neighbours.
const HEX_DIRS: Array = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]
const REGION_STARS_PER_CELL: float = 2.0e6   # colonisable stars in a full-density cell (real-galaxy scale)
const REGION_SATURATE_RATE: float = 4.0e-6   # per-year rate a region colonises its own remaining stars
const REGION_SPREAD_RATE:   float = 2.5e-5   # per-year chance (× colonised fraction) a region seeds a neighbour
## How many hex rings out from the GALACTIC CENTRE the grid covers.  Hexes are 3 753 ly
## centre-to-centre and the disk runs to DISK_MAX_LY = 60 000 ly, so 16 rings reach the rim and
## 17 takes it with one to spare.  Measuring from the centre rather than from Sol covers the
## whole disk in ~900 cells instead of the ~2 100 an off-centre origin needed.
const REGION_GRID_RADIUS:   int   = 17
var _region_grid_cache: Array = []           # cached [{id, center, density}] of non-void cells near Sol
var _gal_basis: Array = []                   # cached galactic basis [gx, gy, gz] (equatorial frame)

## Galactic basis (cached), so the hex tiling lies flat in the galactic plane.
func _gal_axes() -> Array:
	if _gal_basis.is_empty():
		_gal_basis = StarMapPanel.galactic_basis()
	return _gal_basis
## In-flight weapon strikes on star systems: [{target, kind:"laser"|"berserker",
## start_year, end_year}].  Laser pulses cross at light speed; berserkers crawl sub-light.
var interstellar_attacks: Array = []
## Alien presence at stars: star_name → its government's temperament, one of
## Polities.TEMPERAMENTS — "aggressive", "guarded", "neutral" or "peaceful".  How that government
## regards US is its other trait, the polity's "attitude" (_attitude_of).
## Seeded per game.  Hidden from the player until its signature is detected — see below.
var star_factions: Dictionary = {}
## The polity holding each inhabited star: star_name → faction id.  star_factions above keeps
## the temperament per star, because arming and conquest read it in hot loops; this is the
## identity layer on top of it (see polities.gd), and where the attitude is read from.
var star_polity: Dictionary = {}
## Registries for what those ids mean, filled as systems are seeded: id → the dict polities.gd
## produced.  Saved, so a run's neighbours keep their names even if the generator ever changes.
var _factions: Dictionary = {}
var _races: Dictionary = {}

## Which alien systems' alignments the player has discovered (via colony contact).  A
## detected-but-unvisited system shows "unknown" (yellow); contact reveals red/blue.
var _known_alignments: Dictionary = {}
## Year each alien system began emitting (its signature epoch).  A civilisation is only
## detectable once its light has crossed the distance to Sol: year ≥ _alien_since + dist_ly.
var _alien_since: Dictionary = {}
## Alien systems whose signature the player's telescopes have picked up.  EMPTY at game
## start — every alien civilisation is hidden until detected.  Only these appear on the map.
var _detected_aliens: Dictionary = {}
## Last year _process_aliens ran, so detection/expansion can batch across fast-forwarded time.
var _alien_last_year: float = 2026.0
## Consumable munitions each armed system has spent: star → {"missiles": n, "berserkers": n}.
## Subtracted from the age-derived stockpile in _alien_infra_at, so a hostile that empties its
## magazine goes quiet until it manufactures more (its production still ticks up with age).
var _alien_fired: Dictionary = {}
## Detection & expansion tuning.
const ALIEN_DETECT_BASE:  float = 2.0e-3   # per-year detect chance at 1 ly with base optics
## How much each communication relay widens the network's ear.  A dozen relays roughly doubles
## what the civilisation can resolve — the payoff for a mission that claims nothing.
const RELAY_DETECT_GAIN:  float = 0.08
const ALIEN_SPREAD_RATE:  float = 3.0e-4   # per-year chance each alien system founds another
## Systems one government can hold before its far colonies stop taking orders.  Past this a new
## colony founds a BREAKAWAY state of the same species instead of joining its parent — the same
## thing the player's own colonies do at their split threshold.
const POLITY_SPLIT_SYSTEMS: int = 40
## Most colonisations resolved in one call.  A deep-time slice can ask for tens of thousands at
## once; past this they simply do not all happen, which is preferable to a multi-second freeze
## while the galaxy fills in a single tick.
const ALIEN_SPREAD_PER_CALL: int = 200
## Per-year chance each aggressive alien system tries to take a neighbouring system from another
## government.  Rarer than colonising an empty star: an inhabited system fights back.
const ALIEN_WAR_RATE: float = 1.2e-4
## Conquests resolved in one call, for the same reason colonisations are capped.
const ALIEN_WAR_PER_CALL: int = 60
## How far a raid reaches.  A government cannot project force across the galaxy; beyond this the
## light-lag makes the attempt meaningless.
const ALIEN_WAR_REACH_LY: float = 400.0
## Years of a conquered system's development undone by the taking of it.
const ALIEN_CONQUEST_SETBACK_YEARS: float = 50_000.0
## What has to be researched before warships can be built and sent: a crewed fleet that arrives
## and stays is a mission, not a projectile.
const ATTACK_FLEET_RESEARCH: String = "post_relativistic_mission_design"
## Candidate systems examined when choosing where a colony goes.  The nearest of a random sample
## rather than the nearest of all: with thousands of alien systems and thousands of targets, the
## exhaustive search was minutes of scanning per century of game time.
const ALIEN_SPREAD_SAMPLE: int = 32
const TELESCOPE_BASE_POWER: float = 1.0    # naked-eye/base astronomy every civilisation has

## Hostile aggression: systems hostile to us fling relativistic kinetic missiles (RKKVs) at
## human worlds.  Rare per-system, cruising near light-speed, they arrive with only their
## light-travel time as warning and gut whatever they hit — the pressure that makes spreading
## across many systems worthwhile.  incoming_attacks: [{source, target, start_year, end_year}].
var incoming_attacks: Array = []
## Membership mirror of colonized_stars.  The list is the record — it is what saves, what the map
## iterates, what the player sees a count of — but "is this star ours?" is asked once per
## inhabited world per simulated year, and answering it by scanning an Array made the whole
## population step quadratic in the number of colonies.  Every mutation of the list updates this
## in the same breath; see _colonize_star / _uncolonize_star.
var _col_star_set: Dictionary = {}
## Cached PoliticsData.pop_capacity_mult(policies); negative means "work it out again".
var _pop_cap_mult_cache: float = -1.0
var _rkkv_notice_year: float = -1.0e18        # last year an "inbound" launch notice fired
var _deterrent_active: bool = false           # are hostiles currently deterred by the player's berserkers?
## Standing rule for answering contact — see doctrine.gd.  A doctrine is read from across
## light-years: it scales how often hostiles pick this civilisation as a target, and it decides
## whether an attack is answered at all.
## The run's galaxy seed.  Every cluster position, every Voronoi territory and every star in
## Sol's cell is generated from it, so it has to survive a save — reload with a different seed
## and the mission you had in flight would be aimed at a cluster that is somewhere else.
var galaxy_seed: int = 0
## Multipliers chosen on the setup screen.  Held as run state (and saved) rather than read from
## GameSession each time, so a loaded game keeps the settings it was started with.
var setup_hostility: float = 1.0
var setup_climate:   float = 1.0
## The "Neighbours" choice: civilisations within reach, and how many of them are hostile.  Run
## state for the same reason.  Read live from GameSession, an "Alone" run reloaded after the app
## had restarted came back with the Standard sky — clusters filling with aliens and half of every
## new polity armed.  The defaults are Standard's figures.
var setup_neighbours_total:   int = 6
var setup_neighbours_hostile: int = 3

var contact_doctrine: String = DoctrineData.DEFAULT_ID
## How many of each weapon are sent at a system unless the player says otherwise, by crafted item:
## "Missile", "Berserker" and "Warship".  Set from the star map's launch dialog, and used for EVERY use of
## that weapon — the dialog starts from it, and the contact doctrine's answers and first strikes
## send exactly it.  Saved.
var weapon_defaults: Dictionary = {"Missile": 1, "Berserker": 1, "Warship": 1}
const WEAPON_DEFAULT_MAX: int = 1000000
## Systems that have struck the player and not yet been answered — the memory Tit for Tat and
## Grim Trigger both need.  star → attacks still owed a reply.
var _grudges: Dictionary = {}
## ── Third-party punishment ──
## An aggression against the alliance — a weapon fired at a human world by a system that was not
## answering one of ours, or an allied system taken by force — is punished by our allies, who
## strike the system responsible until a strike gets through.  See _record_aggression.
##
## Offender star → {"year": of the act, "act": what it did, "acts": how many since, "attempts":
## strikes launched at it so far, "next": the year the alliance can next fire — after a strike is
## stopped, the year word of that reaches the ally that sent it}.  Saved.
var _punish_owed: Dictionary = {}
## The alliance's strikes in flight: [{by: the allied star that fired, target, start_year,
## end_year}].  Kept apart from interstellar_attacks, which are ours: theirs can be stopped by the
## target's lasers, and land as the alliance's, not as an order of ours.  Saved.
var allied_strikes: Array = []
## Who struck first between us and each government: polity id (the star, for one without) →
## "us" | "them".  Set once, by the first weapon or declaration of war either way.  A government
## we struck first is answering us when it fires, and an answer is not an aggression.  Saved.
var _first_hostile: Dictionary = {}
## Stars carrying a communication relay built by a probe.  Every relay is another aperture
## listening from somewhere that is not here, so the network resolves faint signatures the
## home telescopes never would (see _telescope_power).
var comm_relays: Dictionary = {}
## How much of each open cluster humanity has settled: cluster name → 0..1.  A cluster holds
## hundreds to thousands of stars, so one probe does not take it — each arrival claims a share
## and the rest is left for the next, which is what makes a cluster a campaign rather than a
## single destination.
var cluster_colonized: Dictionary = {}
## Per-tile settled fraction from detailed colonies and clusters, cached per game-year because
## the galaxy maps read it every frame and on every mouse move.
var _tile_presence: Dictionary = {}
var _tile_presence_year = -1
## How fast a seeded cluster settles itself, per year.  One probe is the whole requirement: it
## lands, the cluster starts at nothing, and the foothold spreads from there without being sent
## anything else.  The rate is REGION_SATURATE_RATE, the same law the statistical regions fill
## by, so a cluster and a region of the galaxy settle at the same pace (~250 000 years) rather
## than by two different rules.
const CLUSTER_SATURATE_RATE: float = REGION_SATURATE_RATE
## Orders each in-flight or arrived probe lineage is operating under: star → {mission, doctrine}.
var _vn_orders: Dictionary = {}
## Stars and clusters hosting a self-replicating lineage — every place a probe arrived and did
## its job, so every place that can build the next generation.  Kept apart from _vn_orders, which
## also records arrivals that founded nothing (a coloniser that found the system already
## inhabited), and saved, because without it a reloaded game would have a frontier that never
## moved again.
var _vn_seeds: Dictionary = {}
## Stars that stopped being somebody else's — destroyed by our weapons — and are now worth
## colonising.  Drained a couple at a time by _vn_wake_near_freed.
var _vn_freed: Array[String] = []
## How many freed systems are matched to a colony per tick.  Each costs a scan of our holdings,
## so it is deliberately small; freed systems are rare and none of them is in a hurry.
const VN_WAKE_PER_TICK: int = 2

## Lineages that want to send the next generation and have not been worked through yet.  A
## queue, not a refusal: everything in it launches, just not necessarily this year.
var _vn_pending: Array[String] = []
## How far into _vn_pending has been worked through.  See _vn_work_queue.
var _vn_head: int = 0
## Round-robin cursor over _vn_seeds, so revisiting lineages costs the same however many there are.
var _vn_resume_idx: int = 0
## Game year the last resume pass ran, so the scan is spaced out rather than run every tick.
var _vn_resume_year: float = -1.0e18
const ALIEN_AGGRESSION_RATE: float = 9.0e-5   # per hostile system per year, chance to launch
const DETERRENCE_MULT:      float = 0.12      # aggression multiplier at one berserker (deterrence strength 1)
const DETERRENCE_STACK:     float = 0.82      # each extra unit of arsenal multiplies the aggression further
const DETERRENCE_FLOOR:     float = 0.02      # strongest possible deterrence — never fully stops attacks
const MISSILE_DETER_WEIGHT: float = 0.25      # a stockpiled missile deters a quarter as much as a berserker
const RKKV_BETA:            float = 0.95      # relativistic missile cruise speed (fraction of c)
## Third-party punishment.  A punitive strike is one missile, and the target's lasers get a shot at
## it the way our Orbital Lasers get one at an incoming missile: a system with this many lasers
## stops half of them, more stop more (_allied_intercept_chance).
const PUNISH_DEFENCE_HALF:  float = 4.0
## At most this many allied strikes in flight, and this many accounts acted on per pass — the same
## bounds every other flight list keeps, so a war-torn late game cannot grow them without limit.
const PUNISH_MAX_INFLIGHT:  int   = 24
const PUNISH_PER_CALL:      int   = 32
const RKKV_HOME_SURVIVAL:   float = 0.10      # fraction of population that survives a Sol strike
## Anti-flood caps: bound the concurrent missiles (keeps the array + per-tick work small),
## the number of systems whose count feeds the launch rate (late-game spread fills the map),
## and how often a launch is announced (impacts are always reported, but coalesced per tick).
const RKKV_MAX_INFLIGHT:    int   = 6
const RKKV_ATTACKER_CAP:    float = 4.0
const RKKV_LAUNCH_NOTICE_GAP: float = 150.0   # min game-years between "inbound" notices

## ── Alien infrastructure (deterministic from a system's age) ─────────────────────
## Rather than storing/ticking per-system economies, each civilisation's build-out is a pure
## function of how long it has existed.  The player observes the LIGHT-DELAYED state (what it
## looked like `distance` years ago), resolved in detail only as far as telescopes allow.
const ALIEN_DYSON_YEARS:   float = 2.0e6   # years for a civilisation to complete a Dyson swarm
const ALIEN_TELESCOPE_YEARS: float = 6.0e4 # years per orbital telescope it fields
const ALIEN_LASER_YEARS:   float = 9.0e4   # years per orbital laser (Polities.fields_lasers)
const ALIEN_MISSILE_YEARS:   float = 4.0e4 # years per relativistic missile stockpiled (Polities.fields_arsenal)
const ALIEN_BERSERKER_YEARS: float = 1.5e5 # years per berserker seed stockpiled (Polities.fields_arsenal)
const INFRA_DETAIL_REACH:  float = 3.0     # telescope-power ÷ (this × ly) → 0..1 resolution

## Player interstellar colonies develop infrastructure over time the same deterministic way alien
## colonies do — a Dyson swarm, orbital telescopes, and defensive lasers, all functions of how
## long the colony has stood.  A touch faster than the aliens (it's the player's own tech).
const COLONY_DYSON_YEARS:        float = 1.5e6   # years to complete a colony Dyson swarm
const COLONY_TELESCOPE_YEARS:    float = 5.0e4   # years per orbital telescope a colony fields
const COLONY_LASER_YEARS:        float = 1.0e5   # years per defensive orbital laser
const COLONY_TELESCOPE_REACH_LY: float = 1500.0  # observation-range reach added per colony telescope
var _infra_probed: Dictionary = {}         # star → true: a probe returned full, current intel

## ── Diplomacy ───────────────────────────────────────────────────────────────────
## Messages crawl at light speed and the reply crawls back, so a round trip is 2×distance
## years.  outgoing_messages: [{target, kind, start_year, end_year}].  _diplo_status: star →
## "contact" | "allied" | "trading" | "war".
var outgoing_messages: Array = []
## The trade proposal window (trade_panel.gd), built in _ready.
var _trade_panel: TradePanel = null
var _diplo_status: Dictionary = {}
const MSG_ALLY_ENERGY:  float = 5.0e7      # a trade/alliance overture costs a transmitter burst
## A message kind as a government's record names it.
const MESSAGE_NAMES: Dictionary = {
	"contact": "Contact signal", "ally": "Alliance overture",
	"trade": "Trade overture", "war": "Declaration of war",
}
## Energy to carry one gram one light-year, in the reserve's own units.
##
## A message is cheap and MASS IS NOT, and keeping that distinction is the whole difference
## between a trade route and teleportation. An in-system launch costs
## MissionData.LAUNCH_ENERGY_PER_GRAM to climb out of a gravity well; an interstellar consignment
## has to be accelerated to a usable fraction of c and stopped again at the far end, which is
## kinetic energy of order (gamma - 1)c² per gram — ten orders of magnitude more, and it does not
## care how far it then coasts.
##
## Stated per light-year anyway, at the cruise a consignment is flown at, so the figure in the
## panel grows with the distance the way a player expects a freight charge to. The consequence
## is the interesting part: bulk material trade between stars is unaffordable on a planetary
## grid and becomes ordinary once a Dyson swarm is running, which is exactly when a civilisation
## could really do it.
const CONSIGNMENT_ENERGY_PER_GRAM_LY: float = 6.0e9
## Fraction of c a consignment is flown at. Slower than a probe: it is carrying cargo, and the
## energy goes as the square of it.
const CONSIGNMENT_BETA: float = 0.12
## Lightweight recon probes to other stars (cheaper than a colony ship); on arrival they
## resolve that system's full current intel.  probe_missions: [{target, start_year, end_year}].
var probe_missions: Array = []
const PROBE_ENERGY_PER_LY: float = 4.0e6   # probe launch cost scales with distance

## Berserker seed launch cost (energy) and cruise speed (fraction of c).
const BERSERKER_ENERGY: float = 5.0e6
const BERSERKER_BETA: float = 0.3
## Year each populated world's clock started — Earth at game start, each colony when
## settled.  Used for the evolutionary divergence timer.
var _colonized_year: Dictionary = {}
## Per-world random threshold (500 000 – 1 000 000 years) before its population
## diverges into a distinct planetary lineage in the evolution tree.
var _split_thresholds: Dictionary = {}
## world → the world it was settled from (its colony ship's origin).  Determines
## which population a lineage descends from.  Earth has no parent.
var _colony_parent: Dictionary = {}
## world → parent world ("" = baseline), recorded when the world diverges.  Doubles
## as the set of worlds that have already diverged; insertion order = lineage order,
## which the save/load path replays to rebuild the tree.
var _variant_parent: Dictionary = {}

# ── Founding stock ────────────────────────────────────────────────────────────
## world → the stock its population descends from (see StockData).  Every world that holds
## people has one, Earth included; a world without a record is baseline, which is what every
## save written before stocks existed describes.
##
## Tracked for INTERSTELLAR colonies as well as in-system ones, which is more than the evolution
## tree covers — _colonized_year is only written for worlds in the solar system, so the tree's
## node-per-world display stays the ten bodies it can draw while the mechanical layer follows the
## swarm out to every star it reaches.  Thirty thousand nodes would not be a tree.
var _world_stock: Dictionary = {}
## The stock the next colony ship carries: how many go, and what they were selected for.  A
## civilisation-wide standing order rather than a per-launch prompt, because by the late game the
## von Neumann swarm founds tens of thousands of colonies and the player curates none of them.
var colony_stock: Dictionary = {}
## Population-weighted sums over every inhabited world, refreshed by _update_population on the
## day clock and read O(1) by _combine_production and _life_expectancy.
##
## They exist because thinking and living are now properties of a POPULATION rather than of the
## civilisation: human compute is the sum over worlds of pop x that world's stock, not one
## headcount times one figure.  Summing that per frame would walk thousands of worlds in the
## function whose whole job is to be O(1); _update_population already walks them once a tick.
var _pop_weighted_compute: float = 0.0
var _pop_weighted_life: float = 1.0

# ── The population pass is sliced ─────────────────────────────────────────────
## At 1x the clock advances four simulated days a second, and growing every world on every one
## of them is most of a late game's frame budget: fifteen thousand worlds at about three
## microseconds each is forty-odd milliseconds a day, four times a second.
##
## So a world is grown once per CYCLE rather than once per day, with the whole cycle's span at
## once. Logistic growth in closed form composes exactly — k/(1 + (k/p - 1)e^-rt) over 8t is
## what eight steps of t give — so this is the same answer, not an approximation of it, for the
## interstellar colonies whose capacity is a constant. In-system worlds have capacities that
## move as things are built on them, so they are grown every tick as before; there are ten of
## them and they cost nothing.
const POP_SLICES: int = 8
var _pop_slice: int = 0
## The weighted sums are accumulated ACROSS the cycle — each world contributes once, on the tick
## it is visited — and published when the cycle closes. That is why there is no running total to
## drift and no resync: a cycle's figures are a complete pass, just spread over eight ticks.
var _pop_part_head: float = 0.0
var _pop_part_compute: float = 0.0
var _pop_part_life: float = 0.0
## The same weighted compute sum, restricted to the SOLAR SYSTEM.
##
## What the top bar reports has to be the civilisation you can actually act with. A colony four
## hundred light-years out thinks for itself — every answer it could give is four hundred years
## old on arrival, which is the same light-lag that makes it ungovernable and eventually makes it
## somebody else's. Counting its minds in the figure that drives research said the opposite.
##
## Matter, Energy and Heat never had this problem: they are summed off `planet_buildings`, and an
## interstellar colony has no entry there — its infrastructure is the abstracted model in
## `_colony_infra_at`, and what it mines goes into its OWN stores for trade (see
## `_advance_colony_economy`). Compute was the one civilisation-wide figure still reaching across
## the galaxy, and it dominated: forty colonies multiplied it by 139.
##
## Free to keep, because the pass already visits every world and already knows which kind it is.
var _pop_part_compute_sol: float = 0.0
var _pop_weighted_compute_sol: float = 0.0

# ── Lineage archive and transfers ─────────────────────────────────────────────
## Life histories the civilisation HOLDS the genetic data for, as a set of strategy ids.
##
## Not what any world is — what is known well enough to aim a population at. A lineage that
## spent two million years being selected into something has an answer; once it has been sent
## home, founding a colony that way no longer costs the variation that selecting blind does,
## and an existing world can be directed toward it eight times faster than finding it again.
var lineage_archive: Dictionary = {}
## The three r/K life histories engineered traits replaced. Named here only so that loading an
## old save can drop them from the archive — they are not traits and have no equivalent.
const LEGACY_LIFE_HISTORIES: Array[String] = ["fecund", "balanced", "enduring"]
## Sequences a colony has been reported as writing, so the news is told once rather than once
## per colony. Deliberately NOT saved: it costs at most one repeated card per sequence after a
## load, against a save field that would have to be kept in step with the archive for ever.
var _trait_news: Dictionary = {}
## Requests out to a colony for its lineage data, and the data coming back.
## [{world, strategy, start_year, end_year}]. Light-delayed like every other message.
var lineage_transfers: Array = []
# ── Colony economies ──────────────────────────────────────────────────────────
## What an interstellar colony can dig out of its own system, per person per year, once it is
## fully built up. A colony is a civilisation in its own right — it mines, refines and stockpiles
## without being told to, because nobody at home could tell it anything inside a century.
const COLONY_YIELD_PER_CAPITA: float = 4.0e4      # grams/person/year at full maturity

## The raw materials a colony can export. Which THREE of them a given system yields is rolled
## from its own name, so every colony has a character and the galaxy is worth shopping around
## in — the systems are not modelled in enough detail to derive a real composition, and
## inventing one per star would be a worse lie than an honest roll.
const COLONY_EXPORTS: Array[String] = [
	"Fe", "Ni", "SiO2", "Al2O3", "TiO2", "MgO", "CaO", "H2O", "UO2", "ThO2", "He3", "NaCl",
]
const COLONY_EXPORT_KINDS: int = 3
## Round-robin cursor over the colony economies, like the lineage pass.
var _econ_cursor: int = 0
const ECON_PER_TICK: int = 48

## Round-robin cursor over _world_stock for the adaptation pass.
var _adapt_cursor: int = 0
## Worlds given a year of selection per pass. Deep time is not in a hurry and the roster runs to
## tens of thousands, so this is a slice rather than a sweep — the same shape as _vn_resume.
const ADAPT_PER_TICK: int = 64

var _cached_storage_caps: Dictionary = {"minerals": 100_000.0, "energy": 100_000.0}

## True once an extinction event fires — blocks further game logic.
var game_over: bool = false
## Set to true (by future interstellar mission logic) to survive the red-giant event.
var has_left_solar_system: bool = false
## What the core mixing arrays actually drew last tick, in watts.
var _husbandry_rate_w: float = 0.0

## What the star lifters actually drew last tick, in watts.  They spend from the reserve rather
## than from generation — a lifter can run off banked energy — so the HUD nets this off the
## generation rate itself, or the reserve would be seen falling with nothing to explain it.
var _star_lift_rate_w: float = 0.0

## What the Planetary Disassemblers actually drew last tick, in watts, for the same reason.
var _disasm_rate_w: float = 0.0

## The speed the player has chosen: an index into SPEED_TIERS and the multiplier it gives.
var _speed_tier: int = 0
var _user_speed_mult: float = 1.0
## The top-bar speed buttons, one per tier, and how many tiers were unlocked when they were last
## refreshed (so a newly earned one is noticed and announced exactly once).
var _speed_buttons: Array = []
var _speed_tiers_unlocked: int = 0
## Last year we pushed a stats snapshot (used to throttle in fast mode).
var _last_snapshot_year = 2026
## Cumulative number of humans ever born (Population Reference Bureau-style estimate)
## shown on the game-over screen.  Seeded with the ~85 billion who had already lived
## by 1945, then grows with births each tick.
const PEOPLE_EVER_LIVED_1945: float = 8.5e10
var _people_ever_lived: float = PEOPLE_EVER_LIVED_1945

## Life expectancy (years).  A 1945 baseline raised by medical research and lowered by
## pollution from a CO2-emitting power grid.  It governs population turnover — births
## per year ≈ population ÷ life expectancy — so a longer life expectancy means fewer
## new people are born, slowing the growth of the "people ever lived" total.
const BASE_LIFE_EXPECTANCY: float = 52.0
const MIN_LIFE_EXPECTANCY:  float = 20.0
const POLLUTION_LE_PENALTY: float = 6.0   # years lost when the grid is fully CO2-emitting
## Medical-lane research nodes → years of life expectancy each adds when unlocked.
const MEDICAL_RESEARCH: Dictionary = {
	"modern_medicine":                  22.0,   # antibiotics, vaccines, sanitation
	"advanced_biomedical_engineering":   8.0,
	"medical_informatics":               5.0,
	"bioinformatics":                    5.0,
	"genome_engineering":               12.0,   # gene therapy
	"synthetic_biology":                10.0,
	"human_adaptation_systems":         15.0,
	"longevity_engineering":            60.0,   # explicit life-extension
	"synthetic_biosphere_engineering":   8.0,
	"post_biological_transition":     5000.0,   # uploaded minds: effective immortality
}
## Accumulated real seconds since the last autosave.
var _autosave_accum: float = 0.0

## Panel-refresh throttle: the planet-info/build panels refresh at this cadence instead of
## every frame, and build-roster changes coalesce into one rebuild per tick (see _process).
const UI_REFRESH_SEC: float = 0.25
var _ui_refresh_accum: float = 0.0
## The politics page's Factions tab refreshes on its own, slower clocks.  The selected
## government's detail is cheap and refreshes every FACTION_REFRESH_SEC.  The list walks every
## detected system — thousands, late in a run, and tens of milliseconds — while what it shows (who
## is known, how many systems, how far) changes slowly, so it refreshes every
## FACTION_LIST_REFRESH_SEC, and at once whenever the tab comes into view.
const FACTION_REFRESH_SEC: float = 1.0
const FACTION_LIST_REFRESH_SEC: float = 5.0
var _faction_refresh_accum: float = 0.0
var _faction_list_age: float = 0.0
## The star map's own accumulator. Separate from _ui_refresh_accum so the two do not have to
## land on the same frame — a full star-map rebuild and a BuildPanel rebuild in one frame is the
## spike both throttles exist to avoid.
var _star_map_accum: float = 0.0
var _build_ui_dirty: bool = false

# ── Game events ───────────────────────────────────────────────────────────────
## Queue of event dicts waiting to be shown as notifications.
var _pending_event_notifications: Array = []

## ── Asteroid impacts ──────────────────────────────────────────────────────────
## Major impacts are scheduled (not rolled per frame): each strike sets the game
## year of the next, so deep fast-forward can't spam them.  A real-time cooldown
## further caps how often one can fire while skipping eons.
## Game-years between major impacts.  Widened fourfold: at the old spacing a run that reached the
## far future spent it being flattened every few tens of thousands of years, and a catastrophe
## that arrives on a schedule stops reading as a catastrophe.
const IMPACT_GAP_MIN: int = 60_000
const IMPACT_GAP_MAX: int = 400_000
const IMPACT_REAL_COOLDOWN_MS: int = 5_000   # never more than one per 5 real seconds
## Share of major impactors that are comets rather than asteroids.  The rest are asteroids
## Jupiter's resonances shake out of the main belt, whose supply is the belt itself, so mining it
## out makes them rarer down to this.
const IMPACT_COMET_SHARE: float = 0.1
## The part of the comets' share that is short-period comets, fed in from the Kuiper belt as
## Neptune perturbs its bodies inward; mining that belt makes them rarer in turn.  The rest are
## long-period comets from the Oort cloud, which nothing here reaches.
const IMPACT_KUIPER_SHARE: float = 0.05
var _next_impact_year = 0
## Whatever is inbound and waiting on the player's answer — an asteroid, or a relativistic
## projectile someone fired — plus the pause it borrowed.  One at a time, because answering it is
## a modal decision.  Not saved, and the autosave waits while one is up (see _process): a save
## taken during the warning would reload with the rock already scheduled away.
var _pending_threat: Dictionary = {}
var _impact_prev_ui_pause: bool = false
var _threat_dialog: AcceptDialog = null
var _threat_body: Label = null
var _threat_fire_btn: Button = null
var _threat_divert_btn: Button = null
const THREAT_DIALOG_SIZE: Vector2i = Vector2i(600, 340)

## ── Fighting an impactor's approach ──
## A rock is found IMPACT_WARNING_DAYS out, and everything done about it happens in that window
## while the clock is stopped on the warning.  The days are a countdown inside the warning, not
## game years: the whole approach is a few months of the year it was found in.
const IMPACT_WARNING_DAYS: float = 150.0
## How often one Orbital Laser shot breaks the body up.  The rest of the time it holds together
## and the array tries again, if a laser can recharge before it arrives.
const LASER_HIT_CHANCE: float = 0.4
## Days one Orbital Laser needs between shots, to recharge and shed the heat of the last.  Each
## laser keeps its own, so a second laser is a second shot while the first one cools: one laser
## gets three shots at a rock found 150 days out, three lasers get nine.
const LASER_COOLDOWN_DAYS: float = 60.0
## Diverting it instead: a fleet of rockets flies out to it and burns against it.  Offered once,
## at the first warning, because a push has to start early to move it far enough.  It spends
## the fleet and the propellant whether it works or not, and the result is known when the burn
## ends, DIVERT_DAYS into the window, so a failed push leaves the lasers less time.
const DIVERT_ROCKETS: int = 20
## The fleet's propellant, in multiples of the energy that puts the same vehicles in orbit
## (MissionData.LAUNCH_ENERGY_PER_GRAM): reaching the body and pushing it off course.  Paid in
## the densest propellant there is enough of, so the same push takes kilotonnes of chemical
## propellant or grams of antimatter.
const DIVERT_ENERGY_FACTOR: float = 2.5
const DIVERT_DAYS: float = 45.0
const DIVERT_SUCCESS: float = 0.6
## The array's own charge: one shot's energy held in each Orbital Laser, filled from the grid
## ahead of everything else that draws on the reserve, in the reserve's units.  A shot used to be
## paid from the reserve as it stood.  At the deep-time speeds one frame spans millions of years,
## in which star lifters, the mixing array and the rest spend whatever the grid made, so the check
## that found a rock found the reserve empty and the array fired nothing.  Not saved: a save folds
## it back into the reserve, and the first frame after a load fills it again.
var _laser_charge: float = 0.0
## The year the array's charge stands at.  Between that and a shot the grid goes on running and
## recharges it (_charge_to_year): a fast-mode frame resolves arrivals spread over millions of
## years in one pass, and each finds the array recharged since the last, not drained by it.
var _laser_charged_year: float = 0.0
## Orbital Lasers standing, from the production cache, for the per-frame top-up.
var _cached_laser_count: int = 0
var _impact_cooldown_ms: int = 0     # Time.get_ticks_msec() floor before next impact

## ── Engineered pandemics ──────────────────────────────────────────────────────
## A scheduled roll whose probability rises with bioengineering capability and AI
## (which accelerates pathogen design), is amplified by a population packed onto few
## worlds, and worsened by poor public health.  Gated on having any bioengineering
## research — there is no engineered-pandemic risk before the capability exists.
const PANDEMIC_GAP_MIN: int = 800
const PANDEMIC_GAP_MAX: int = 2_500
## Rebalanced with the model that replaced the old one (see pandemic_probability). The new
## terms multiply to about 1.8 for an ordinary standard-diversity civilisation, so holding the
## old 0.03 would have doubled the rate as a side effect of a rewrite that was not supposed to
## change how often this happens. 0.017 puts that civilisation back where it was; everything
## after that is the player's own doing.
const PANDEMIC_BASE: float  = 0.017
const PANDEMIC_BIOTECH: Array = [
	"advanced_biomedical_engineering", "bioinformatics", "genome_engineering", "synthetic_biology",
]
var _next_pandemic_year = 0
var _pandemic_cooldown_ms: int = 0

## ── Nuclear war ───────────────────────────────────────────────────────────────
## A tempting gamble: military spending accelerates research (the arms race drove the
## space race), but while humanity is single-world it stokes geopolitical tension, and
## a sustained high-military / high-tension standoff compounds the chance of a nuclear
## exchange.  Tension — and the risk — collapse as you spread off-world, so the player
## races to escape the cradle before the gamble catches up with them.
const NUCLEAR_GAP_MIN: int = 25
const NUCLEAR_GAP_MAX: int = 120
const NUCLEAR_BASE: float = 0.04
const NUCLEAR_STRAIN_DECAY: float = 0.6   # how much standoff pressure carries between checks
## Civilian fission and weapons share a fuel cycle: each Nuclear Plant adds latent
## arsenal (fissile material + expertise) to the war-risk "means" term.  The effect
## saturates — this is the plant count at which proliferation reaches half its ceiling.
const NUCLEAR_PROLIF_HALF: float = 12.0
## Arms Control. Safeguards are not disarmament: the material and the expertise stay where they
## are, so a share of the latent arsenal survives any inspection regime and the policy cannot
## take the means to zero. The relief figure is the one lever on the standoff's CARRY — see
## PoliticsData.arms_safeguards.
const ARMS_SAFEGUARD_CUT: float = 0.70    # of the latent arsenal put out of reach at full safeguards
const ARMS_STRAIN_RELIEF: float = 0.60    # of the standoff's carry between checks that a treaty unwinds
var _next_nuclear_year = 0
var _nuclear_cooldown_ms: int = 0
var _arms_strain: float = 0.0             # compounding pressure from a sustained arms race

## ── Runaway AI ──
##
## The fourth way a run ends, and the only one distance does not answer.  An asteroid hits one
## world, a war is fought between Earth powers, a plague crosses on traffic — spreading out
## blunts all three, which is the shape of every other threat in this game.  A system that
## improves itself is not a blast radius, so this one is not survived by being somewhere else.
## It is survived by not letting capability outrun understanding, which is the whole of the
## decision and the reason Alignment Research is a policy.
##
## TWO STOCKS, both RATCHETS, because neither quantity is a setting:
##
##   _ai_capability  what the machines can actually do.  Closes on the autonomy the policy asks
##                   for and NEVER falls — a civilisation that has built something capable of
##                   something does not stop having built it when the budget is cut.
##   _ai_understood  how much of that is understood.  Accumulates at a rate set by the alignment
##                   slider, and never falls either: understanding once had is kept.
##
## The exposure is the GAP.  Letting it open is cheap and fast; closing it is slow and paid for
## in compute, so racing ahead and then catching up costs centuries of exposure rather than a
## slider move.  Closed, the probability is EXACTLY zero and stays there — this is a threat the
## player can finish, which an unbounded per-check roll across deep time would not be.
const AI_GAP_MIN: int = 20
const AI_GAP_MAX: int = 80
## Share of the remaining distance capability closes at each check.  Four checks (~200 years at
## the mean gap) take it most of the way to whatever the policy is asking for.
const AI_CLOSE_RATE: float = 0.50
## Understanding gained per check at a full alignment budget.  Deliberately slower than
## capability: the hard problem is the one that is hard.
const AI_ALIGN_GAIN: float = 0.08
## Exposure below which nothing is rolled, and it sits ABOVE the autonomy the DEFAULT
## policy asks for (0.10 base + 0.12 from a 20% budget + 0.08 for open science = 0.30).
##
## It has to. A run reaches 10^100 years and this is checked every 20-80, so ANY non-zero
## per-check probability is a certainty given enough of them: at a floor of 0.20 a
## civilisation that never touched the AI sliders had a 61% chance of ending this way
## inside 100 000 years and no chance at all of surviving a million. A threat has to be one
## the player chooses, so leaving the page alone is exactly safe and the risk starts where
## the deliberate investment does.
const AI_EXPOSURE_FLOOR: float = 0.35
## Chance per check at full exposure, before the square.  At the mean gap, a civilisation running
## maximum investment with no alignment work has about a third of a millennium.
const AI_RUNAWAY_BASE: float = 0.03
var _next_ai_year = 0
var _ai_cooldown_ms: int = 0
var _ai_capability: float = 0.0
var _ai_understood: float = 0.0

## The CanvasLayer that hosts notification cards.
var _event_notif_layer: CanvasLayer = null
## VBoxContainer inside the layer where cards are stacked.
var _event_notif_vbox: VBoxContainer = null

# ── Production cache ──────────────────────────────────────────────────────────
## True whenever buildings, research, or policies have changed and the cached
## production totals must be recomputed before next use.
var _prod_dirty: bool = true
## True when the next rebuild must redo EVERY world, not just the ones named below.  Research,
## policies and a loaded save change what every building is worth, so they take this route.
var _prod_dirty_all: bool = true
## Worlds whose own roster changed, as a set.  A build, a demolish or a switch touches one world
## out of however many are settled, and the sum over the others has not moved.
var _prod_dirty_set: Dictionary = {}
## planet → the sums that world contributes, kept between rebuilds.  See _planet_contribution.
var _prod_planet: Dictionary = {}
## Relative change in the solar factor (luminosity x insolation) that justifies re-walking every
## roster to re-rate the solar collectors.  The Sun brightens about a percent per hundred million
## years, so a figure this small is a change nothing can see; a star shade, which moves it in one
## step, is far outside it and does force the rebuild.
const PROD_SOLAR_TOL: float = 1.0e-5
var _cached_compute: float = 0.0
## The same figure split by where the thinking happens, for the per-pool budgets.
var _cached_compute_human: float = 0.0
var _cached_compute_ai:    float = 0.0
var _cached_prod: Dictionary = {"science": 0.0, "minerals": 0.0, "energy": 0.0}
## Building-derived raw sums, recomputed ONLY when the building roster changes (_prod_dirty).
## The per-frame combine (population + boosts) reads these so it never re-loops the buildings —
## that per-building sweep every frame was what made a heavily-built game stutter.
var _bld_compute:  float = 0.0
var _bld_minerals: float = 0.0
var _bld_energy:   float = 0.0   # ALWAYS-ON energy: fuel-free buildings + swarm (pre-boost, pre-thermal)
var _bld_radiator: float = 0.0
## Fraction of its own draw the grid can still carry (1.0 = healthy, <1 = brownout).
var _grid_ratio: float = 1.0
var _bld_beam_send: float = 0.0
var _bld_beam_recv: float = 0.0
var _off_world_energy: float = 0.0
## The always-on part of _off_world_energy, from the last rebuild.  _consume_fuel adds this
## tick's fed fuel-burning output to it, so the link is offered what the plants make now.
var _off_world_base_energy: float = 0.0
## Power offered to the network vs. what it could actually carry (W) -- surfaced to the player
## so a starved swarm reads as a missing link rather than as broken collectors.
var _link_offered: float = 0.0
var _link_delivered: float = 0.0

# ── Fuel-burning plants ───────────────────────────────────────────────────────
## Buildings with a "consumption" block draw fuel from their world's inventory each game-day.
## Their energy is held apart from _bld_energy so it can be scaled by how well they were
## actually fed this tick: a starved plant produces less power and vents less CO₂.
## Demand is tracked per FUEL (so plants sharing a fuel compete for one pool) and output is
## tracked per BUILDING TYPE (so an exhausted fuel idles only the plants that burn it — running
## out of oil must not shut down coal plants standing beside them).
var _cached_planet_fuel:   Dictionary = {}   # planet → { fuel → total grams/game-day demanded }
var _cached_planet_plants: Dictionary = {}
## Worlds currently unable to feed everyone → the fraction going hungry (0..1), for the UI.
var _famine: Dictionary = {}   # planet → { building → {"energy": W, "fuel": {f: rate}} }
var _fuel_factor:          Dictionary = {}   # planet → { building → 0..1 share of its fuel met }
var _live_fossil_energy:   float = 0.0       # fuel-burning energy actually running this tick

# ── Manufacturing Capacity (MC) ───────────────────────────────────────────────
## Industrial throughput is per-planet: each world can only run so much manufacturing
## at once.  Its capacity = a manual base (cottage industry) + the factories built on
## it, multiplied by automation, then scaled by how well the civilisation's one finite
## labour force can staff all that capacity.  See _process_production.
## A "work unit" is material throughput, so manufacturing capacity is a MASS-like quantity and
## rides Units.MASS_SCALE with everything else.  Without this the rescale left capacity a million
## times too small for the throughput it gates, and every production line ran at ~0.04%.
const BASE_MC: float       = 5000.0 * Units.MASS_SCALE   # manual industry every world has, work/day
## Labour is people per work-unit, so it scales INVERSELY — the same population staffs the same
## real industry, just expressed in bigger units.
const LABOR_PER_CAP: float = 2000.0 / Units.MASS_SCALE
## Mass of one industrial robot, in grams — the stockpile is a mass like every other crafted
## good, so this converts it to a headcount.
const ROBOT_MASS_G: float = 2.0e5
## People one robot stands in for.  More than one because it works every shift and needs no
## housing, feeding or rest; not many more, because it still cannot do everything a person can.
const ROBOT_LABOR_EQUIV: float = 3.0

# ── Microchip grades ─────────────────────────────────────────────────────────
#
# Three fabrication processes, each researched deeper in the tree, each a step closer to what
# thermodynamics allows a computer to be:
#
#   1  microprocessors        photolithographic CMOS.  A logic transition dumps its charge to
#                             ground: of order 1e5 kT thrown away per operation.
#   2  adiabatic_logic        charge recovered instead of dumped, approaching the Landauer bound
#                             of kT ln 2 — the thermodynamic floor for ERASING one bit.
#   3  reversible_computing   nothing is erased, so that bound does not apply.  Dissipation is
#                             set by how hard the machine is driven and what error correction
#                             costs, not by thermodynamics.
#
# Level 3 is deliberately NOT the physical limit, because a chip cannot be: the Margolus-Levitin
# bound on operations per joule-second and the Bremermann bound on a mass of matter sit many
# orders of magnitude beyond any lithographic device, and reversible logic buys its low
# dissipation by running slowly.  Level 3 is the last rung physics leaves for something still
# recognisably a fabricated chip.
#
# The multipliers below are a COMPRESSED stand-in for that ladder, not a reading of it.  The real
# span from CMOS to reversible logic is something like 1e7 in operations per joule; handing the
# player that in two research nodes would make every other source of thinking — including the
# population — instantly irrelevant, and would end the compute budget as a decision.  These
# numbers keep the SHAPE of the real curve at a size the rest of the economy survives: a large
# first step and a smaller second one, because the big win is escaping CMOS's 1e5 kT of wasted
# charge per transition, and going on past the Landauer bound into reversible logic buys less
# than that did.  Each step is a bigger absolute gain than the last and a smaller multiple of it,
# which is what approaching a floor looks like.
const CHIP_RESEARCH: Array = ["microprocessors", "adiabatic_logic", "reversible_computing"]
## Each grade's chip is its own item (CompoundData), fabricated by its own recipe, and
## BuildingData.LEVEL_CHIP is what makes it matter: a second-tier structure is built from
## adiabatic chips and a third-tier one from reversible chips, so the efficiency a better process
## buys arrives as the output multiplier of the tier it lets you build.
##
## There is deliberately NO global multiplier from the grade on top of that.  There used to be,
## and once the chips became items that gate the tiers it counted the same progression twice: an
## Orbital Compute Core III already produces 3.5² the compute of a level-1 core, and that core
## cannot be built without the reversible chips, so reversible logic is already worth 12x on that line.
## Doubling it again from the research alone would also have paid out before a single better chip
## had been fabricated, which is the opposite of the point.


## Which microchip process the civilisation can run, 1..3 — the deepest one it has researched.
##
## 0 would mean "cannot make chips at all", which is true before `microprocessors`, but every
## caller wants a multiplier and the answer there is the same as grade 1's: nothing built from
## chips exists yet, so there is nothing to scale.
func chip_grade() -> int:
	var g: int = 1
	for i in range(CHIP_RESEARCH.size()):
		if ResearchTree.is_unlocked(str(CHIP_RESEARCH[i])):
			g = i + 1
	return g


## The compound a given chip grade produces, 1-based.
func chip_item(grade: int) -> String:
	return str(BuildingData.LEVEL_CHIP[clampi(grade - 1, 0, BuildingData.LEVEL_CHIP.size() - 1)])
## Agriculture gets its OWN coefficient, because a farm work-unit and a factory work-unit are
## not the same amount of human attention — growing a gram of grain takes a small fraction of
## what processing a gram of steel does, and the two scales were never calibrated against each
## other.  Charging fields at the factory rate asked a 1945 Earth for twelve billion farmhands
## to work land that two billion people farm, pinning STAFFING at 19 % and starving the world
## at its own starting loadout.  This figure leaves 1945 comfortably staffed with room to grow
## into, while agriculture still competes for the same finite workforce.
const FARM_LABOR_PER_CAP: float = 290.0 / Units.MASS_SCALE
## planet → Σ factory mc_capacity, refreshed in _recompute_production_cache.
var _cached_planet_built_mc: Dictionary = {}
## The agricultural twins of _cached_planet_built_mc: arable and pasture work-units per world.
## Recipes in the "agriculture" and "livestock" categories draw on these instead of on factory
## capacity, so a world can be an industrial giant and still not be able to feed itself.
var _cached_planet_built_farm: Dictionary = {}
## Habitat volume built on each world: people an Orbital Habitat houses regardless of whether
## the body below could support anyone.  This is what makes solar orbit inhabitable at all.
var _cached_planet_hab: Dictionary = {}
var _cached_planet_built_ranch: Dictionary = {}
## The part of the three above given by structures that draw inputs — habitats and domes on
## power, Hydroponics Bays, Climate-Controlled Farms — per world and building: { farm, hab,
## ranch }.  The three are what is standing and switched on; what of this part counts is the
## share of its inputs being met, which moves every frame (_supply_shortfall).
var _cached_planet_gated: Dictionary = {}
## planet → roster-derived sums the per-frame passes read instead of re-walking every building:
## { mine, atmo, co2_base, co2_fuel{}, e_total, e_dirty, e_fuel_dirty{} }.  Rebuilt only when
## the roster changes — at ~10 000 structures, doing this per frame was the dominant tick cost.
var _cached_planet_stats: Dictionary = {}
## Civilisation-wide roster sums, likewise refreshed only on a roster change.
var _cached_detection: float = 0.0
var _cached_nuclear:   float = 0.0
## Total running cost (J/game-day) of every building currently switched on.
var _bld_upkeep: float = 0.0
## planet → { building → standing count }, tallied in the roster pass and reused by the UI.
var _cached_planet_counts: Dictionary = {}

## Nothing runs for free: a building draws maintenance power in proportion to how much structure
## it is — 0.02 J per game-day per gram of the bill of materials.  Derived rather than authored,
## so every building (and every generated tier) carries a running cost automatically and the
## whole system has one number to tune.  This is what gives the active-count slider its teeth:
## idle a mine and you stop paying for it.
const UPKEEP_J_PER_GRAM: float = 0.02
## ...weighted by what the structure actually does with that mass.  A warehouse mostly sits
## there; a mine runs heavy machinery around the clock.  Mass alone put the storage fleet's
## running cost above the entire power fleet's, which is plainly wrong.  Unlisted = 1.0.
const UPKEEP_CATEGORY_MULT: Dictionary = {
	"storage":     0.10,   # passive volume — lighting, pumps, inventory control
	"power":       0.50,   # parasitic station load
	"observation": 0.30,
	"habitation":  0.30,
	"support":     0.30,
	"agriculture": 0.20,   # sheds, silos, irrigation pumps — light beside the farm itself
	"defense":     0.30,
}

## planet → { building → how many are switched on }.  Absent means all of them.
var active_buildings: Dictionary = {}

## Switch `count` of `building_name` on at `planet_name` (clamped to what is standing).
func set_active_count(planet_name: String, building_name: String, count: int) -> void:
	var standing: int = _count_building(planet_name, building_name)
	var m: Dictionary = active_buildings.get(planet_name, {})
	if count >= standing:
		m.erase(building_name)          # "all of them" is the absence of an entry
	else:
		m[building_name] = maxi(0, count)
	if m.is_empty():
		active_buildings.erase(planet_name)
	else:
		active_buildings[planet_name] = m
	_mark_prod_dirty(planet_name)

## How many of `building_name` are switched on at `planet_name`.
func active_count(planet_name: String, building_name: String) -> int:
	var standing: int = _count_building(planet_name, building_name)
	return clampi(int((active_buildings.get(planet_name, {}) as Dictionary)
		.get(building_name, standing)), 0, standing)
## planet → { "capacity": work/day, "demand": work/day } from the last production tick,
## pushed to the ProductionPanel for its capacity readout.
var _last_mc_state: Dictionary = {}

## Manufacturing capacity a world has left after its running recipes — construction draws
## on this, so factories and building sites compete for one finite industrial base.
func _planet_free_mc(planet: String) -> float:
	var cap: float = _planet_mc_capacity(planet)
	var demand: float = float((_last_mc_state.get(planet, {}) as Dictionary).get("demand", 0.0))
	return maxf(0.0, cap - demand)

# ── Waste heat / thermodynamics ───────────────────────────────────────────────
## Every watt the civilisation uses ends as heat that must be radiated to the cold
## universe.  Radiating capacity is a manual/biosphere base plus the radiators built, and
## rises as cosmic expansion cools the sink.  Power drawn beyond it is curtailed (you can't
## use energy you can't shed), so megastructures like the Dyson swarm demand radiators.
const BASE_RADIATOR_W: float   = 8.0e12    # heat the base grid+biosphere sheds unaided (8 TW)
## Baseline power the network can move with no dedicated link built: the collectors' own modest
## onboard transmitters and the receiving dishes that come with any spaceflight program.  A
## young swarm works out of the box; scaling one past a few dozen collectors does not.
const BASE_LINK_W: float       = 2.0e12    # 2 TW of unaided transmission
## The world whose grid is local: generation here is wired straight into the load and never
## touches the beam network.  Everything made anywhere else has to be sent.
const HOME_WORLD: String       = "earth"
const CMB_TEMP_2026:   float   = 2.725     # K, universe background temperature at epoch 2026
## Usable-power floor when the grid is over its radiating capacity.  This was 0.30, which meant
## a civilisation could ignore waste heat entirely and still keep a third of everything — fine
## when the ceiling was terawatts, absurd once it is 1e24 W.  Thermodynamics is the binding
## constraint on any Dyson-scale civilisation, so the floor is now low enough to be felt.
const THERMAL_EFF_FLOOR: float = 0.05
const DAY_SECONDS:     float   = 86_400.0  # simulated seconds per game-day (for J = W·s)
## Cumulative entropy (J/K) exported to the universe — a counter that only ever grows.
var entropy_exported: float = 0.0
## Radiating capacity (W) and load/capacity ratio from the last production recompute.
var _cached_radiator_cap: float = BASE_RADIATOR_W
var _thermal_ratio: float = 0.0            # raw power draw ÷ radiating capacity
var _heat_alerted: bool = false            # so the overheating notice fires once per episode
var _labor_alerted: bool = false           # likewise for the labour-shortage notice

## Accumulated mass of each crust compound extracted by all mines, in grams.
var compound_inventory: Dictionary = {}

## Grams of CO₂ vented into each planet's atmosphere by combustion power plants,
## on top of its natural baseline.  planet_name → grams.
var atmospheric_co2: Dictionary = {}

## Active manufacturing jobs from the Production panel.
## Each entry: { "id": int, "recipe": String, "planet": String, "rate": float }
var _production_jobs: Array = []

## Standing automation rules from the Automation panel — build/launch orders the game
## carries out on its own each frame.  See _process_automation.
var _automation_rules: Array = []

# ── Building-def lookup cache ─────────────────────────────────────────────────
## name → BuildingData entry.  Populated once at startup so every call to
## _find_building_def() is O(1) instead of O(n).
var _bdef_cache: Dictionary = {}
## name → RecipeData entry, same idea for _find_recipe_by_name (hot in _process_production).
var _recipe_cache: Dictionary = {}

@onready var science_label: Label = $main_ui/VBoxContainer3/HBoxContainer/ScienceLabel
@onready var research_ui: Control = $main_ui/VBoxContainer3/HBoxContainer2/research_tree
## Per-resource top-bar readout boxes: key → { "value": Label, "rate": Label }.
var _res_boxes: Dictionary = {}
## The row holding the four readouts; it expands, and they share it equally.
var _res_row: HBoxContainer = null
@onready var time_label: Label = $main_ui/VBoxContainer3/HBoxContainer/TimeBox/time
@onready var statistics_page: Control = $main_ui/VBoxContainer3/HBoxContainer2/StatisticsPage
@onready var planet_info_page: PanelContainer = $main_ui/PlanetInfoPage
@onready var build_panel: PanelContainer = $main_ui/BuildPanel
@onready var launch_panel: PanelContainer = $main_ui/LaunchPanel
## Merged planet panel: the info page, build panel, and population stats become tabs of one
## TabContainer (built in _setup_planet_tabs).  Game shows/hides the wrapper; tabs switch views.
var _planet_tabs: TabContainer = null
## The body whose orbital lane is drawn highlighted because the build panel has that structure's
## card open (Planet.highlight_infra), or null.
var _infra_focus_body: Node = null
var _population_page: Control = null
var _inventory_page: Control = null
var _extraction_page: Control = null
var _manufacturing_tab_index: int = -1   # index of the Manufacturing tab within _planet_tabs
@onready var sidebar: SidebarControl     = $main_ui/VBoxContainer3/HBoxContainer2
@onready var launches_button: Button     = $main_ui/VBoxContainer3/HBoxContainer2/sidebar/launches
@onready var timeline_panel: Control    = $main_ui/VBoxContainer3/HBoxContainer2/TimelinePanel
@onready var politics_page: Control     = $main_ui/VBoxContainer3/HBoxContainer2/PoliticsPage
@onready var evolution_ui: Control      = $main_ui/VBoxContainer3/HBoxContainer2/EvolutionTreeUI
@onready var game_over_screen = $GameOverScreen
@onready var settings_menu = $SettingsMenu
@onready var production_panel: PanelContainer = $main_ui/ProductionPanel

## Plays once when an extinction event ends the game.

func is_leap(y) -> bool:
	var c: int = Years.cal(y)        # the year, or one with the same leap rule past an int's reach
	return (c % 4 == 0 and c % 100 != 0) or (c % 400 == 0)

func _input(event: InputEvent) -> void:
	if game_over:
		return   # game over screen handles its own input
	if event.is_action_pressed("escape"):
		_prepare_snap_year()
		SolarSystem.toggle_ui_pause()
		get_tree().paused = SolarSystem.ui_paused

	# Space pauses — except while a text field has focus, where it is a space.  Handling it here
	# first swallowed it, so the console and the encyclopedia search could never type one.
	var focus: Control = get_viewport().gui_get_focus_owner()
	var typing: bool = focus != null and focus.is_visible_in_tree() \
		and (focus is LineEdit or focus is TextEdit)
	if event.is_action_pressed("pause") and not typing:
		_prepare_snap_year()
		SolarSystem.toggle_pause()
		get_viewport().set_input_as_handled()

## Choose the year the frozen planets snap to when a pause reveals them.  Anchored
## to the planet the player is currently viewing so that body keeps its exact
## position (no camera jump); the rest fall into their relative places for that year.
func _prepare_snap_year() -> void:
	# While orbits are drawn the bodies are at today's date, so a snap taken later (the speed
	# raised past the blur while paused) holds them there rather than at the year's first day.
	if SolarSystem.solar_system_active:
		SolarSystem.snap_year = year_continuous()
		return
	# Anchor to the planet being viewed.  Until the player picks one, current_planet
	# is "" but the camera still defaults to Earth (camera_pivot.gd), so fall back to
	# Earth here too — otherwise the homeworld jumps on the first post-cutoff pause.
	var anchor: String = current_planet if current_planet != "" else "earth"
	# A moon rides on its planet and is not a Planet itself, so the planet is the anchor: holding
	# the planet still holds the moon still.  Looked up as a planet, a moon found nothing and the
	# snap fell back to the bare year, which moved the very body the camera was on.
	if _is_moon(anchor):
		anchor = _moon_parent(anchor)
	var p := _body_node(anchor) as Planet
	SolarSystem.snap_year = p.compute_anchor_year() if p else float(year)

## Put every body where the calendar says it is: each Keplerian orbit at today's fractional date,
## and the Sun drawn for the clock as it now stands.
##
## Between these calls an orbit is advanced only by frames.  It starts at the 1945 epoch when the
## scene loads and stands still through fast mode, so without this a reloaded save, or a run
## slowed back down, had its planets at the angles of some other date — and the launch-window
## cost, flight time and automation launch rules all read those angles (_build_orbital_state).
## Called once the clock is set, on a new run and a load, and whenever orbits are drawn again.
func _sync_bodies_to_date() -> void:
	var planets := get_node_or_null("WorldRoot/Planets")
	if planets == null:
		return
	var y: float = year_continuous()
	SolarSystem.snap_year = y   # and a frozen snap before the next pause holds them at it
	for n: Node in planets.get_children():
		if n is Planet:
			(n as Planet).sync_to_date(y)

## Orbits drawn again after fast mode take up the calendar's date rather than the spot each body
## froze at, or was last snapped to for a pause.
func _on_orbits_toggled() -> void:
	if SolarSystem.solar_system_active:
		_sync_bodies_to_date()

func start_new_game() -> void:
	# A new run is not the slot the last one was loaded from or saved to.  GameSession is an
	# autoload and keeps the path across scenes, so without this a run begun after loading
	# "Alpha" autosaved over Alpha and offered "Alpha" as its name.  Cleared here rather than on
	# each way in, because every way a run begins — the setup screen, the game-over restart, a
	# load that failed — comes through this function.
	GameSession.current_save_path = ""
	# Apply the setup screen's choices.  Defaults are the values the game used before the screen
	# existed, so a run started by any other path is untouched.
	setup_hostility = float(GameSession.choice("hostility").get("mult", 1.0))
	var nb: Dictionary = GameSession.choice("neighbours")
	setup_neighbours_total   = int(nb.get("total", 6))
	setup_neighbours_hostile = int(nb.get("hostile", 3))
	setup_climate = float(GameSession.choice("climate").get("mult", 1.0))
	contact_doctrine = str(GameSession.choice("doctrine").get("doctrine", DoctrineData.DEFAULT_ID))
	weapon_defaults = {"Missile": 1, "Berserker": 1, "Warship": 1}
	# A fresh sky.  The cluster field, the cells that carve up the home tile and the stars that
	# fill Sol's own cell are all generated from this one number, so two runs are not the same
	# neighbourhood — and it is saved, so a run always reloads into the galaxy it was played in.
	# Set before anything asks for a star: _seed_star_factions below is the first thing that does.
	galaxy_seed = randi()
	StarMapPanel.set_home_sky(true)      # Sol's cell holds the real stars around the Sun
	StarMapPanel.set_cluster_count(StarMapPanel.CLUSTER_COUNT)   # today's density, not a save's
	StarMapPanel.set_galaxy_seed(galaxy_seed)
	_cluster_index_patch = -1   # a new seed's patch is generated lazily, so force the index to rebuild
	# A fresh run gets an untouched Sol, back where it began, before anything measures from it.
	# The star is an autoload and still holds the last run's drift here: reset at the end of this
	# function, it let _seed_star_factions date every neighbour from the old Sun's position, and
	# after a long thrust their signals were thousands of years from reaching us.
	SolarSystem.reset_star()
	ResearchTree.load_tree(ResearchTreeData.build())
	ResearchTree.resources = {
		"science": 0.0,
		"minerals": 0.0,   # the stores' mass: the starting stock below mirrors itself in
		"energy": 20.0
	}

	year = 1945
	month = 0
	day = 0
	# After the clock, because the front is dated from it.  Seeded before, it took the scene's
	# default year and started 81 years late, so its signature reached Sol 81 years late too.
	_seed_front()
	stats["current_population"] = 2_300_000_000.0   # world population in 1945
	world_pop = {"earth": 2_300_000_000.0}          # per-world population; only Earth at the start
	_engulfed_planets = {}                          # no planets destroyed yet
	_invalidate_pop_parts()                         # the roster is new
	colony_loyalty    = {}                          # every colony starts loyal
	_seceded          = {}
	_colony_news      = {}
	player_faction_name = FactionIntel.DEFAULT_PLAYER_NAME
	_allegiance_cursor = 0
	_body_removed     = {}                          # nothing dug out of anything
	_disassembled     = {}                          # and nothing taken apart
	time_accum = 0.0
	active_launches = []
	_clear_launch_craft()
	_next_launch_id = 1
	solar_satellites_deployed = 0
	left_sol_cell = false
	_init_compute_alloc()
	_pending_swarm = 0
	colonized_planets = []
	colonized_stars = []
	_col_star_set = {}
	interstellar_missions = []
	_colony_year = {}
	_vn_milestone_idx = 0
	_regions = {}
	_region_last_year = float(year)
	_cluster_last_year = float(year)
	interstellar_attacks = []
	incoming_attacks = []
	outgoing_messages = []
	probe_missions = []
	_diplo_status = {}
	_infra_probed = {}
	_rkkv_notice_year = -1.0e18
	_deterrent_active = false
	_seed_star_factions()
	# Earth's population starts diverging from the 1945 baseline immediately; after
	# its random threshold it becomes "H. sapiens terran".
	_colonized_year   = {"earth": year}
	_colony_parent    = {}
	_variant_parent   = {}
	# 1945 humanity is unedited, and a whole planet of it, so Earth is the full-variation
	# baseline every other stock is measured against — and the standing order starts as "send
	# what we are", which is what every colony used to get whether anyone chose it or not.
	_world_stock      = {HOME_WORLD: StockData.baseline()}
	colony_stock      = {"founders": StockData.BASELINE_FOUNDERS, "traits": []}
	_split_thresholds = {"earth": _stock_split_threshold("earth", stock_of(HOME_WORLD))}
	_pop_weighted_compute = 0.0
	_pop_weighted_compute_sol = 0.0
	_pop_weighted_life = 1.0
	lineage_archive   = {}
	lineage_transfers = []
	_adapt_cursor     = 0
	_econ_cursor      = 0
	compound_inventory = {}
	atmospheric_co2 = {}
	# Earth's 1945 starting infrastructure: a fleet of regional power stations
	# (10 biomass + 10 coal + 5 oil ≈ 3.17 TW, a 40/40/20 split), fuel/ore mines,
	# and a research lab.  Demolishable as the player modernises, except the
	# Biomass Burner (min 1) which guarantees baseline power.
	# Catalogue entries are single buildings now, so the historical fleet is expressed in real
	# station counts: the same 3.3 TW as before, just as ~5 500 power stations rather than 25
	# abstractions.  Counts are scaled by the same factor BuildingData divided each entry by,
	# so the starting grid is unchanged to the watt.
	var earth_buildings: Array = []
	# 4 000 mines ≈ 40 Mt/day of extraction.  Half of it is the crust as it lies (see
	# EXTRACTION_BULK_FLOOR) — silica, alumina, iron oxide, whatever the allocation — so ≈ 20 Mt/day
	# can be steered, against the fossil fleet's real 15.9 Mt/day coal-and-oil habit.  The opening
	# is a live allocation problem in the Extraction tab rather than an immediate shortfall: point
	# too little at coal and the grid starts eating its reserve, point it all at coal and nothing
	# steered is left for construction ore.
	for _i in range(4000): earth_buildings.append("Mine")
	# Depots scale with the mines they bank for; at 40 Mt/day a handful would cap out in hours
	# and the Matter readout would sit pinned at its ceiling from the first minute.
	for _i in range(5000): earth_buildings.append("Matter Depot")
	# Pumped storage — the only grid-scale energy buffer that actually existed in 1945, and the
	# reason the civilisation can bank a launch campaign's worth of power instead of spending
	# every Joule the moment it is generated.
	for _i in range(6): earth_buildings.append("Pumped Hydro Storage")
	for spec: Array in [["Biomass Burner", 10], ["Coal Plant", 10], ["Oil Plant", 5]]:
		var bname: String = str(spec[0])
		for _i in range(int(spec[1]) * BuildingData.units(bname)):
			earth_buildings.append(bname)
	# A 1945 Earth already farms.  Farms are arable capacity and Ranches are pasture; WHAT they
	# grow is the starting production slate below.  Together they feed 2.3 billion at 2 kg per
	# person per day with about a third to spare — and nowhere near enough for the ten billion
	# the planet can hold.  Feeding the growth is the player's problem from day one.
	for spec: Array in [["Farm", 3000], ["Ranch", 320]]:
		for _i in range(int(spec[1])):
			earth_buildings.append(str(spec[0]))
	earth_buildings.append("Research Lab")
	planet_buildings = {"earth": earth_buildings}
	# A starter buffer, not a reserve: roughly 90 days of the fossil fleet's full burn — about 1 %
	# of the stockpile this replaced.  Long enough to notice the grid draining and find the
	# Extraction tab, short enough that the answer is still "point the mines at coal" rather than
	# "coast for two decades".  Once it runs dry the stations burn only what is dug that day, and
	# the fuel-free Biomass Burners hold the floor under the grid.
	_add_stockpile("Coal",    1.1e15, "earth")   # ~90 days for 2 000 coal stations
	_add_stockpile("FuelOil", 3.0e14, "earth")   # ~90 days for 1 500 oil stations
	_add_stockpile("Oil",     1.0e13, "earth")   # crude for the still to work while mining ramps
	# Ninety days of eating in store, mirroring the fuel buffer: long enough to notice a
	# harvest failing, short enough that the answer is to build farms rather than coast.
	_add_stockpile("Wheat",      1.7e14, "earth")
	_add_stockpile("Rice",       1.3e14, "earth")
	_add_stockpile("Vegetables", 9.0e13, "earth")
	_add_stockpile("Fish",       1.1e13, "earth")
	_add_stockpile("Beef",       1.4e12, "earth")
	build_queue = {}   # nothing under construction at the start
	# The 1945 mining industry is already pointed at what the grid burns, not at whatever the
	# ground happens to hold: nearly all of the part it can steer goes to coal and oil, because
	# that is what 3 500 fossil stations demand.  These are shares of that steered half; the other
	# half is the crust as it lies.  Coal gets its full requirement; oil runs a touch under, so its
	# stations sit at ~98 % and the buffer drains very slowly.  The half-percent left over is
	# still ~60× what the seven starting production lines actually consume — ore is not the
	# constraint here, fuel is.  Reallocating this is the central early decision: every point
	# taken off coal is a point of the grid going dark, and every point left on it is uranium,
	# copper and construction ore you are not digging.
	extraction_focus = {"earth": {
		"Coal":   0.6250,   # 2 000 stations at 6.25e9 g/day each
		"Oil":    0.3500,   # crude for the still; 45 % of the barrel comes out as fuel oil
		# Irrigation for the agricultural slate — the rest is rainfall.  Sized with real headroom:
		# at a bare 100 % of demand any wobble in extraction came straight off the harvest.
		"H2O":    0.0200,
		"Fe2O3":  0.0020,
		"CaCO3":  0.0010,
		"SiO2":   0.0010,
		"FeS2":   0.0005,
		"CuFeS2": 0.0003,
		"Al2O3":  0.0002,
	}}
	_grudges = {}
	comm_relays = {}
	_vn_orders = {}
	_vn_seeds = {}
	_vn_resume_idx = 0
	_vn_pending.clear()
	_vn_head = 0
	_vn_freed.clear()
	_vn_resume_year = -1.0e18
	cluster_colonized = {}
	keep_limits = {}        # no standing storage limits until the player sets one
	active_buildings = {}   # everything the player owns starts switched on
	entropy_exported = 0.0
	_heat_alerted = false
	_labor_alerted = false
	# Starter production: a working industrial base in the production menu —
	# quicklime → concrete, the foundation for expanding the operation.
	# Rates are normalised (1× = 1 g of product/day), so these read directly as grams:
	# 9 g/day of quicklime feeding 8 g/day of concrete — the same throughput as before.
	# A 1945 civilisation already has a metals industry running — it is not waiting for the
	# player to switch on iron.  Rates are grams of product per day (1× = 1 g), sized so the
	# whole slate draws well under one world's manufacturing capacity and inside what 2 000
	# mines yield at default (crustal-abundance) extraction.  Iron feeds Steel; Lime feeds
	# Concrete; both metals feed the building bills of materials.
	_production_jobs = [
		{"id": 1, "recipe": "Lime Production",     "planet": "earth", "rate": 3.0e8},
		{"id": 2, "recipe": "Concrete Production", "planet": "earth", "rate": 2.5e8},
		{"id": 3, "recipe": "Iron Smelting",       "planet": "earth", "rate": 3.0e8},
		{"id": 4, "recipe": "Pyrite Smelting",     "planet": "earth", "rate": 1.0e8},
		# No Wüstite line: it reduces FeO, which Earth's crust doesn't carry.  The recipe stays
		# available for when the player is mining Venus, where FeO is the dominant iron ore.
		{"id": 5, "recipe": "Steel Making",        "planet": "earth", "rate": 2.5e8},
		{"id": 6, "recipe": "Copper Smelting",     "planet": "earth", "rate": 5.0e7},
		{"id": 7, "recipe": "Oil Refining",        "planet": "earth", "rate": 1.0e8},
		# Agriculture is already running: 1945 does not wait for the player to invent farming.
		# Wheat carries the diet and also feeds every animal; the livestock lines are small
		# because meat is grain spent at a loss, and this civilisation cannot spare much.
		{"id": 8,  "recipe": "Wheat Cultivation",     "planet": "earth", "rate": 3.6e12},
		{"id": 9,  "recipe": "Rice Cultivation",      "planet": "earth", "rate": 1.8e12},
		{"id": 10, "recipe": "Vegetable Cultivation", "planet": "earth", "rate": 1.2e12},
		{"id": 11, "recipe": "Poultry Farming",       "planet": "earth", "rate": 1.0e11},
		{"id": 12, "recipe": "Aquaculture",           "planet": "earth", "rate": 8.0e10},
		{"id": 13, "recipe": "Swine Husbandry",       "planet": "earth", "rate": 5.0e10},
		{"id": 14, "recipe": "Cattle Raising",        "planet": "earth", "rate": 1.5e10},
	]
	if production_panel:
		production_panel.load_jobs(_production_jobs)
	_automation_rules = []
	_supply_routes = {}
	if sidebar and sidebar.automation_panel:
		sidebar.automation_panel.load_rules([])
		# The dropdown opens on its first entry, which is not the setup's doctrine, and picking the
		# entry it already shows fires nothing — so the panel is told, as a load tells it.
		sidebar.automation_panel.set_doctrine(contact_doctrine)
	policies = PoliticsData.default_state()
	_pop_cap_mult_cache = -1.0
	game_over              = false
	has_left_solar_system  = false
	_speed_tiers_unlocked  = 0
	set_speed_tier(settings_menu.get_default_speed_tier() if settings_menu else 0)
	_autosave_accum        = 0.0
	_last_snapshot_year    = 1945
	_people_ever_lived     = PEOPLE_EVER_LIVED_1945
	_pending_event_notifications = []
	_next_impact_year      = year + _roll_int("impact_schedule", _impact_gap_min(), _impact_gap_max(), year)
	_impact_cooldown_ms    = 0
	_laser_charge          = 0.0
	_laser_charged_year    = INF        # unknown until the first frame charges the array
	_next_pandemic_year    = year + _roll_int("pandemic_schedule", PANDEMIC_GAP_MIN, PANDEMIC_GAP_MAX, year)
	_pandemic_cooldown_ms  = 0
	_next_nuclear_year     = year + _roll_int("nuclear_schedule", NUCLEAR_GAP_MIN, NUCLEAR_GAP_MAX, year)
	_nuclear_cooldown_ms   = 0
	_arms_strain           = 0.0
	_next_ai_year          = year + _roll_int("ai_schedule", AI_GAP_MIN, AI_GAP_MAX, year)
	_ai_cooldown_ms        = 0
	_ai_capability         = 0.0
	_ai_understood         = 0.0
	# A load that fails partway leaves the scene holding what it had set by then, and _ready starts
	# a new run on that scene, so anything a load sets and this function does not set again was
	# the saved run's: its achievements and records, the clusters its neighbours held, what the
	# alliance owed.  tests/verify_audit3_saves.gd fills every field of the save table and holds
	# this function to clearing each one.
	achievements_earned    = {}
	peak_population        = 0.0
	peak_population_year   = 0
	peak_stars             = 0
	peak_worlds            = 0
	stars_at_front         = -1
	_last_catastrophe      = {}
	cluster_aliens         = {}
	_punish_owed           = {}
	allied_strikes         = []
	_first_hostile         = {}
	compute_forecast_share = 0.0
	_extinction_checked_year = -1
	# And what is worked out from the run and kept: the colonies' telescope reach, which the map's
	# range never drops below, and the settled-tile cache, keyed on a year the new run may share.
	_obs_sol               = Vector3(INF, INF, INF)   # counted afresh at the next push
	_obs_colony_reach      = 0.0
	_obs_counted           = {}
	_tile_presence_year    = -1
	_mark_prod_dirty()
	_cached_storage_caps = _compute_storage_caps()   # set caps before first _process tick
	SolarSystem.paused     = true
	SolarSystem.set_solar_system_active(true)
	_update_timescale()
	_sync_bodies_to_date()
	if game_over_screen:
		game_over_screen.visible = false
	if evolution_ui:
		evolution_ui.reset_to_baseline()
	if statistics_page:
		statistics_page.clear_history()
		_refresh_stats()
		statistics_page.push_snapshot(year, stats)

func _ready() -> void:
	_normal_physics_steps = Engine.max_physics_steps_per_frame
	_init_building_cache()

	# Developer console (toggle with the backtick key) — can trigger extinction events.
	var console := DevConsole.new()
	add_child(console)
	console.setup(self)

	# Encyclopedia (toggle with O) — every building, item, recipe, research node and command.
	var wiki := Encyclopedia.new()
	add_child(wiki)
	wiki.setup(self)

	# Trade proposal window, opened from the star map's Trade button.
	_trade_panel = TradePanel.new()
	add_child(_trade_panel)
	_trade_panel.setup(self)

	# Endgame music player — keeps playing while the game-over screen is up, so it
	# must ignore the tree pause that trigger_game_over() sets.
	if not ResearchTree.research_completed.is_connected(_on_research_completed):
		ResearchTree.research_completed.connect(_on_research_completed)

	build_panel.build_requested.connect(_on_build_requested)
	build_panel.demolish_requested.connect(_on_demolish_requested)
	build_panel.upgrade_requested.connect(_on_upgrade_requested)
	build_panel.active_changed.connect(_on_active_changed)
	build_panel.focus_changed.connect(_on_build_focus)
	launch_panel.launch_requested.connect(_on_launch_requested)
	launch_panel.colony_stock_changed.connect(_on_colony_stock_changed)
	# A craft is part of the launch board's readout, so it is drawn with the board and put away
	# with it, and the one flight the player has picked out draws its whole plan.
	launch_panel.launch_selected.connect(_on_launch_selected)
	launch_panel.visibility_changed.connect(_on_launch_board_toggled)
	# Give the panel the real endpoint list: planets AND every buildable moon, with the Sun
	# available as a target only.  Before this, moons could be built on but never flown to.
	var eps: Array = launch_endpoints()
	var tgts: Array = [["Sun", "sun"]] + eps   # the Sun heads the target list
	launch_panel.set_bodies(eps, tgts)
	launch_panel.set_body_kinds(body_kinds())
	production_panel.production_changed.connect(_on_production_changed)
	production_panel.can_host = production_site   # no line offered where it would get no floor
	if sidebar and sidebar.automation_panel:
		sidebar.automation_panel.set_body_kinds(body_kinds())
		sidebar.automation_panel.set_launch_stock(_build_launch_stock())
		sidebar.automation_panel.automation_changed.connect(_on_automation_changed)
		sidebar.automation_panel.doctrine_changed.connect(_on_doctrine_changed)
	if timeline_panel:
		timeline_panel.star_focus_requested.connect(_on_timeline_star_focus)
	if sidebar:
		sidebar.achievements_opened.connect(_push_achievements)
	if sidebar and sidebar.compute_panel:
		sidebar.compute_panel.alloc_changed.connect(_on_compute_alloc_changed)
	if sidebar and sidebar.star_map:
		sidebar.star_map.colonize_requested.connect(_on_colonize_requested)
		sidebar.star_map.laser_requested.connect(_on_laser_requested)
		sidebar.star_map.berserker_requested.connect(_on_berserker_requested)
		sidebar.star_map.missile_requested.connect(_on_missile_requested)
		sidebar.star_map.fleet_requested.connect(_on_fleet_requested)
		sidebar.star_map.weapon_default_changed.connect(set_weapon_default)
		sidebar.star_map.probe_requested.connect(_on_probe_requested)
		sidebar.star_map.vn_probe_requested.connect(_on_vn_probe_requested)
		sidebar.star_map.message_requested.connect(_on_message_requested)
		sidebar.star_map.trade_requested.connect(func(star: String) -> void: _trade_panel.open(star))
		# The info box offers a colony's own lineage data; Game is the authority for both halves
		# and pushes the answer back, so the panel never shows an offer it would refuse.
		sidebar.star_map.lineage_requested.connect(_on_lineage_requested)
		sidebar.star_map.lineage_direct_requested.connect(_on_lineage_direct_requested)
		sidebar.star_map.star_selected.connect(_on_star_selected_info)
		sidebar.star_map.thrust_aim_requested.connect(func(star: String) -> void:
			aim_star_thruster(star))
	politics_page.policy_changed.connect(_on_policy_changed)
	politics_page.factions_requested.connect(func(full: bool) -> void: _push_faction_report(full))
	politics_page.player_name_changed.connect(func(nm: String) -> void:
		set_player_faction_name(nm)
		_push_faction_report(false))
	game_over_screen.restart_requested.connect(_on_restart_requested)
	settings_menu.closed.connect(_on_settings_closed)

	_setup_star_sky()
	_setup_event_notifications()
	_setup_bar_backgrounds()
	_setup_resource_boxes()
	_setup_speed_buttons()
	_setup_realtime_clock()
	_setup_body_picker()
	_setup_planet_tabs()
	_restyle_menu_panels()
	SolarSystem.active_changed.connect(_on_orbits_toggled)   # orbits resume at the calendar's date

	if GameSession.should_load_on_start and GameSession.current_save_path != "":
		var path: String = GameSession.current_save_path
		# A file that is missing, truncated or not a save leaves nothing loaded, and the scene's
		# defaults are not a run: year 2026, no rosters, no research.  So a failed load starts a
		# new run instead, which also stops the autosave writing over the bad file.
		if not load_game(path):
			start_new_game()
			_announce("Save not loaded",
				"%s: not found or not a readable save. New run started in %d." % [
					path.get_file(), year],
				"load_failed")
	else:
		start_new_game()

	politics_page.load_policies(policies)
	_check_extinction_events()
	_check_population_splits()
	production_panel.refresh_recipes(_completed_research_map())
	_refresh_launch_access()   # hide Launches until Early Rocketry is researched
	_refresh_automation_access()   # hide Automation until Industrial AI is researched
	_refresh_stats()
	_update_hud()

# ── Planet-bar gating ─────────────────────────────────────────────────────────

## Cache the planet-bar buttons by body name (run once in _ready).
## Backing panels drawn behind the top bar and the sidebar button strip (plain HBox/
## VBox containers can't take a background stylebox), so those bars read clearly over
## the 3D scene.  They follow the bars' rects (set on layout + viewport resize).
var _top_bar_bg:  Panel = null
var _side_bar_bg: Panel = null
## Real-world clock shown on the right of the top bar.
var _realtime_label: Label = null

## Build one boxed readout per top-bar resource — a title over a current-amount line over the
## accumulation (rate) line — replacing the old single packed label.  Populated by _update_hud.
## Width a readout will never go below, so the four stay legible on a narrow window. Above it
## they share the row equally; this only ever sets the floor.
const RES_BOX_MIN_W: float = 132.0

func _setup_resource_boxes() -> void:
	var top_bar := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer") as HBoxContainer
	if top_bar == null:
		return
	if science_label:
		science_label.hide()   # its readout is now split across the per-resource boxes below
	# One row that takes all the space left over after the clock and the speed buttons, with the
	# four readouts sharing it equally. Added straight to the top bar they packed together against
	# the speed buttons and left the right half of the bar empty.
	_res_row = HBoxContainer.new()
	_res_row.name = "ResourceRow"
	_res_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_row.add_theme_constant_override("separation", 0)
	top_bar.add_child(_res_row)
	for spec: Array in [["minerals", "Matter"], ["energy", "Energy"],
			["compute", "Compute"], ["heat", "Heat"]]:
		_res_row.add_child(_make_res_box(str(spec[0]), str(spec[1])))

## One resource box: a PanelContainer holding a dim title, the current amount, and (underneath)
## its accumulation rate.  Stores the value/rate labels in _res_boxes[key] for _update_hud.
func _make_res_box(key: String, title: String) -> Control:
	# A MarginContainer, not a PanelContainer: the latter paints the theme's `panel` stylebox, and
	# four of those in a row read as four sunken boxes bolted onto a bar that is already a panel.
	# Nothing here draws a background; the bar behind it is the surface.
	var box := MarginContainer.new()
	box.custom_minimum_size = Vector2(RES_BOX_MIN_W, 0)
	# Equal share of the row, and every box has the same minimum and the same (default) stretch
	# ratio — so the four are always the same width as each other, wherever the row ends up.
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("margin_left", 8)
	box.add_theme_constant_override("margin_right", 8)
	box.add_theme_constant_override("margin_top", 2)
	box.add_theme_constant_override("margin_bottom", 2)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	box.add_child(col)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 10)
	t.add_theme_color_override("font_color", UIPalette.HEADER)
	_pin_label_width(t)
	col.add_child(t)
	var value := Label.new()
	value.text = "—"
	value.add_theme_font_size_override("font_size", 13)
	_pin_label_width(value)
	col.add_child(value)
	var rate := Label.new()
	rate.text = ""
	rate.add_theme_font_size_override("font_size", 10)
	rate.add_theme_color_override("font_color", UIPalette.GOOD)
	_pin_label_width(rate)
	col.add_child(rate)
	_res_boxes[key] = {"value": value, "rate": rate}
	return box

## Stop a label's TEXT from deciding how wide its box is.
##
## A Label reports a minimum size big enough for its whole string, and a container honours it —
## so "9.4 TJ / 301.0 TJ" made the Energy readout wider than the other three, and every readout
## jumped sideways whenever a figure crossed into another SI prefix. The numbers here change
## constantly and by nature change width, which is exactly the thing a bar across the top of the
## screen must not do.
##
## clip_text drops the text from the minimum-size calculation; the ellipsis is what the player
## sees in the rare case a figure genuinely will not fit.
func _pin_label_width(l: Label) -> void:
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

## Push text into a resource box; an empty rate hides the accumulation line (for rate-only or
## instantaneous readouts like Compute and Heat).
func _set_res_box(key: String, value_text: String, rate_text: String) -> void:
	if not _res_boxes.has(key):
		return
	var b: Dictionary = _res_boxes[key]
	(b["value"] as Label).text = value_text
	var rl: Label = b["rate"]
	rl.text = rate_text
	rl.visible = rate_text != ""

## Add a wall-clock readout to the right end of the top bar (updated in _process).
func _setup_realtime_clock() -> void:
	var top_bar := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer") as Control
	if top_bar == null:
		return
	# A fixed gap, not an expanding one. The resource row expands now, so a second expander here
	# would split the leftover space with it and leave the four readouts bunched in the middle of
	# the bar with a gap beside them — which is the layout this replaced.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(16, 0)
	top_bar.add_child(spacer)
	_realtime_label = Label.new()
	_realtime_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_realtime_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_realtime_label.custom_minimum_size = Vector2(96, 0)
	_realtime_label.add_theme_color_override("font_color", UIPalette.TEXT)
	top_bar.add_child(_realtime_label)
	# Small trailing spacer so the clock sits a little left of the top-bar's right edge.
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(8, 0)
	top_bar.add_child(pad)
	_update_realtime_clock()

## Let a fast-mode frame count the real time it took, up to FAST_FRAME_MAX_SECONDS, and give the
## day-by-day clock the engine's own cap back.  It takes effect from the next frame's delta.
## The project has no physics, so the extra ticks this allows are empty steps.
func _sync_frame_time_cap() -> void:
	var steps: int = _normal_physics_steps
	if SolarSystem.seconds_per_day < FAST_THRESHOLD and not game_over:
		steps = maxi(steps, ceili(FAST_FRAME_MAX_SECONDS * float(Engine.physics_ticks_per_second)))
	if Engine.max_physics_steps_per_frame != steps:
		Engine.max_physics_steps_per_frame = steps

func _exit_tree() -> void:
	Engine.max_physics_steps_per_frame = _normal_physics_steps   # the menus run on the engine's own

func _update_realtime_clock() -> void:
	if _realtime_label == null:
		return
	var t: Dictionary = Time.get_time_dict_from_system()   # local {hour, minute, second}
	var h24: int = int(t.get("hour", 0))
	var minute: int = int(t.get("minute", 0))
	var suffix: String = "AM" if h24 < 12 else "PM"
	var h12: int = h24 % 12
	if h12 == 0:
		h12 = 12                                          # midnight/noon read as 12, not 0
	_realtime_label.text = "%d:%02d %s" % [h12, minute, suffix]

## Overlay that highlights the planet/moon/sun under the cursor with a white ring and
## focuses the camera on it when clicked.  Sits behind the UI so panels occlude the ring.
func _setup_body_picker() -> void:
	var picker: Control = load("res://body_picker.gd").new()
	$main_ui.add_child(picker)
	$main_ui.move_child(picker, 0)   # behind the bars/panels (they draw over it)

## Fold the planet-info page, build panel, and a new population-stats page into one tabbed
## panel.  The two existing scene panels are reparented as tab pages (their references stay
## valid); the TabContainer manages which is shown, and Game shows/hides the whole wrapper.
func _setup_planet_tabs() -> void:
	var tabs := TabContainer.new()
	tabs.name = "PlanetTabs"
	# Top-right, below the top bar (where the info page used to sit), sized for the build list.
	tabs.anchor_left = 1.0
	tabs.anchor_right = 1.0
	tabs.offset_left = -728.0
	tabs.offset_right = -8.0
	tabs.offset_top = 52.0
	tabs.offset_bottom = 732.0
	tabs.visible = false

	planet_info_page.get_parent().remove_child(planet_info_page)
	planet_info_page.name = "Info"
	tabs.add_child(planet_info_page)

	build_panel.get_parent().remove_child(build_panel)
	build_panel.name = "Infrastructure"
	tabs.add_child(build_panel)

	_population_page = load("res://PopulationStatsPage.gd").new()
	_population_page.name = "Population"
	_population_page.lineage_direct_requested.connect(_on_lineage_direct_requested)
	tabs.add_child(_population_page)

	_inventory_page = load("res://InventoryPage.gd").new()
	_inventory_page.name = "Inventory"
	_inventory_page.dump_requested.connect(_on_inventory_dump)
	_inventory_page.keep_requested.connect(_on_inventory_keep)
	tabs.add_child(_inventory_page)

	_extraction_page = load("res://ExtractionPage.gd").new()
	_extraction_page.name = "Extraction"
	_extraction_page.focus_changed.connect(_on_extraction_focus_changed)
	tabs.add_child(_extraction_page)

	# Manufacturing is now a per-body tab (no in-panel planet picker): it targets whichever
	# planet or moon the tabs are showing.
	production_panel.get_parent().remove_child(production_panel)
	production_panel.name = "Production"
	tabs.add_child(production_panel)
	_manufacturing_tab_index = production_panel.get_index()

	$main_ui.add_child(tabs)
	_planet_tabs = tabs
	tabs.tab_changed.connect(func(_i): _refresh_planet_tabs())
	# Swallow scroll-wheel over the tab bar so it doesn't zoom the 3-D camera behind the panel
	# (each content page already does the same in its own _gui_input).
	tabs.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index in [
				MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
				MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			tabs.accept_event())
	if sidebar:
		sidebar.planet_tabs = tabs   # so hide_all() can close the whole wrapper

## Repopulate whichever planet tab is currently active (called on select + tab switch).
func _refresh_planet_tabs() -> void:
	if _planet_tabs == null or not _planet_tabs.visible or current_planet == "":
		return
	if planet_info_page.visible:
		planet_info_page.set_planet_info(get_planet_data(current_planet))
	if build_panel.visible:
		build_panel.set_planet(current_planet, _get_catalog_for_display())
	if _population_page and _population_page.visible:
		_population_page.set_stats(_population_stats(current_planet))
		_population_page.set_lineage(population_lineage_state(current_planet))
		_push_evolution_population()
	if _inventory_page and _inventory_page.visible:
		_inventory_page.set_inventory(current_planet, get_planet_data(current_planet))
	# The throttled refresh in _process does not run while the game is paused, so a tab switch
	# is the only thing that brings this page up to date then.
	if _extraction_page and _extraction_page.visible:
		_extraction_page.set_extraction(current_planet, extraction_data(current_planet))
	if production_panel and production_panel.visible:
		production_panel.set_planet(current_planet)
		production_panel.set_mc_state(_last_mc_state)

## Population figures for the stats tab.
## Population stats for a SPECIFIC body.  The species population is one global pool, so it's
## distributed across inhabited worlds by their carrying-capacity share (uninhabited bodies —
## the Sun, un-colonised planets, moons — show zero).  Growth/life/happiness are species-wide.
## Per-world population stats for the population tab.  Each inhabited world tracks its OWN
## population (world_pop) growing toward its OWN carrying capacity; growth/happiness are
## computed from that world's headroom.  Uninhabited bodies report zero.
func _population_stats(body: String) -> Dictionary:
	var k: float = _world_capacity(body)
	var inhabited: bool = _is_inhabited(body)
	var pop: float = float(world_pop.get(body, 0.0)) if inhabited else 0.0
	var scale: float = _capacity_scale(body)
	return {
		"population":      pop,
		"capacity":        k,
		"natural_capacity":    _natural_capacity(body) * scale,
		"artificial_capacity": _artificial_capacity(body) * scale,
		"life_expectancy": _life_expectancy(),
		"growth":          _growth_rate_pct(pop, k, body),
		"happiness":       _happiness(pop, k),
		"inhabited":       inhabited,
	}

## What both halves of a world's carrying capacity are multiplied by in _world_capacity: the
## policies, what its own stock fits onto the ground, and how much of the ground is left.  The
## natural/built split is shown beside the total, so it has to be scaled the same way or the two
## parts do not add up to it — a disassembled Earth read ten billion natural against none at all.
func _capacity_scale(body: String) -> float:
	return _pop_cap_mult() * _stock_cap_mult(body) * _body_remaining_fraction(body)

## Push the per-capita rates the evolution panel reports: what one person eats, and how much
## built capacity one pair of hands can staff.  Civilisation-wide constants, not per-world
## figures — a lineage's intake and output do not depend on how many of them there are.
func _push_evolution_population() -> void:
	if evolution_ui == null or not evolution_ui.has_method("set_lineage_rates"):
		return
	evolution_ui.set_lineage_rates({
		"food_per_capita": FOOD_PER_CAPITA,
		# LABOR_PER_CAP is people per work-unit; its reciprocal is what one person can run.
		"work_per_capita": 1.0 / maxf(LABOR_PER_CAP, 1.0e-12),
		"automation":      _automation_factor(),
	})


## Every world that currently holds people: home + in-system colonies + interstellar colonies,
## minus any world that has gone (see _world_gone) — swallowed by the Sun or taken apart.  Earth
## is not exempt: a disassembled Earth listed here was shown as inhabited and kept being picked as
## an impact target.
func _inhabited_worlds() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	if not _world_gone(HOME_WORLD):
		out.append(HOME_WORLD)
		seen[HOME_WORLD] = true
	for cp in colonized_planets:
		if not _world_gone(str(cp)):
			out.append(str(cp))
			seen[str(cp)] = true
	for cs in colonized_stars:
		out.append(str(cs))   # interstellar — never engulfed by Sol
		seen[str(cs)] = true
	# Anywhere carrying built habitat holds people, whether or not there is a world under it.
	# This is what lets solar orbit be lived in: the habitat IS the place.  Checked against a set
	# rather than by scanning `out`, which grew with the colony count and made even assembling
	# the list of worlds cost more the more of them there were.
	for w: String in _cached_planet_hab:
		if float(_cached_planet_hab[w]) > 0.0 and not seen.has(w) and not _world_gone(w):
			out.append(w)
			seen[w] = true
	return out

## True if `body` is an inhabited world (has a tracked population) and has not gone.
func _is_inhabited(body: String) -> bool:
	if _world_gone(body):
		return false
	if float(_cached_planet_hab.get(body, 0.0)) > 0.0:
		return true      # built habitat is a home regardless of what it orbits
	return body == HOME_WORLD or colonized_planets.has(body) or _col_star_set.has(body)

## Sum of all worlds' populations — the global headcount used everywhere `current_population`
## is read (compute rate, labour, HUD…).
func _total_population() -> float:
	var t: float = 0.0
	for w: String in world_pop:
		t += float(world_pop[w])
	return t

## Population of the SOLAR SYSTEM alone — Earth and the in-system colonies.
##
## Only a fallback: `_pop_weighted_compute_sol` carries this (stock-weighted) across the
## population cycle, and this is read on the frames before the first cycle has closed. Driven off
## `_home_worlds()` for the reason `_player_item_count` is — it is the same dozen worlds, and
## walking `world_pop` would be fifteen thousand lookups to exclude all but twelve of them.
func _solar_population() -> float:
	var t: float = 0.0
	for w: String in _system_pop_worlds():
		t += float(world_pop.get(w, 0.0))
	return t

## The solar system's peopled worlds: the home worlds, and every body where built habitat stands
## without a settled world under it — solar orbit, or a moon of a world nobody has settled.
##
## Those are lived in (_inhabited_worlds lists them; an Orbital Habitat is "the only habitation
## that works in solar orbit"), and _update_population gives them their people.  They have to be
## fed and counted as hands too: walked off _home_worlds() alone, the Sun's habitats showed a
## capacity and a growth rate and their people neither ate nor worked.  Not added to
## _home_worlds() itself, whose stores, impact roll and item count are about settled worlds.
func _system_pop_worlds() -> Array:
	var out: Array = _home_worlds()
	for w: String in _cached_planet_hab:
		if float(_cached_planet_hab[w]) > 0.0 and world_pop.has(w) and not out.has(w) \
				and not _col_star_set.has(w) and not _world_gone(w):
			out.append(w)
	return out

## Give every habitat-only world in the solar system a population record, so the migrants that
## resettle an emptied world (_update_population) settle it too.  A world got one only from a
## colony ship, and solar orbit and an unsettled planet's moons are never colonised: their
## habitats sat empty for ever under a Population tab that showed them growing.
func _seat_habitat_worlds() -> void:
	for w: String in _cached_planet_hab:
		if float(_cached_planet_hab[w]) > 0.0 and not world_pop.has(w) \
				and not _col_star_set.has(w) and not _world_gone(w):
			world_pop[w] = 0.0

## Carrying capacity of a SINGLE world.  Earth = its (climate-limited) biosphere; an interstellar
## colony = a self-sufficient habitat; an in-system colony = a habitat limited by the life support
## (energy + minerals) its OWN infrastructure produces.
## What a world supports with NOTHING built on it.  Earth has a biosphere; essentially nowhere
## else does, which is the entire difficulty of living anywhere but here.
##
## Interstellar colonies are the exception, and only because they are abstracted: they are not
## simulated building by building, so their assumed self-built habitation is folded in here
## rather than left at zero and starved by a model that never gets to fill it.
func _natural_capacity(world: String) -> float:
	if world == "earth":
		return EARTH_NATURAL_K * _climate_capacity_factor()
	if _col_star_set.has(world):
		return COLONY_HABITAT_K
	return 0.0

## What has been BUILT to live in: colony domes on the ground, habitats in orbit.  On an
## in-system colony it is throttled by how well that world's own grid supplies life support —
## pressurised volume nobody can heat holds nobody.
func _artificial_capacity(world: String) -> float:
	var hab: float = float(_cached_planet_hab.get(world, 0.0))
	if hab <= 0.0:
		return 0.0
	# And only what its life support is fed: a habitat or dome short of power houses the share
	# of its draw it gets.  _cached_planet_hab itself stays what is standing, which is what says
	# the world is a home at all (_is_inhabited); a brownout empties it, it does not unlist it.
	hab = maxf(0.0, hab - _supply_shortfall("hab", world))
	if colonized_planets.has(world):
		return hab * clampf(_planet_power(world) / COLONY_FULL_POWER, 0.05, 1.0)
	return hab

func _world_capacity(world: String) -> float:
	# The overwhelming majority of worlds are interstellar colonies with nothing built on them,
	# and every one of those has exactly the same capacity: a self-sufficient habitat times the
	# policy multiplier.  It is the same answer the general path below gives — _natural_capacity
	# returns the habitat constant and _artificial_capacity returns zero for a world with no
	# entry — but reached with one lookup instead of three function calls, and with the roster
	# uncapped this runs thousands of times a frame.
	if _col_star_set.has(world) and not _cached_planet_hab.has(world):
		return COLONY_HABITAT_K * _pop_cap_mult() * _stock_cap_mult(world)
	# A world being taken apart holds fewer people as it goes, and none at all once it is in
	# orbit.  Nothing else has to kill anybody: capacity is a CEILING in _update_population, so
	# the population sheds down to whatever is left of the ground under it.
	return (_natural_capacity(world) + _artificial_capacity(world)) * _pop_cap_mult() \
		* _stock_cap_mult(world) * _body_remaining_fraction(world)


## What this world's own people do to its carrying capacity: a population spliced to eat less or
## to survive what the surface does fits more of itself onto the same ground.
##
## A lookup and two multiplies.  _update_population does not call this — it has the record and
## the realisation in hand already and folds the same figure in there — but every other caller
## (the stats page, the forecast, the colony panel) comes through _world_capacity, and all of
## them have to agree with the loop or the number the player reads is not the number growing.
func _stock_cap_mult(world: String) -> float:
	var st: Variant = _world_stock.get(world)
	if not (st is Dictionary):
		return 1.0
	var d: Dictionary = st
	# The empty key is most of the roster and is answered without a static call: _world_capacity
	# runs thousands of times a frame, and mults_for() on an unedited stock is a function call
	# and two hash lookups to be told the answer is one.
	var tkey: String = str(d.get("tkey", ""))
	if tkey == "":
		return 1.0
	var m: float = float(StockData.mults_for(tkey).get("capacity", 1.0))
	if m == 1.0:
		return 1.0
	var real: float = StockData.DIVERSITY_FLOOR + (1.0 - StockData.DIVERSITY_FLOOR) \
		* clampf(float(d.get("diversity", 1.0)), 0.0, 1.0)
	return maxf(1.0 + (m - 1.0) * real, 0.01)

## The policy multiplier on carrying capacity.  It is the same number for every world and changes
## only when a policy does, but _world_capacity is called once per inhabited world per frame and
## now that colonies are uncapped that is thousands of times — so it is worked out when the
## policies change and read from there afterwards.
func _pop_cap_mult() -> float:
	if _pop_cap_mult_cache < 0.0:
		_pop_cap_mult_cache = PoliticsData.pop_capacity_mult(policies)
	return _pop_cap_mult_cache

## A single planet's own energy output (W) from its buildings, with tech/policy multipliers.
## What a world's mines are ACTUALLY yielding: the production cache already counts only the
## switched-on copies.  Shared by get_planet_data and extraction_data so the two pages can
## never disagree about how much ground is being turned.
##
## Times _grid_ratio, as _accumulate_compounds is: a browned-out grid runs the hoists at the
## share of their draw it can carry, and a readout without it advertised full output while
## nothing was being dug.
func _planet_mine_rate(planet: String) -> float:
	if _prod_dirty:
		_recompute_production_cache()
	return float((_cached_planet_stats.get(planet, {}) as Dictionary).get("mine", 0.0)) \
		* (1.0 + ResearchTree.get_boost("matter_production")) * _policy_minerals_mult() * _grid_ratio

## What a world's grid is ACTUALLY putting out right now: always-on generation from the copies
## that are switched on, plus however much of its fuel-burning fleet is being fed, times the
## same tech and policy multipliers the global figure gets.
##
## The old version summed the nameplate rating of every standing building, so it ignored the
## Active slider, ignored whether a plant had any fuel, and changed only when something was
## built or demolished — which is exactly how it looked in the info panel: frozen.
func _planet_power(planet: String) -> float:
	if _prod_dirty:
		_recompute_production_cache()
	var st: Dictionary = _cached_planet_stats.get(planet, {})
	var energy: float = float(st.get("e_total", 0.0))
	var pfac: Dictionary = _fuel_factor.get(planet, {})
	for b_name: String in (_cached_planet_plants.get(planet, {}) as Dictionary):
		var rec: Dictionary = _cached_planet_plants[planet][b_name]
		energy += float(rec["energy"]) * clampf(float(pfac.get(b_name, 1.0)), 0.0, 1.0)
	# The Dyson swarm belongs to the Sun.
	#
	# Its output is not building production and never passed through the per-body roster, so the
	# Sun's panel read 0 W with a finished megastructure around it — the power was reaching the
	# grid through _bld_energy and simply had no body's name on it.  Added here, before the
	# boosts, because the global figure applies exactly these same two multipliers to it.
	#
	# This is a readout, not a second source: _combine_production adds _swarm_power() once, to
	# the global pool.  The only other caller, _artificial_capacity, asks about colonised
	# planets, and nothing colonises the Sun.
	if planet == "sun":
		energy += _swarm_power()
	return energy * (1.0 + ResearchTree.get_boost("energy_production")) * _policy_energy_mult()

## Instantaneous net growth rate (%/yr) for `world` at population `pop` and capacity `k`, at the
## rate _update_population grows it: the policies' multiplier and its own stock's.
func _growth_rate_pct(pop: float, k: float, world: String) -> float:
	if k <= 0.0:
		return 0.0
	var r: float = POP_GROWTH_PER_YEAR * PoliticsData.pop_growth_mult(policies) \
		* StockData.growth_mult_of(stock_of(world))
	return r * (1.0 - pop / k) * 100.0

## Happiness (0–100%) for a world with population `pop` and capacity `k`: comfortable with
## slack below capacity and good life expectancy; dragged down by crowding and existential risk.
func _happiness(pop: float, k: float) -> float:
	var strain: float = pop / maxf(k, 1.0)
	var comfort: float = clampf(1.0 - maxf(0.0, strain - 0.9) * 1.5, 0.0, 1.0)
	var life: float = clampf(_life_expectancy() / 85.0, 0.0, 1.0)
	var risk: float = ai_exposure()
	return clampf((0.55 * comfort + 0.45 * life) * (1.0 - 0.4 * risk), 0.0, 1.0) * 100.0

func _setup_bar_backgrounds() -> void:
	var canvas := $main_ui
	# Square. These two run into the window's own corners and into each other, and a 4px radius
	# on an edge that is flush with the screen reads as a nick out of the frame rather than as a
	# rounded panel. The menu panels are square too now, so the whole UI is one shape
	# (_restyle_menu_panels, PanelBackground.attach), and one colour (UIPalette.panel).
	var style := UIPalette.panel()

	_top_bar_bg = Panel.new()
	_top_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar_bg.add_theme_stylebox_override("panel", style)
	canvas.add_child(_top_bar_bg)
	canvas.move_child(_top_bar_bg, 0)   # behind the bars (and everything else in main_ui)

	_side_bar_bg = Panel.new()
	_side_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_bar_bg.add_theme_stylebox_override("panel", style.duplicate())
	canvas.add_child(_side_bar_bg)
	canvas.move_child(_side_bar_bg, 0)

	# Make room for the frame. VBoxContainer3 is anchored to the full rect, so the bars inside it
	# sit flush against the window edge — and the TimeBox and the sidebar buttons paint their own
	# opaque styleboxes there, straight over the border drawn at the same pixel. Insetting the
	# whole stack by the backing margin puts the content INSIDE the frame instead of on it.
	#
	# Left and top only: the bars' right and bottom edges are already clear, because the top bar's
	# children are left-aligned and the sidebar's buttons stop well short of the bottom, so the
	# backing is all that paints there.
	var frame := get_node_or_null("main_ui/VBoxContainer3") as Control
	if frame:
		frame.offset_left = BAR_BG_PAD.x
		frame.offset_top = BAR_BG_PAD.y

	# Land every full-area page's left border exactly ON the sidebar's right one, so the two
	# share a single line and the page reads as part of the same sheet rather than as a card
	# floating beside it.
	#
	# They are siblings of the button strip in an HBox, so what separates them is the
	# container's own separation — 4px from the default theme, while the strip's BACKING, which
	# is the thing carrying the border, hangs BAR_BG_PAD.x further right than the strip itself.
	# At 4 a page opened 2px INSIDE the sidebar's outline, drawn over the middle of it; at the
	# overhang exactly it would start one pixel past the outline, and now that every page draws
	# an outline of its own that would be two parallel lines a pixel apart. One less than the
	# overhang puts the page's own left border on the sidebar's right border, and since the
	# backings sit at index 0 the page is drawn over it: one line, in one colour.
	var pages := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer2") as Control
	if pages:
		pages.add_theme_constant_override("separation", int(BAR_BG_PAD.x) - 1)

	# Hold the first button off the top bar's border by the same gutter the strip keeps on either
	# side of it. The strip's top is exactly where that border ends, so the buttons began on it:
	# six pixels of air to their left and right, none above them.
	#
	# A VBoxContainer has nowhere to put a margin, so the gutter is a spacer child — and the
	# strip's own separation is already part of the gap that spacer makes, so only the
	# difference is added. The backing paints behind it, so this is chrome rather than a hole.
	var strip := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer2/sidebar") as Control
	if strip and strip.get_node_or_null("TopGutter") == null:
		var gutter := Control.new()
		gutter.name = "TopGutter"
		gutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gutter.custom_minimum_size = Vector2(0,
			maxf(0.0, BAR_BG_PAD.x - float(strip.get_theme_constant("separation"))))
		strip.add_child(gutter)
		strip.move_child(gutter, 0)

	var top_bar := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer") as Control
	var side_strip := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer2/sidebar") as Control
	if top_bar:
		top_bar.resized.connect(_layout_bar_backgrounds)
	if side_strip:
		side_strip.resized.connect(_layout_bar_backgrounds)
	get_viewport().size_changed.connect(_layout_bar_backgrounds)
	call_deferred("_layout_bar_backgrounds")   # after the first layout pass

## Breathing room between a bar's content and the border drawn around it.
const BAR_BG_PAD: Vector2 = Vector2(6, 4)

## Match each backing panel to its bar's current rect (with a small margin), HELD INSIDE THE
## VIEWPORT so the border is drawn on all four sides.
##
## The margin alone put most of the outline off the screen. Both bars sit flush against the
## window edge — the top bar spans the full width at y = 0, the sidebar runs down the left — so
## growing their rects by 6 x 4 moved the left, top and right edges of the top bar's panel, and
## the left and bottom edges of the sidebar's, past the edge of the viewport. What was left
## visible was the top bar's bottom border and the sidebar's right border: two lines through the
## middle of the screen rather than an outline around the chrome.
##
## Clamping is all it takes, because a StyleBoxFlat draws its border at the panel's own edges:
## pull the edge back onto the screen and the border comes with it.
##
## The seam between the two needs nothing. The sidebar's panel still reaches 4px up INTO the top
## bar's, and its top border is drawn there — but the top bar's backing is opaque and drawn
## after it (both were moved to index 0, which left the top bar second and therefore on top), so
## that line is covered and the two read as one L of chrome sharing a single edge.
func _layout_bar_backgrounds() -> void:
	var view := get_viewport().get_visible_rect()
	var top_bar := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer") as Control
	if _top_bar_bg and top_bar:
		_fit_bar_bg(_top_bar_bg, Rect2(top_bar.global_position, top_bar.size), view)
	var side_strip := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer2/sidebar") as Control
	if side_strip:
		_match_sidebar_to_clock(side_strip)
	if _side_bar_bg and side_strip:
		_fit_bar_bg(_side_bar_bg, Rect2(side_strip.global_position, side_strip.size), view)
	_layout_menu_panels()

## Make the sidebar buttons exactly as wide as the clock panel above them.
##
## The two are the only things in the top-left corner, they start at the same x, and anything
## other than the same width there reads as one of them having been mis-measured. Driven off the
## clock's measured rect rather than a second hard-coded number: TimeBox carries its own minimum
## width, and two constants that have to agree are two constants that will not.
##
## It is the BUTTONS that match, not the border around them: the strip was sized so its backing
## landed on the clock's right edge, which is the same alignment seen from the other side and
## left every button six pixels short of the box above it. The backing now hangs a gutter past
## them, the same gutter it keeps on their left, and the pages that meet that border follow it.
func _match_sidebar_to_clock(side_strip: Control) -> void:
	var clock := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer/TimeBox") as Control
	if clock == null:
		return
	var want: float = clock.size.x
	# Writing custom_minimum_size emits resized, which calls this again. Only write a real
	# change, or the two bounce off each other every frame.
	if want > 0.0 and absf(side_strip.custom_minimum_size.x - want) > 0.5:
		side_strip.custom_minimum_size.x = want

## Gap between a FLOATING panel and the chrome it sits inside: the planet panel hangs 8px off
## the right edge of the window, so it hangs 8px below the top bar too. The full-area pages are
## not floating — they are the other half of the sidebar and meet its border (see the separation
## set in _setup_bar_backgrounds).
const PLANET_PANEL_GAP: float = 8.0

## Sit the panels that float at the right of the screen below the top bar, by the same margin
## they keep from the right edge.
##
## The planet panel's top was a hard-coded offset of 52, from when the bar ended there. The
## bar's backing now reaches 58 — so the panel started four pixels INSIDE the chrome, tight
## against a border it was supposed to be clear of. Measured from the backing rather than from
## the bar, since the backing is what the player sees, and re-measured on every layout so a
## taller bar still pushes the panel down.
##
## The launch panel carried the same stale 52 and is positioned from the same line now. It opens
## beside the planet panel and the two were six pixels out of step, which on two panels that
## share an edge of the screen reads as one of them having slipped.
func _layout_menu_panels() -> void:
	if _top_bar_bg == null:
		return
	var top: float = _top_bar_bg.global_position.y + _top_bar_bg.size.y + PLANET_PANEL_GAP
	if _planet_tabs != null:
		# Height held, not the bottom edge: moving the top down must not shorten the panel.
		var height: float = _planet_tabs.offset_bottom - _planet_tabs.offset_top
		if absf(_planet_tabs.offset_top - top) > 0.5:
			_planet_tabs.offset_top = top
			_planet_tabs.offset_bottom = top + height
		_planet_tabs.offset_right = -PLANET_PANEL_GAP
	# The launch panel's bottom is anchored to the window, so only its top is placed: it grows
	# and shrinks with the window on its own.
	if launch_panel != null and absf(launch_panel.offset_top - top) > 0.5:
		launch_panel.offset_top = top

## Paint every menu panel in the palette, to match the chrome they open inside.
##
## A menu carries its backing one of three ways: a plain Control with a PanelBackground behind
## it (the palette's already, since that is where the palette came from), a PanelContainer, or
## the planet panel's TabContainer. The last two took theirs from Godot's DEFAULT theme — a
## translucent grey, rounded by 3px, with no border — so the planet panel and the launch panel
## were grey boxes you could read the asteroid belt through, sitting inside a square navy frame,
## while the pages one button away were opaque navy with a light outline.
##
## Only the colours and the corners are written. The margins come back untouched (see
## UIPalette.repaint), because the theme's stylebox is what spaces each panel's children and a
## fresh one would collapse the padding on every page at once.
##
## Only the pages that actually DRAW a panel are touched, because a plain Control draws nothing
## of its own: get_theme_stylebox on one hands back an error-pink fallback rather than null, so
## repainting it would write a box nobody renders and read like success. The three views that
## paint themselves in _draw — the star map, the galaxy map and the evolution tree — take their
## colour from UIPalette directly.
##
## A page gets the border; a page INSIDE one does not. The tab pages are given a CLEAR fill
## rather than the surface, because each one covers the tab container's content area exactly —
## painted, they hid the wrapper's outline behind themselves, and bordered they would have drawn
## that outline six times, once per tab. The wrapper behind them is what the player sees.
##
## Swept off the sidebar's own children rather than listed, so a page added later is painted
## without anything being remembered here; the tab pages are swept the same way, since each is
## its own panel inside the wrapper.
func _restyle_menu_panels() -> void:
	var outer: Array[Control] = []
	if sidebar:
		for n: Node in sidebar.get_children():
			# Everything in the HBox except the button strip itself is a page.
			if n is Control and str(n.name) != "sidebar":
				outer.append(n as Control)
	if _planet_tabs != null:
		outer.append(_planet_tabs)
	outer.append(launch_panel)
	for p: Control in outer:
		if p is PanelContainer or p is TabContainer or p is Panel:
			UIPalette.repaint(p, "panel", UIPalette.SURFACE, true)

	if _planet_tabs == null:
		return
	for n: Node in _planet_tabs.get_children():
		if n is Control:
			UIPalette.repaint(n as Control, "panel", UIPalette.CLEAR, false)
	# The tab buttons along the top. The open one is the page's own surface, so the two read as
	# one sheet with a notch in it; the shut ones are a step up, the same RAISED a box inside a
	# page is drawn in. Godot's default theme makes all three a grey that matches nothing else.
	UIPalette.repaint(_planet_tabs, "tab_selected", UIPalette.SURFACE, false)
	UIPalette.repaint(_planet_tabs, "tab_unselected", UIPalette.RAISED, false)
	UIPalette.repaint(_planet_tabs, "tab_hovered", UIPalette.RAISED, false)
	# ONE outline around the whole wrapper rather than two boxes stacked. The tab strip and the
	# page below it are drawn from separate styleboxes, so the strip carries the top, left and
	# right of the frame and the page carries the left, right and bottom; the seam where the two
	# meet is the one edge neither draws, and the open tab joins to its page across it. The
	# strip's stylebox is built rather than repainted: the default theme's is a StyleBoxEmpty,
	# which has nothing to recolour.
	var strip := UIPalette.panel()
	strip.border_width_bottom = 0
	_planet_tabs.add_theme_stylebox_override("tabbar_background", strip)
	var body := _planet_tabs.get_theme_stylebox("panel") as StyleBoxFlat
	if body != null:
		body.border_width_top = 0

## Place `bg` around `bar` with BAR_BG_PAD of margin, trimmed to whatever of that fits in `view`.
func _fit_bar_bg(bg: Panel, bar: Rect2, view: Rect2) -> void:
	var want: Rect2 = bar.grow_individual(BAR_BG_PAD.x, BAR_BG_PAD.y, BAR_BG_PAD.x, BAR_BG_PAD.y)
	var tl := Vector2(maxf(want.position.x, view.position.x), maxf(want.position.y, view.position.y))
	var br := Vector2(minf(want.end.x, view.end.x), minf(want.end.y, view.end.y))
	bg.global_position = tl
	bg.size = Vector2(maxf(br.x - tl.x, 0.0), maxf(br.y - tl.y, 0.0))

## Research node that unlocks spaceflight; the Launches sidebar button (and panel)
## stay hidden until it is researched.
const LAUNCH_UNLOCK_RESEARCH: String = "early_rocketry"
## Research that opens solar orbit as a place to build — the same node that unlocks the
## collectors, since the two only make sense together.
const SOLAR_ORBIT_RESEARCH: String = "space_power_infrastructure"

## Show the Launches button only once the player has reached Early Rocketry; keep
## the panel hidden (and closed) before then.
func _refresh_launch_access() -> void:
	var unlocked: bool = ResearchTree.is_unlocked(LAUNCH_UNLOCK_RESEARCH)
	if launches_button:
		launches_button.visible = unlocked
	if not unlocked and launch_panel and launch_panel.visible:
		launch_panel.hide()

## Research that unlocks the Automation panel (standing build/launch orders).
const AUTOMATION_UNLOCK_RESEARCH: String = "autonomous_factories"

## Reveal the Automation button only once Industrial AI is researched; keep it hidden
## (and the panel closed) before then.
func _refresh_automation_access() -> void:
	if sidebar:
		sidebar.set_automation_locked(not ResearchTree.is_unlocked(AUTOMATION_UNLOCK_RESEARCH))

func _spawn_satellite(origin_planet: Planet, target_planet: Planet, arrival: String,
		launch_id: int, flight_days: float = 60.0, flown_days: float = 0.0) -> void:
	var sat := Satellite.new()
	sat.name         = "Satellite_%d" % launch_id
	sat.arrival_mode = arrival
	$WorldRoot.add_child(sat)
	sat.begin_transfer(
		$WorldRoot/Planets/sun as Node3D,
		origin_planet,
		target_planet,
		flight_days,
		flown_days
	)
	_register_craft(launch_id, sat)

## A Solar Deployment craft: flies straight to its reserved swarm slot and removes
## itself on arrival (the swarm collector takes its place — see init_planets).
##
## Aimed at where that slot WILL BE when it gets there.  A swarm lane goes round in a week and a
## half, so a craft steered at the live slot spent its whole flight on an arc that swung round
## behind the lane; the lane turns by a constant angle per game-day, so leading it is exact.
func _spawn_swarm_satellite(origin_planet: Planet, slot_pos: Vector3, launch_id: int,
		flight_days: float, slot_index: int = -1, flown_days: float = 0.0) -> void:
	var sat := Satellite.new()
	sat.name            = "Satellite_%d" % launch_id
	sat.arrival_mode    = "swarm"
	sat.swarm_target_pos = slot_pos
	var planets := get_node_or_null("WorldRoot/Planets")
	if slot_index >= 0 and planets != null and planets.has_method("swarm_slot_world_pos"):
		sat.swarm_target_pos = planets.swarm_slot_world_pos(slot_index,
			maxf(0.0, flight_days - flown_days))
	$WorldRoot.add_child(sat)
	sat.begin_transfer(
		$WorldRoot/Planets/sun as Node3D,
		origin_planet,
		origin_planet,   # target planet unused in swarm mode; pass origin to stay valid
		flight_days,
		flown_days
	)
	_register_craft(launch_id, sat)

## A structure carrier: flies to the berth its cargo will occupy in the target's orbital lane and
## removes itself there, exactly as a Solar Deployment does at its swarm slot.  Without this the
## craft aims at the body's CENTRE — which, for the Sun, means flying into the star and climbing
## back out to park.
##
## A lane spreads its structures evenly, so reserving a berth means asking where the new one
## will sit once it is there: index `reserved` of `reserved + 1`.
##
## Taken ONCE, at launch, like every other arrival point.  This berth is the one destination in
## the game that cannot be led: a body's orbital lanes turn on a wall-clock delta scaled by the
## speed tier (Planet._update_infra), not on the calendar, so there is no answer to "where will
## it be in ninety days".  The craft therefore arrives at a point on the lane ring and the
## structure appears whereever the ring has turned to — which costs nothing to look at, because
## a lane's structures are identical and evenly spaced, so one berth is not distinguishable
## from another.  The alternative was a trajectory that visibly swung round for the whole
## flight, which is not a plan.
func _spawn_structure_carrier(origin_planet: Planet, target_planet: Planet, structure: String,
		launch_id: int, flight_days: float, reserved: int, flown_days: float = 0.0) -> void:
	var sat := Satellite.new()
	sat.name             = "Satellite_%d" % launch_id
	sat.arrival_mode     = "swarm"        # fly to a point, then make way for what was carried
	sat.swarm_target_pos = target_planet.infra_slot_world_pos(structure, reserved, reserved + 1)
	$WorldRoot.add_child(sat)
	sat.begin_transfer($WorldRoot/Planets/sun as Node3D, origin_planet, target_planet,
		flight_days, flown_days)
	_register_craft(launch_id, sat)


## Track a craft against its launch, and set it drawing (or not) the way the board currently is.
func _register_craft(launch_id: int, sat: Satellite) -> void:
	_launch_satellites[launch_id] = sat
	sat.set_board_visible(launch_panel != null and launch_panel.visible)
	sat.set_path_shown(launch_panel != null and launch_panel.visible
		and launch_id == _path_launch)
	# A lander and a swarm carrier free themselves at the far end, so the entry has to come out
	# on the craft's own say-so as well as on the launch's.
	sat.tree_exited.connect(func() -> void:
		if _launch_satellites.get(launch_id) == sat:
			_launch_satellites.erase(launch_id))


## The body a craft flies from or to, as the Planet its flight is planned against.
##
## A moon is a plain mesh under its planet (planet.gd _create_moons) with no orbit of its own for
## Satellite to lead, so a flight to or from one is drawn to or from the planet it circles.  It
## used to be looked up at "WorldRoot/Planets/<id>", where no moon is, and got no craft at all.
##
## A moon is accepted by name as well as by node: its mesh is made on its planet's first frame,
## and a save restoring a flight to it asks from inside Game._ready, before that.  Null for a
## body that is neither in the scene nor a moon the game knows.
func _craft_planet(id: String) -> Planet:
	if _is_moon(id):
		if _body_node(id) == null and not PlanetData.MOON_NAMES.has(id):
			return null
		return _body_node(_moon_parent(id)) as Planet
	return _body_node(id) as Planet


## The craft for a finished launch is gone, not parked.
##
## An "orbit" arrival used to settle into a tilted parking orbit and follow its target for the
## rest of the run, so every mission ever flown left a dot circling the world it arrived at -
## hundreds of them, by the time a civilisation is flying swarm collectors.  What a mission
## leaves behind is in the roster and on the planet: a delivered structure, a colony, a hold
## unloaded into a stockpile.  The vehicle is not.
func _free_launch_craft(launch_id: int) -> void:
	var sat: Variant = _launch_satellites.get(launch_id)
	_launch_satellites.erase(launch_id)
	if sat is Node and is_instance_valid(sat):
		(sat as Node).queue_free()
	if _path_launch == launch_id:
		_path_launch = -1


## Clear the sky: a new run, or a save loaded over this one.
func _clear_launch_craft() -> void:
	for id: int in _launch_satellites.keys():
		var sat: Variant = _launch_satellites[id]
		if sat is Node and is_instance_valid(sat):
			(sat as Node).queue_free()
	_launch_satellites.clear()
	_path_launch = -1


## The launch board opening and shutting.  Craft are drawn only while it is open: a mission in
## transit is something the player went to the board to look at, not scenery the solar system
## wears the rest of the time.
func _on_launch_board_toggled() -> void:
	if launch_panel != null and not launch_panel.visible:
		launch_panel.clear_launch_selection()   # which clears _path_launch through the signal
	_refresh_launch_craft()


## The flight the player has clicked in the list, or -1 when they have put it down.
func _on_launch_selected(launch_id: int) -> void:
	_path_launch = launch_id
	_refresh_launch_craft()


## Push the board's state onto every craft: drawn or not, and which one draws its plan.
func _refresh_launch_craft() -> void:
	var open: bool = launch_panel != null and launch_panel.visible
	for id: int in _launch_satellites:
		var sat := _launch_satellites[id] as Satellite
		if sat == null or not is_instance_valid(sat):
			continue
		sat.set_board_visible(open)
		sat.set_path_shown(open and id == _path_launch)


## Put a craft back in the air for every flight the save was written part-way through.
##
## Nothing was respawned before, so a reloaded game showed empty space where a dozen missions
## were in transit - and now that clicking a flight draws its path, there was nothing for the
## click to draw.
##
## What the save records is the schedule, not the sky: where the origin WAS on the departure
## date is not in it, so the arc is re-struck from where that body is now.  What that buys is
## the part that matters - the craft sits at the fraction of the flight the calendar says has
## been flown, and still arrives on the day the launch record says it does.
##
## The reserved slots are re-walked in launch order, exactly as they were handed out: two
## carriers in the air must not come back aiming at the same berth.
func _respawn_launch_craft() -> void:
	_clear_launch_craft()
	var swarm_next: int = swarm_panels()
	var berth_next: Dictionary = {}
	for l in active_launches:
		var launch: Dictionary = l
		if str(launch.get("status", "")) != "active":
			continue
		var origin_name: String = str(launch.get("origin", ""))
		var target_name: String = str(launch.get("target", ""))
		if origin_name == "" or target_name == "":
			continue
		var origin_planet: Planet = _craft_planet(origin_name)
		var target_planet: Planet = _craft_planet(target_name)
		if origin_planet == null or target_planet == null:
			continue   # a body the Sun has since swallowed, or a save from another layout

		var sy = launch.get("start_year", year)
		var sm: int = int(launch.get("start_month", 0))
		var sd: int = int(launch.get("start_day", 0))
		var total: float = maxf(1.0, _days_from(sy, sm, sd, launch.get("end_year", year),
			int(launch.get("end_month", 0)), int(launch.get("end_day", 0))))
		# Negative for a launch that has not departed yet: it goes back on its pad to wait.
		var flown: float = minf(_days_from(sy, sm, sd, year, month, day), total)

		var lid: int = int(launch.get("id", 0))
		var payload: int = int(launch.get("payload", 0))
		var structure: String = str(launch.get("structure", ""))
		if payload > 0:
			# The spawner leads the slot by the flight's remaining days itself; this is only
			# the fallback for a swarm renderer that is not up yet.
			_spawn_swarm_satellite(origin_planet, origin_planet.global_position, lid, total,
				swarm_next, flown)
			swarm_next += maxi(1, payload)
		elif structure != "":
			var key: String = target_name + "/" + structure
			var berth: int = int(berth_next.get(key, _standing_count(target_name, structure)))
			_spawn_structure_carrier(origin_planet, target_planet, structure, lid, total,
				berth, flown)
			berth_next[key] = berth + 1
		else:
			_spawn_satellite(origin_planet, target_planet, str(launch.get("arrival", "orbit")),
				lid, total, flown)


## How many of `structure` are standing at `body` right now - not counting what is still on
## its way there, which is what _reserved_structure_slot adds on top.
func _standing_count(body: String, structure: String) -> int:
	var n: int = 0
	for b in planet_buildings.get(body, []):
		if str(b) == structure:
			n += 1
	return n


## How many of `structure` are already standing at `body` or on their way there — the index the
## next delivery will take in the lane.
func _reserved_structure_slot(body: String, structure: String) -> int:
	var n: int = 0
	for b in planet_buildings.get(body, []):
		if str(b) == structure:
			n += 1
	for l in active_launches:
		if str(l.get("status", "")) == "active" and str(l.get("structure", "")) == structure \
				and str(l.get("target", "")) == body:
			n += 1
	return n


func _process(delta: float) -> void:
	_update_realtime_clock()   # wall clock ticks regardless of game pause/timescale
	_sync_frame_time_cap()

	# ── Drain one pending event notification per frame ────────────────────────
	if not _pending_event_notifications.is_empty():
		if settings_menu != null and not settings_menu.timeline_popups_enabled():
			# Discarded rather than held: the player turned the cards off, and a queue kept
			# across the setting would dump a century of them the moment it went back on.
			# Nothing is lost — _announce already put every one of these on the timeline.
			_pending_event_notifications.clear()
		else:
			# Bound the backlog: a deep-time flood (e.g. relativistic-missile alerts) could queue
			# faster than one-per-frame forever.  Keep only the most recent few popup cards — the
			# events still land on the (also-bounded) timeline; we just don't stack thousands of cards.
			if _pending_event_notifications.size() > 5:
				_pending_event_notifications = _pending_event_notifications.slice(-5)
			_show_event_card(_pending_event_notifications.pop_front())

	# ── Autosave timer (runs even while paused) ───────────────────────────────
	# Held while a warning is waiting on an answer.  By then the impact schedule has already moved
	# past the rock, and the warning itself is not saved, so a save taken now would reload with
	# the rock gone.  The timer keeps running and the save is taken once the warning is answered.
	if settings_menu and not game_over:
		var autosave_interval: int = settings_menu.get_autosave_seconds()
		if autosave_interval > 0:
			_autosave_accum += delta
			if _autosave_accum >= float(autosave_interval) and _pending_threat.is_empty():
				_autosave_accum = 0.0
				save_game()

	if SolarSystem.paused or SolarSystem.ui_paused or game_over:
		# The throttled refresh below is skipped while the clock is stopped, so a change marked
		# by the tick that stopped it (a strike threat pausing the game) is shown here, once.
		if _star_map_stale:
			refresh_star_map()
		return

	time_accum += delta
	var spd: float = SolarSystem.seconds_per_day

	if spd >= FAST_THRESHOLD:
		# ── Normal mode: advance day-by-day ───────────────────────────────────
		while time_accum >= spd and not game_over:
			time_accum -= spd
			advance_day()
	else:
		# ── Fast mode: skip months/days, advance whole years per frame ────────
		var secs_per_year: float = spd * 365.25
		if secs_per_year > 0.0 and time_accum >= secs_per_year:
			# Whole years, as an int while the clock is one: a float span past the threshold.
			var span: float = floorf(time_accum / secs_per_year)
			var years_to_add = int(span) if span < Years.FLOAT_AT else span
			if span >= 1.0:
				time_accum -= span * secs_per_year
				year = Years.add(year, years_to_add)
				month = 0
				day   = 0
				_update_timescale()
				_on_years_advanced_fast(years_to_add)

	if not game_over and spd > 0.0:
		# Game-days elapsed this frame.  ALL accumulation is driven by this rather
		# than real frame time, so production/consumption scale correctly with the
		# timescale: the same number of game-days yields the same resources whether
		# the player is at 1× or fast-forwarding through millions of years.
		var delta_days: float = delta / spd

		# INCOME BEFORE SPENDING.  What the frame draws on the stores and the reserve is paid out
		# of what they held plus what the frame itself brings in.  The draws used to come first,
		# on what the frame before had left: the reserve clamped to its cap and this frame's ore
		# not yet dug.  A frame could then spend at most a full reserve and the fuel already in
		# the bunker however many days it covered, so a long one starved — at 1e6× the
		# Disassembler ran 33 000 times slower per game-day than at 1×, Hydroponics got a fortieth
		# of their power with generation sixty-five times their draw, and coal plants idled while
		# the coal piled up behind them.  Credited first, a game-day yields the same at any speed.
		_frame_dug.clear()
		_frame_pool0 = float(ResearchTree.resources.get("minerals", 0.0))
		_accumulate_compounds(delta_days)   # this frame's ore and air, which the plants burn
		# Burn fuel next: it sets how much of the fuel-burning fleet is running, which
		# _get_total_production then folds into this slice's energy.
		_consume_fuel(delta_days)
		var production := _get_total_production()
		for resource in production:
			# The Matter pool is moved by the stores themselves — the mines mirror what they
			# actually dig (_extract_layer) — so production.minerals is a rate to show, not a sum
			# to add.  Added here as well, it counted every gram twice.
			if resource == "minerals":
				continue
			ResearchTree.resources[resource] = ResearchTree.resources.get(resource, 0.0) + production[resource] * delta_days
		_draw_life_support(delta_days)   # habitats, domes and powered farms: off generation first
		_charge_lasers()                 # the array's shots, before anything below can spend them
		_accumulate_emissions(delta_days)
		_process_production(delta_days)
		# Star work runs on what people and industry leave.  The same order the old one came to in
		# practice — the lifters drew the reserve the production lines had left the frame before —
		# but now within the frame, so it no longer depends on how long the frame is.
		_run_star_lifters(delta_days)
		_run_disassembly(delta_days)
		_run_husbandry(delta_days)
		_run_star_thrust(delta_days)
		_enforce_keep_limits()           # standing storage limits, after everything has deposited
		_process_construction(delta_days)
		_process_automation(delta_days)
		_accumulate_entropy(delta_days)   # heat shed to the cooling universe, dS = Q/T
		_advance_foresight(delta_days)    # each simulation's frontier, pushed by its own budget
		_check_thermal_labor_alerts()     # one-shot overheating / labour-shortage notices
		# Clamp energy to its storage cap; science is never capped.  Floor as well as cap: a
		# reserve can be emptied, never overdrawn.  Without this a grid running at a deficit drove
		# the pool arbitrarily negative and nothing that cost energy could ever be afforded again.
		#
		# Matter is NOT clamped here.  Its pool is the readout of what the stores hold, and clamping
		# the readout was all the cap ever did: the stores went on filling past it while the top
		# bar sat at the cap.  _enforce_matter_cap below keeps the stores themselves under it.
		if ResearchTree.resources.has("energy"):
			ResearchTree.resources["energy"] = clampf(float(ResearchTree.resources["energy"]),
				0.0, float(_cached_storage_caps.get("energy", 0.0)))
		# Evolve population on the same game-day clock.
		var pop_before: float = float(stats.get("current_population", 0))
		_update_population(delta_days)
		_consume_food(delta_days)        # grow first, then feed the result
		_enforce_matter_cap()            # after the larder has been eaten from
		var pop_after: float = float(stats.get("current_population", 0))
		# Births = replacement (deaths ≈ population ÷ life expectancy) + net growth.
		var life_exp: float = _life_expectancy()
		stats["life_expectancy"] = life_exp
		_people_ever_lived += pop_after * (delta_days / 365.25) / life_exp \
			+ maxf(0.0, pop_after - pop_before)
		_refresh_stats()
		statistics_page.set_stats(stats)
		# The politics page's risk row carries the LIVE exposure beside the settled one, so the
		# centuries between moving the alignment slider and the stock answering are visible.
		if politics_page and politics_page.visible:
			politics_page.set_live_risk(ai_exposure(), _ai_capability, _ai_understood)
		_update_hud()
		# Keep the star map's energy readout and roster live while it's open — THROTTLED, the
		# same way the panel refresh below is, and for a stronger reason.
		#
		# refresh_star_map() is a full rebuild: believed_colonies() duplicates the whole roster,
		# the cluster pass walks every cluster in the patch, and the faction map is rebuilt. At
		# four thousand colonies that measured 37 ms a push. And none of it is what makes a
		# flight move — each track carries its own window and the panel places it from
		# _flight_year, which its own _process advances every frame (see set_interstellar_state).
		#
		# So this was costing a full rebuild per frame to animate something that animates itself,
		# from the moment the player launched anything.
		if sidebar and sidebar.star_map and sidebar.star_map.visible:
			_star_map_accum += delta
			if _star_map_accum >= UI_REFRESH_SEC:
				_star_map_accum = 0.0
				refresh_star_map()

	# ── Throttled panel refresh (once per frame, capped at ~4 Hz) ────────────────
	# get_planet_data duplicates composition/inventory dictionaries and a BuildPanel rebuild
	# recreates its whole node tree — doing either every frame, or once per queued/completed
	# build, was the construction-time lag.  Coalesce roster changes into one rebuild per tick.
	_faction_refresh_accum += delta
	_faction_list_age += delta
	if _faction_refresh_accum >= FACTION_REFRESH_SEC:
		_faction_refresh_accum = 0.0
		if politics_page and politics_page.factions_visible():
			var with_list: bool = _faction_list_age >= FACTION_LIST_REFRESH_SEC
			_push_faction_report(with_list)
	_ui_refresh_accum += delta
	if _ui_refresh_accum >= UI_REFRESH_SEC:
		_ui_refresh_accum = 0.0
		# Only refresh the merged panel's ACTIVE tab, and only while it's open.
		if _planet_tabs and _planet_tabs.visible and current_planet != "":
			if planet_info_page.visible:
				planet_info_page.set_planet_info(get_planet_data(current_planet))
			elif build_panel.visible:
				if _build_ui_dirty:
					build_panel.apply_counts(_get_catalog_for_display())   # roster changed — patch in place
				else:
					build_panel.refresh_affordability(_build_cost_stockpiles())          # recolour only
				# The Active bar's green/red split tracks fuel supply, which moves on its own
				# without ever dirtying the roster.  Pushed every pass from the live factors
				# rather than rebuilding the catalogue, which is the expensive part.
				build_panel.refresh_supply(_fuel_factor.get(current_planet, {}))
			elif _population_page and _population_page.visible:
				_population_page.set_stats(_population_stats(current_planet))
				_population_page.set_lineage(population_lineage_state(current_planet))
				_push_evolution_population()
			elif _inventory_page and _inventory_page.visible:
				_inventory_page.set_inventory(current_planet, get_planet_data(current_planet))
			elif _extraction_page and _extraction_page.visible:
				_extraction_page.set_extraction(current_planet, extraction_data(current_planet))
			elif production_panel and production_panel.visible:
				production_panel.set_planet(current_planet)   # no-op if the body didn't change
		if sidebar and sidebar.compute_panel and sidebar.compute_panel.visible:
			refresh_compute_panel()
		# What the civilisation can see coming, on the timeline it is already looking at.
		# Here rather than on the year tick: the horizon moves with COMPUTE, which changes when
		# something is built, not when a year turns.
		if timeline_panel and timeline_panel.visible:
			timeline_panel.set_forecast_events(forecast_events())
		if launch_panel.visible:
			# The panel's live data — the date, where the planets are, what is in the hold and
			# what is in flight.  This used to sit in advance_day(), so in fast mode (where the
			# clock advances whole years and never ticks a day) the whole panel froze at whatever
			# it last showed.  UI belongs on the UI pass, not on the day tick.
			if _build_ui_dirty:
				launch_panel.set_launch_mods(_build_launch_mods_map())
				_push_colony_stock()
			launch_panel.set_game_date(Years.cal(year), month + 1, day + 1)
			launch_panel.set_orbital_state(_build_orbital_state())
			launch_panel.set_swarm_state(_build_satellite_stock(), swarm_panels(),
				_swarm_max(), swarm_room())
			launch_panel.set_launch_closures(launch_closures())
			# Built once: it now carries every world's whole inventory, and both panels want
			# the same map.
			var stock: Dictionary = _build_launch_stock()
			launch_panel.set_launch_stock(stock)
			if sidebar and sidebar.automation_panel:
				sidebar.automation_panel.set_launch_stock(stock)
			launch_panel.refresh_launches(_compute_launch_display_data())
		elif sidebar and sidebar.automation_panel and sidebar.automation_panel.visible:
			# What a standing Supply Run can be told to carry moves as the worlds dig and spend.
			sidebar.automation_panel.set_launch_stock(_build_launch_stock())
			sidebar.automation_panel.set_launch_closures(launch_closures(false))
			sidebar.automation_panel.set_build_closures(build_closures())
		if sidebar and sidebar.automation_panel and sidebar.automation_panel.visible:
			sidebar.automation_panel.set_route_status(supply_route_status())
		_build_ui_dirty = false

## The calendar as a real number: the integer year plus how far into it the date is.
##
## `year` only ticks on 31 December, so anything that interpolates against it moves in one-year
## jumps — a probe on a four-hundred-year flight sat still for a whole year of day-mode play and
## then hopped.  Fast mode hides this (it advances whole years a frame), which is why it only
## ever showed up on the slow rungs.
func year_continuous() -> float:
	var doy: int = day
	for m: int in range(mini(month, 12)):
		doy += days_per_month[m]
		if m == 1 and is_leap(year):
			doy += 1
	return float(year) + float(doy) / 365.25


## Bring the timeline up to date as it is opened.  The year and the forecast are otherwise only
## pushed while it is already showing, on the year tick and the UI pass, so a panel opened while
## paused — or for the first time after a load — showed the date it was last told.
func refresh_timeline_panel() -> void:
	if timeline_panel == null:
		return
	timeline_panel.set_current_year(year)
	timeline_panel.set_forecast_events(forecast_events())


func advance_day() -> void:
	day += 1

	var dim: int = days_per_month[month]
	if month == 1 and is_leap(year):
		dim = 29

	if day >= dim:
		day = 0
		month += 1
		if month >= 12:
			month = 0
			year = Years.add(year, 1)
			_advance_star_formation()
			_update_timescale()
			_refresh_stats()
			statistics_page.push_snapshot(year, stats)
			_last_snapshot_year = year
			_check_extinction_events()
			_check_population_splits()
			_advance_lineages(1.0)
			_advance_colony_economy(1.0)
			_advance_allegiance(1.0)
			_check_lineage_transfers()
			_check_interstellar_arrivals()
			_check_interstellar_attacks()
			_check_allied_strikes()
			_process_aliens()
			_update_regions()
			_advance_front(1.0)
			_check_incoming_attacks()
			_apply_doctrine()
			_apply_alliance_punishment()
			_check_probe_arrivals()
			_check_message_arrivals()
			_check_asteroid_impact()
			_check_pandemic()
			_check_nuclear_war()
			_check_ai_runaway()
			_check_achievements()
			_update_peaks()
			_push_observation_range()
			if timeline_panel and timeline_panel.visible:
				timeline_panel.set_current_year(year)

	_process_launch_arrivals()


## Land any in-system flights whose arrival date has passed.
##
## Called from BOTH clocks.  advance_day() does not run in fast mode, so a craft that lived
## only in that loop stayed in flight forever once the player passed 1000x - which is exactly
## the speed they reach for after despatching a star lifter and waiting for the Sun to answer.
func _process_launch_arrivals() -> void:
	var any_completed := false
	for launch in active_launches:
		if launch["status"] == "active":
			if _days_from(launch["end_year"], int(launch["end_month"]), int(launch["end_day"]),
					year, month, day) >= 0.0:
				launch["status"] = "completed"
				_free_launch_craft(int(launch.get("id", -1)))
				# Not at the press of the button: a launch that never arrives is not a step.
				grant_achievement("small_step")
				any_completed = true
				var m_target: String = launch.get("target", "")
				# The world was taken apart or swallowed while the craft was on its way.  The
				# request path refuses a dead target, so this is a flight that was already out.
				var m_gone: bool = m_target != "" and _world_gone(m_target)
				# Supply Run: the hold is emptied into the destination's stockpile.  The goods
				# left the origin at launch, so this is the other half of a transfer already
				# paid for — nothing is created here.  With the destination gone the hold goes
				# back where it came from, not into the store of a world nobody can reach.
				var hold: Dictionary = launch.get("cargo", {})
				var unload_at: String = m_target
				if m_gone:
					unload_at = _cargo_home(str(launch.get("origin", HOME_WORLD)))
				if not hold.is_empty() and unload_at != "":
					var landed: float = 0.0
					for res: String in hold:
						var amt: float = maxf(0.0, float(hold[res]))
						if amt > 0.0:
							_add_stockpile(res, amt, unload_at)
							landed += amt
					if landed > 0.0 and m_gone:
						_announce("Supply run returned",
							"%s no longer exists. %s of cargo is unloaded at %s." % [
								_body_display_name(m_target), Units.format_si(landed, "g"),
								_body_display_name(unload_at)],
							"supply_%s_%d" % [m_target, int(launch.get("id", 0))])
					elif landed > 0.0:
						_announce("Supply run delivered",
							"%s of cargo is unloaded at %s." % [
								Units.format_si(landed, "g"), _body_display_name(m_target)],
							"supply_%s_%d" % [m_target, int(launch.get("id", 0))])
				if launch["mission"] == "Colony Ship" and m_gone:
					_announce("No colony founded",
						"%s no longer exists. The Colony Ship has nowhere to land." % _body_display_name(m_target),
						"colony_gone_%s_%d" % [m_target, int(launch.get("id", 0))])
				elif launch["mission"] == "Colony Ship":
					var target: String = m_target
					# HOME_WORLD excluded as well as the already-settled: the request path
					# refuses this mission now, but a flight already in the air when a save
					# was written still lands here.
					if target != "" and target != HOME_WORLD \
							and not colonized_planets.has(target):
						colonized_planets.append(target)
						_colonized_year[target]   = year
						_colony_parent[target]    = str(launch.get("origin", "earth"))
						# The settlers are drawn from the origin world, so what they ARE is
						# decided there; the standing order only says how many go and what they
						# were selected for.  Recorded before the threshold below, which depends
						# on it.  The order is the one the ship took aboard at launch; a flight
						# saved before launches carried one founds under the order standing now.
						var st: Dictionary = _settle_stock(target, _colony_parent[target],
							launch.get("colony_stock", null))
						_split_thresholds[target] = _stock_split_threshold(target, st)
						_establish_colony_base(target)
						print("[Game] Colony established on %s from %s as %s (split in ~%d yrs)" % [
							target.capitalize(), _colony_parent[target],
							StockData.describe(st), _split_thresholds[target]
						])
				# A prefabricated structure arrives assembled and joins the target's roster.
				var arrived: String = str(launch.get("structure", ""))
				if arrived != "":
					if not planet_buildings.has(m_target):
						planet_buildings[m_target] = []
					planet_buildings[m_target].append(arrived)
					_mark_prod_dirty(m_target)
					_build_ui_dirty = true
					_announce("%s delivered" % arrived,
						"The carrier has arrived at %s and its %s is on station." % [
							_body_display_name(m_target), arrived],
						"structure_%d" % int(launch.get("id", 0)))

				# Solar Satellites arrive at the Sun and join the Dyson swarm.
				var payload: int = int(launch.get("payload", 0))
				if payload > 0:
					solar_satellites_deployed = clampi(
						solar_satellites_deployed + payload, 0, _swarm_max() - _swarm_built())
					_pending_swarm = maxi(0, _pending_swarm - payload)
					# Unnamed on purpose: a panel landing changes _swarm_power, which is a
					# term in the grid total rather than any one world's roster.
					_mark_prod_dirty()   # swarm now beams back more power
	if any_completed:
		# Drop finished missions so active_launches stays bounded (it would otherwise
		# grow without limit across deep time) and the panel shows only in-flight craft.
		var still: Array = []
		for l in active_launches:
			if l["status"] == "active":
				still.append(l)
		active_launches = still
		_check_population_splits()

## Populate _bdef_cache from the full levelled catalogue (called once in _ready).
func _init_building_cache() -> void:
	_bdef_cache.clear()
	for b: Dictionary in BuildingData.all():
		# Structural mass — the tonnage of the thing — cached once so the upkeep pass never has
		# to re-add a bill of materials.  Maintenance scales with how much building there is.
		var mass: float = 0.0
		for res: String in (b.get("cost", {}) as Dictionary):
			if res not in Units.NON_MASS_KEYS:
				mass += float(b["cost"][res])
		b["_mass"] = mass
		b["_upkeep"] = mass * UPKEEP_J_PER_GRAM 			* float(UPKEEP_CATEGORY_MULT.get(str(b.get("category", "")), 1.0))
		_bdef_cache[b["name"]] = b
	# Recipe lookups too, so _process_production doesn't linear-scan the recipe list twice
	# per job every frame (that scan was the frame-rate drag while production was running).
	_recipe_cache.clear()
	for r: Dictionary in RecipeData.RECIPES:
		_recipe_cache[r["name"]] = r

# ── Star clusters ─────────────────────────────────────────────────────────────
#
# A cluster is NOT a star, and the game should stop pretending it is.  It is a Voronoi territory
# of the home tile holding thousands of stars, too far to resolve one by one: it is settled a
# share at a time (cluster_colonized), and it is inhabited a share at a time too.
#
# That distinction decides what may be done to one.  There is no counterparty to trade with or
# ally to — "the cluster" is not a polity, it is a volume of space containing many — so those
# actions are refused rather than quietly doing something meaningless.  Weapons, by contrast,
# work fine on a volume: they just hit a share of it rather than a system.

## Share of each cluster's stars held by somebody else.  Seeded from the setup screen's choice of
## how crowded the sky is, and reduced by anything the player does about it.
var cluster_aliens: Dictionary = {}

## How dense the neighbours are against the canon rate, from the setup screen.  "Alone" is zero
## and puts nobody in any cluster; "Crowded" is a shade under twice the standard sky.
const CANON_NEIGHBOURS: float = 6.0

func alien_density_scale() -> float:
	return maxf(float(setup_neighbours_total), 0.0) / CANON_NEIGHBOURS


## Whether a name is a cluster rather than a star.
func is_cluster(star_name: String) -> bool:
	return bool(_star_lookup(star_name).get("is_cluster", false))


## The share of a cluster's stars that somebody else holds.
##
## Derived once from the canon civilisation density over the cluster's own territory — the same
## 6-per-4.1e8 ly^3 the rest of the sky uses — scaled by how crowded the player asked the galaxy
## to be.  Stored after that because weapons change it.
func cluster_alien_share(cluster_name: String) -> float:
	if cluster_aliens.has(cluster_name):
		return clampf(float(cluster_aliens[cluster_name]), 0.0, 1.0)
	var rec: Dictionary = _star_lookup(cluster_name)
	if not bool(rec.get("is_cluster", false)) or bool(rec.get("is_home", false)):
		return 0.0
	var stars: float = maxf(float(rec.get("stars", 0.0)), 1.0)
	var vol: float = maxf(float(rec.get("volume", 0.0)), 0.0)
	var civs: float = vol * StarChunks.CIV_PER_LY3 * alien_density_scale()
	# A little variation between clusters so they are not all the same figure, but anchored on
	# the density rather than invented: one cluster is a richer prize than its neighbour.
	civs *= _roll_range("cluster_aliens", 0.5, 1.6, cluster_name.hash())
	var share: float = clampf(civs / stars, 0.0, 1.0)
	cluster_aliens[cluster_name] = share
	return share


## Stars in a cluster held by somebody else, as a count.
func cluster_alien_stars(cluster_name: String) -> float:
	var rec: Dictionary = _star_lookup(cluster_name)
	return maxf(float(rec.get("stars", 0.0)), 0.0) * cluster_alien_share(cluster_name)


## Take `frac` of a cluster's inhabited stars out of it, and report how many that was.
func _cluster_lose_aliens(cluster_name: String, frac: float) -> float:
	var before: float = cluster_alien_stars(cluster_name)
	var share: float = cluster_alien_share(cluster_name)
	cluster_aliens[cluster_name] = clampf(share * (1.0 - clampf(frac, 0.0, 1.0)), 0.0, 1.0)
	return maxf(0.0, before - cluster_alien_stars(cluster_name))


# ── Forecasting ───────────────────────────────────────────────────────────────
#
# Compute buys FORESIGHT: how many years ahead the civilisation can say what is coming.
#
# It is worth anything at all only because the catastrophe schedule is deterministic (see
# "Repeatable rolls" below).  Every scheduled year, every target and every severity is a pure
# function of (galaxy_seed, tag, year), so a forecast is not a guess dressed up as one — it is
# the same arithmetic the year itself will do, run early.  Before the rolls were made
# repeatable this could not have been built honestly at all: the answer did not exist yet.
#
# The cost of horizon rises as its SQUARE.  Chaos is the reason: prediction error grows
# exponentially, so each further year demands disproportionately more precision, and past the
# system's Lyapunov time no amount of computing helps at all — which is where the hard cap
# below comes from rather than from a balance decision.
#
# The exponent is 2 rather than something steeper because of the range it has to span.  A
# civilisation's compute runs from about 1e26 FLOP/s at the opening to perhaps 1e31 once the
# galaxy is settled — five orders of magnitude.  Cost exponential in the horizon would make the
# horizon LINEAR in the logarithm of compute, which across five orders means it arrives almost
# complete at the start or not until the very end; squared cost keeps it growing steadily the
# whole way, and keeps a deliberate investment in compute buildings worth making.

## What compute can be spent on: one simulation per catastrophe the forecast models, plus the
## tree.  Each is budgeted separately, because looking for rocks and looking for plagues are not
## the same calculation and a civilisation can be good at one and blind to the other.
const FORECAST_TRACKS: Array = ["asteroid", "pandemic", "nuclear"]
const COMPUTE_TRACKS:  Array = ["asteroid", "pandemic", "nuclear", "science"]

# ── Research efficiency ──────────────────────────────────────────────────────
#
# Compute is a RATE OF THOUGHT; science is what comes out of pointing it at a problem.  How much
# comes out per FLOP is the efficiency, and it is not the same for the two kinds of thinker.
#
# This replaced a single "research_speed" boost that multiplied the civilisation's whole compute
# pool.  That was wrong twice over: a better transistor made human beings think faster, and the
# extra thinking went to forecasting and every other simulation as well as to the tree, so a
# research technology silently improved asteroid prediction.  The budget is what gets multiplied
# now, and only the research budget.
#
# A machine starts WORSE than a person: a data centre is a very fast idiot, and most of what it
# can be told to do is not science.  Machine learning is the line that closes the gap and then
# passes it: with the chip lane in hand a machine is at 0.85, and the FIRST machine-learning
# pass takes it to 1.20 — past a person.  From there the civilisation's research is something
# its machines do, with the people helping, and five passes end at 2.60 against a human 1.12.
# That crossover is the point of having two numbers instead of one.
const HUMAN_RESEARCH_EFFICIENCY: float = 1.0
const AI_RESEARCH_EFFICIENCY:    float = 0.25

## Science per unit of compute from the population's own thinking.
func human_research_efficiency() -> float:
	return maxf(HUMAN_RESEARCH_EFFICIENCY
		+ ResearchTree.get_boost("human_research_efficiency"), 0.0)

## Science per unit of compute from the machines built for it.
func ai_research_efficiency() -> float:
	return maxf(AI_RESEARCH_EFFICIENCY
		+ ResearchTree.get_boost("ai_research_efficiency"), 0.0)


## The two kinds of thinking the civilisation has, budgeted separately.
##
## `human` is the population's own: pop x whatever a mind is worth at the current evolution tier.
## `ai` is everything built for the purpose — labs, data centres, research hubs.  They are split
## because they are not substitutable in practice: one grows with how many people there are and
## the other with what has been built, and the player should be able to point the machines at the
## future while leaving the people on the tree, or the reverse.
const COMPUTE_POOLS: Array = ["human", "ai"]

## What each track is called and what its sight is worth, for the panel.  Here rather than in the
## panel so the names and the arithmetic cannot describe different things.
const COMPUTE_TRACK_LABELS: Dictionary = {
	"asteroid": "Impact prediction",
	"pandemic": "Epidemiological modelling",
	"nuclear":  "Strategic modelling",
	"science":  "Research",
}
const COMPUTE_TRACK_NOTES: Dictionary = {
	"asteroid": "Orbits of everything that crosses ours. Certain once seen — time enough to build a laser, or to move.",
	"pandemic": "Outbreak modelling. Gives the year and today's odds; less bioengineering, less AI autonomy or more worlds held move them.",
	"nuclear":  "Crisis modelling. Gives the year and today's odds; military spending, the reactor fleet and standing tension move them.",
	"science":  "The tree. Every FLOP pointed at a simulation is one not advancing it.",
}

## track -> {"human": weight, "ai": weight}.  WEIGHTS, not shares: a slider the player raises
## does not have to be paid for by hunting down another one, and a pool is divided in proportion
## to the weights pointed at it.  Shares are derived in compute_shares().
var compute_alloc: Dictionary = {}

## Legacy: the single forecast/research split this replaced.  Kept only so an old save can be
## migrated into compute_alloc on load — nothing reads it to decide anything.
var compute_forecast_share: float = 0.0

## forecast track -> the absolute YEAR its foresight reaches.
##
## Foresight is a stock, not a readout of the current budget.  Compute pushes this frontier
## outward and it stays there; what shrinks is the lead time, because the present keeps walking
## towards it.  Stop paying and the horizon closes at a year per year without anything having to
## take it away.
var foresight_frontier: Dictionary = {}

## Start a run (or a load that carries no allocation) with everything on the tree: that is what
## a 1945 civilisation does, and it is the state the forecast used to be in before any share was
## moved.
func _init_compute_alloc() -> void:
	compute_alloc = {}
	for t: String in COMPUTE_TRACKS:
		compute_alloc[t] = {"human": 1.0 if t == "science" else 0.0,
			"ai": 1.0 if t == "science" else 0.0}
	foresight_frontier = {}
	for t: String in FORECAST_TRACKS:
		foresight_frontier[t] = float(year)

## One pool's compute in FLOP/s.  Read off the production cache rather than recomputed, so this
## is the same arithmetic the grid is billed for.
func pool_compute(pool: String) -> float:
	if _prod_dirty:
		_recompute_production_cache()
	_combine_production()
	return _cached_compute_ai if pool == "ai" else _cached_compute_human

## How each pool is actually divided, as track -> {human, ai} fractions summing to 1 per pool.
##
## Weights are normalised, with two rules on top.  Before FORECAST_RESEARCH the forecast tracks
## get nothing at all — there is no machinery to look ahead with, and charging for it would be
## taking science away in exchange for nothing.  And science keeps at least
## (1 - FORECAST_MAX_SHARE) of every pool, so a civilisation that has pointed everything at the
## future still has enough left to build what answering it needs.
func compute_shares() -> Dictionary:
	var out: Dictionary = {}
	var forecasting: bool = ResearchTree.is_unlocked(FORECAST_RESEARCH)
	for t: String in COMPUTE_TRACKS:
		out[t] = {}
	for pool: String in COMPUTE_POOLS:
		var fsum: float = 0.0
		var sci: float = 0.0
		for t: String in COMPUTE_TRACKS:
			var w: float = maxf(float((compute_alloc.get(t, {}) as Dictionary).get(pool, 0.0)), 0.0)
			if t == "science":
				sci = w
			else:
				fsum += w
		if not forecasting or fsum <= 0.0:
			for t: String in COMPUTE_TRACKS:
				(out[t] as Dictionary)[pool] = 1.0 if t == "science" else 0.0
			continue
		var total: float = fsum + sci
		# Science's floor, then whatever is left is split between the simulations by weight.
		var sci_share: float = maxf(sci / total, 1.0 - FORECAST_MAX_SHARE)
		var rest: float = 1.0 - sci_share
		(out["science"] as Dictionary)[pool] = sci_share
		for t: String in FORECAST_TRACKS:
			var w: float = maxf(float((compute_alloc.get(t, {}) as Dictionary).get(pool, 0.0)), 0.0)
			(out[t] as Dictionary)[pool] = rest * w / fsum
	return out

## Compute pointed at one track, in FLOP/s, summed across both pools.
func track_compute(track: String) -> float:
	var sh: Dictionary = compute_shares().get(track, {})
	var t: float = 0.0
	for pool: String in COMPUTE_POOLS:
		t += pool_compute(pool) * float(sh.get(pool, 0.0))
	return t

## Compute currently pointed at the future, in FLOP/s — every simulation together.
func forecast_compute() -> float:
	var t: float = 0.0
	for k: String in FORECAST_TRACKS:
		t += track_compute(k)
	return t


## The most that may be diverted.  Not all of it: a civilisation that stopped thinking about
## anything but what is coming would never build what it needs to answer it.
const FORECAST_MAX_SHARE: float = 0.90

## What the civilisation has to know before it can forecast anything.  An existing node, not a
## new one: rigorous forecasting of complex systems is exactly what it describes.
const FORECAST_RESEARCH: String = "predictive_modeling"
## Compute at which the horizon is FORECAST_REF_YEARS — about what a 1945 civilisation thinks.
const FORECAST_REF_FLOPS: float = 3.0e26
## Horizon at that reference compute.  Enough to see the next nuclear crisis and nothing else.
const FORECAST_REF_YEARS: float = 50.0
## How the cost of horizon grows: compute goes as horizon to this power.
const FORECAST_COST_EXPONENT: float = 2.0
## Where foresight stops no matter what is spent — the system's Lyapunov time.  Beyond this the
## trajectories have diverged past recovering and the arithmetic is worthless.
const FORECAST_LYAPUNOV_YEARS: float = 5.0e6
## Stop walking a track after this many predicted events, so a long horizon over a short cadence
## cannot build an unbounded list.
const FORECAST_MAX_EVENTS: int = 24


## How far a budget's foresight settles if it is held steady, in years.
##
## The resting point of the accumulation below, and the same number the horizon used to be
## computed as directly: cost goes as the square of the horizon, so the horizon goes as the root
## of the compute.  Shown to the player as what a budget is working TOWARDS, which a stock that
## is still filling otherwise gives no way to read.
func forecast_equilibrium_years(track: String = "") -> float:
	if not ResearchTree.is_unlocked(FORECAST_RESEARCH):
		return 0.0
	var c: float = track_compute(track) if track != "" else forecast_compute()
	if c <= 0.0:
		return 0.0
	var h: float = FORECAST_REF_YEARS * pow(c / FORECAST_REF_FLOPS, 1.0 / FORECAST_COST_EXPONENT)
	return minf(h, FORECAST_LYAPUNOV_YEARS)

## Rate constant for pushing the frontier out, chosen so that holding a budget steady settles at
## exactly forecast_equilibrium_years() — the horizon this system had before it accumulated.
##
## From d(frontier)/dt = K.c/h², with the present advancing a year per year, h settles where
## K.c/h² = 1, i.e. h = sqrt(K.c).  Setting K = REF_YEARS²/REF_FLOPS makes that
## REF_YEARS.sqrt(c/REF_FLOPS), which is the old formula unchanged.
const FORESIGHT_K: float = (FORECAST_REF_YEARS * FORECAST_REF_YEARS) / FORECAST_REF_FLOPS
## Floor on h in the rate above, so a frontier sitting on the present does not divide by zero.
const FORESIGHT_MIN_HORIZON: float = 1.0
## The most modelled years the frontier can gain per year of work, however much is spent on it.
##
## Without this the h² denominator makes the opening of a run free: a frontier sitting on the
## present has nothing to divide by, so any serious budget reached its resting horizon inside a
## fortnight and foresight was an instantaneous readout of the budget again rather than something
## accumulated.  The model has to be integrated forward before it can say anything, and it
## integrates at a finite rate.
##
## 16 is a shape rather than a measurement: a horizon takes roughly a fifteenth of its own length
## to build up, so a few decades of sight is a couple of years' work and a ten-thousand-year
## frontier is a project of centuries, which is the right proportion for both ends of the run.
const FORESIGHT_MAX_RATE: float = 16.0

## How many years ahead the civilisation can currently see.  One track, or the furthest of them.
func forecast_horizon_years(track: String = "") -> float:
	if not ResearchTree.is_unlocked(FORECAST_RESEARCH):
		return 0.0
	if track == "":
		var m: float = 0.0
		for t: String in FORECAST_TRACKS:
			m = maxf(m, forecast_horizon_years(t))
		return m
	return clampf(float(foresight_frontier.get(track, float(year))) - float(year),
		0.0, FORECAST_LYAPUNOV_YEARS)

## Push each simulation's frontier outward by what its budget bought this slice.
##
## Called from the per-frame game-day block, so it runs in both time modes.  The frontier only
## ever moves FORWARD; the horizon shrinks because `year` advances underneath it, which is what
## makes a prediction get cheaper to hold as its date approaches and more expensive the further
## out it is pushed.
##
## One step is not allowed to carry a frontier past the equilibrium it was climbing towards.  In
## fast mode a slice can be millions of years wide, and a plain Euler step on a near-zero horizon
## would launch the frontier to the Lyapunov wall in a single frame.
func _advance_foresight(delta_days: float) -> void:
	if delta_days <= 0.0 or not ResearchTree.is_unlocked(FORECAST_RESEARCH):
		return
	var dt: float = delta_days / 365.25
	var now: float = float(year)
	for t: String in FORECAST_TRACKS:
		var front: float = maxf(float(foresight_frontier.get(t, now)), now)
		var c: float = track_compute(t)
		if c > 0.0:
			var h: float = front - now
			var settle: float = sqrt(FORESIGHT_K * c)
			var rate: float = minf(
				FORESIGHT_K * c / pow(maxf(h, FORESIGHT_MIN_HORIZON), 2.0), FORESIGHT_MAX_RATE)
			front += rate * dt
			# A single step may approach the resting horizon but never pass it.  In fast mode a
			# slice can be millions of years wide, and an unclamped step would put every frontier
			# on the Lyapunov wall in one frame.
			front = minf(front, now + maxf(h, settle))
		foresight_frontier[t] = clampf(front, now, now + FORECAST_LYAPUNOV_YEARS)


## The compute it would take to see `years` ahead — the inverse, for the readout.
func forecast_cost_flops(years: float) -> float:
	return FORECAST_REF_FLOPS * pow(maxf(years, 0.0) / FORECAST_REF_YEARS, FORECAST_COST_EXPONENT)


## What is coming, within the horizon.  [{ year, kind, title, desc, certain }], soonest first.
##
## The asteroid track is CERTAIN: its schedule and its consequences are settled arithmetic.  The
## plague and the war are not — their scheduled years are settled, but whether they actually
## happen is a roll against odds that move with what the player does.  Those are reported at
## today's odds and flagged, because a forecast that showed them as fate would be telling the
## player their own choices do not matter, which is the opposite of true.
func forecast_events() -> Array:
	var out: Array = []
	if forecast_horizon_years() <= 0.0:
		return out
	# Each simulation reaches as far as its OWN budget has pushed it, so a civilisation watching
	# for rocks and ignoring plagues sees exactly that: the sky out to the wall, and nothing
	# about the next outbreak.
	var until = Years.add(year, int(forecast_horizon_years("asteroid")))

	# ── Asteroids: scheduled, and they always land ──
	var y = _next_impact_year
	var gap_lo: int = _impact_gap_min()
	var gap_hi: int = _impact_gap_max()
	var guard: int = 0
	while y <= until and guard < FORECAST_MAX_EVENTS:
		guard += 1
		var targets: Array = _impact_targets()
		if targets.is_empty():
			break
		var tgt: String = str(targets[_roll_pick("impact_target", targets.size(), y)])
		var kill: float = _roll_range("impact_kill", 0.50, 0.85, y) / float(targets.size())
		out.append({
			"year": y, "kind": "asteroid", "certain": true,
			"id": "forecast_asteroid_%d" % y, "forecast": true, "category": "warning",
			# The figures as data, not only as prose: a caller checking the forecast against what
			# the year actually does has to be able to read what was claimed.
			"target": tgt, "kill_frac": kill,
			"title": "Projected impact: %s" % _body_display_name(tgt),
			"desc": "A mountain-sized body is on course for %s in year %s — %s from now. Projected loss %d%% of that world. Time enough to build an Orbital Laser, or to move." % [
				_body_display_name(tgt), TimelineCanvas.fmt_year(float(y)),
				Units.format_si(float(y - year), "yr"), int(round(kill * 100.0))],
		})
		# A gap the year is too large to tell apart is the end of what can be forecast.
		var y_next = Years.add(y, _roll_int("impact_schedule", gap_lo, gap_hi, y))
		if y_next == y:
			break
		y = y_next

	# ── Plague and war: scheduled, but only a chance each time ──
	for spec: Array in [
			["pandemic", "pandemic_fires", "pandemic_schedule", PANDEMIC_GAP_MIN, PANDEMIC_GAP_MAX,
				_next_pandemic_year, pandemic_probability(), "Projected outbreak",
				"An engineered plague is due in year %s (%s from now), and at today's odds (%d%%) this one breaks out. Less bioengineering, less AI autonomy, or more worlds held would change that."],
			["nuclear", "nuclear_fires", "nuclear_schedule", NUCLEAR_GAP_MIN, NUCLEAR_GAP_MAX,
				_next_nuclear_year, nuclear_probability(), "Projected exchange",
				"A strategic exchange is due in year %s (%s from now), and at today's odds (%d%%) it happens. Military spending, the reactor fleet and the standing tension all move that number."]]:
		var py = spec[5]
		var prob: float = float(spec[6])
		var pguard: int = 0
		var puntil = Years.add(year, int(forecast_horizon_years(str(spec[0]))))
		while py <= puntil and pguard < FORECAST_MAX_EVENTS:
			pguard += 1
			if prob > 0.0 and _roll(str(spec[1]), py) < prob:
				out.append({
					"year": py, "kind": str(spec[0]), "certain": false,
					"id": "forecast_%s_%d" % [str(spec[0]), py],
					"forecast": true, "category": "warning", "probability": prob,
					"title": str(spec[7]),
					"desc": str(spec[8]) % [TimelineCanvas.fmt_year(float(py)),
						Units.format_si(float(py - year), "yr"), int(round(prob * 100.0))],
				})
			var py_next = Years.add(py, _roll_int(str(spec[2]), int(spec[3]), int(spec[4]), py))
			if py_next == py:
				break
			py = py_next

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["year"]) < float(b["year"]))
	return out


# ── Repeatable rolls ──────────────────────────────────────────────────────────
#
# Anything the player could reload a save to re-roll is decided here rather than by the global
# RNG, so that reloading gives them the same answer instead of a fresh try.
#
# A roll is a pure function of (galaxy_seed, a tag naming the DECISION, a salt naming the
# OCCASION).  It is deliberately not a position in a random stream: a stream diverges the moment
# the player does anything that draws a different number of values from it, so a saved stream
# position would still hand them a different plague on the second attempt.  Derived this way, the
# year 2180 pandemic roll is the same number however the player reached 2180, however much they
# built on the way, and however many times they load that save.
#
# Salt with the YEAR for something that happens at a time, and with a NAME for something that is
# a property of a thing — a world's split date, a civilisation's founding epoch — which then
# never changes no matter when it is first asked for.  Two decisions taken on the same occasion
# must use different tags, or they will be perfectly correlated: whether the plague arrives and
# how hard it bites are separate rolls, not one number read twice.
#
# What is NOT here: galaxy_seed itself, which has to be unpredictable, and anything purely
# cosmetic.  Re-rolling the visual jitter on a star field costs the player nothing.

## Scratch generator for the rolls below.  One instance, re-seeded per roll — each roll sets the
## seed and takes a single value, so there is no stream to keep in step and nothing to save.
var _roll_rng := RandomNumberGenerator.new()


## Seed for one decision on one occasion.  Mixes like Polities._seed_for does: the same
## avalanche constants, so a one-bit change in the year or the tag moves the whole value.
## The salts are untyped because a year is one of them, and past an int's reach a year typed
## into an int arrives as the same number every year (see Years.salt).
func _roll_seed(tag: String, salt, salt2) -> int:
	var h: int = (galaxy_seed ^ tag.hash()) * 0x9E3779B1
	h = (h ^ (Years.salt(salt) * 0x85EBCA6B)) * 0xC2B2AE35
	h = (h ^ (Years.salt(salt2) * 0x27D4EB2F)) * 0x165667B1
	return absi(h) & 0x7FFFFFFF


## A repeatable roll in [0, 1).
func _roll(tag: String, salt = 0, salt2 = 0) -> float:
	_roll_rng.seed = _roll_seed(tag, salt, salt2)
	return _roll_rng.randf()


## A repeatable roll in [lo, hi).
func _roll_range(tag: String, lo: float, hi: float, salt = 0, salt2 = 0) -> float:
	return lo + (hi - lo) * _roll(tag, salt, salt2)


## A repeatable whole number in [lo, hi], inclusive at both ends like randi_range.
func _roll_int(tag: String, lo: int, hi: int, salt = 0, salt2 = 0) -> int:
	if hi <= lo:
		return lo
	return lo + int(_roll(tag, salt, salt2) * float(hi - lo + 1)) % (hi - lo + 1)


## A repeatable index into a list of `n` things.
func _roll_pick(tag: String, n: int, salt = 0, salt2 = 0) -> int:
	if n <= 1:
		return 0
	return mini(n - 1, int(_roll(tag, salt, salt2) * float(n)))


## O(1) building-def lookup via pre-built cache.
func _find_building_def(building_name: String) -> Dictionary:
	return _bdef_cache.get(building_name, {})

## Mark production cache stale.  Call whenever buildings, policies, or
## research change so the next _get_compute_rate / _get_total_production
## call recomputes from scratch.
## Say that the cached production sums are out of date, and — when it is only one world's
## roster that moved — which world.
##
## An unnamed planet means EVERY world, which is always the safe answer: passing a name is an
## optimisation, and a caller that does not bother still gets a correct rebuild.  That is
## deliberate, because the rosters are mutated in sixteen places and a scheme where forgetting
## one of them produced a wrong number rather than a slower one would not be worth having.
## _planet_contribution carries a second backstop for the same reason.
func _mark_prod_dirty(planet_name: String = "") -> void:
	_prod_dirty = true
	if planet_name == "":
		_prod_dirty_all = true
	else:
		_prod_dirty_set[planet_name] = true

# ── Storage capacity helpers ──────────────────────────────────────────────────

## Base storage granted to every planet that has been colonised (or Earth).
## Minerals is a mass, so it rides Units.MASS_SCALE; energy is in Joules and does not.
const _PLANET_BASE_STORAGE: Dictionary = {
	"minerals": 100_000.0 * Units.MASS_SCALE,
	"energy":   100_000.0 * Units.ENERGY_STORAGE_SCALE}

## A planet's roster as {building name → how many}, which is the form every sum over it wants.
##
## Taken from the production cache when that is warm, because it already built exactly this and
## the two must agree.  Otherwise counted here — which is what the first call of a run does,
## before anything has been summed.
##
## Warm means clean AND counted from the list the world holds now (_rec_is_roster).  The swarm's
## panel count, which every frame reads several times over, comes from here, so a stale answer
## is a wrong grid and a wrong sky rather than a slow one.
func _planet_tally(planet_name: String) -> Dictionary:
	if not _prod_dirty and _cached_planet_counts.has(planet_name) \
			and _rec_is_roster(planet_name, _prod_planet.get(planet_name, {})):
		return _cached_planet_counts[planet_name]
	var tally: Dictionary = {}
	for b_name in planet_buildings.get(planet_name, []):
		tally[b_name] = int(tally.get(b_name, 0)) + 1
	return tally

## Whether a world is granted the base storage allocation: Earth and the colonised planets,
## while they still exist.  The pool (_compute_storage_caps) and the per-world readout
## (_get_planet_storage_cap) both ask this, so the worlds' figures add up to the pool's — a
## readout that granted it to any buildable body showed solar orbit and every moon holding a
## base the pool never counted.
func _has_base_storage(planet_name: String) -> bool:
	if _world_gone(planet_name):
		return false
	return planet_name == HOME_WORLD or colonized_planets.has(planet_name)

## Returns the storage capacity this specific planet contributes to the global
## pool: base allocation (if colonised / Earth) + capacity from storage buildings.
func _get_planet_storage_cap(planet_name: String) -> Dictionary:
	var cap: Dictionary = _PLANET_BASE_STORAGE.duplicate() \
		if _has_base_storage(planet_name) \
		else {"minerals": 0.0, "energy": 0.0}
	_add_storage_of(cap, _planet_tally(planet_name), planet_name)
	return cap

## Add one world's storage buildings into `caps`, working per building KIND rather than per
## standing structure.
##
## Per instance this was the single most expensive thing in the production rebuild — 81 % of it
## at thirteen thousand buildings, more than the entire rest of the sweep — because every one of
## them paid two dictionary lookups, a default-dictionary allocation and a loop setup to answer
## a question about its TYPE.  A world holds thousands of structures and nine kinds of them.
##
## The main sweep had already learned this (see the tally in _recompute_production_cache); this
## function had not, and it walks the same rosters.
##
## Switched-on copies only, the rule every other capacity follows.  Counted standing, a depot
## idled with the Active slider shed its upkeep and kept its capacity, so idling every store
## was free.
func _add_storage_of(caps: Dictionary, tally: Dictionary, planet_name: String) -> void:
	var act_map: Dictionary = active_buildings.get(planet_name, {})
	for b_name: String in tally:
		var stor: Dictionary = (_bdef_cache.get(b_name, {}) as Dictionary).get("storage", {})
		if stor.is_empty():
			continue
		var standing: int = int(tally[b_name])
		var n: float = float(clampi(int(act_map.get(b_name, standing)), 0, standing))
		for resource: String in stor:
			if caps.has(resource):
				caps[resource] += float(stor[resource]) * n

## Global cap = sum of every planet's individual capacity.
##
## `counts` is the production rebuild's own tally, handed in so this does not re-derive what the
## caller has just built.  It is passed rather than read off _cached_planet_counts because the
## rebuild calls this while it is still marked dirty, and a tally is cheap to pass and awkward to
## reason about through a flag.
func _compute_storage_caps(counts: Dictionary = {}) -> Dictionary:
	var caps: Dictionary = {"minerals": 0.0, "energy": 0.0}
	# Earth and each colonised planet get a base allocation, as long as they exist.
	for pname: String in [HOME_WORLD] + colonized_planets:
		if not _has_base_storage(pname):
			continue
		for resource: String in caps:
			caps[resource] += _PLANET_BASE_STORAGE[resource]
	# Storage buildings on every planet with construction activity.
	for planet_name: String in planet_buildings:
		_add_storage_of(caps, counts[planet_name] if counts.has(planet_name) \
			else _planet_tally(planet_name), planet_name)
	return caps

## Everything one world contributes to the production sums, as a function of its own roster,
## what is switched on there, and the current solar factor.
##
## Split out so it can be CACHED per world.  The sweep over a roster is the only part of the
## rebuild that scales with how many structures exist, and a build, a demolish or a switch moves
## exactly one world while leaving the sum over all the others untouched.
##
## `roster` is stored with it as a backstop: a tally's counts must add up to the length of the
## list they came from, which is an O(kinds) check rather than an O(structures) one, so a
## mutation that never said it had happened is caught on the next rebuild instead of silently
## reusing a record for a roster that has moved on.
## Sunlight at a world as a fraction of what reaches Earth: the inverse square of its distance
## from the Sun.  A Solar Farm is rated at 1 AU, so this is what it collects anywhere else —
## Mercury 6.7×, Mars 0.43×, the belt 0.13×, Jupiter 0.037×, Neptune a nine-hundredth, the Kuiper
## belt (at Quaoar) about a nineteen-hundredth.
##
## A moon is lit as its planet is.  A body with no orbit on record (the Sun itself, a name a test
## made up) is lit as Earth, which is what every collector was before distance counted.
func _insolation_at(body: String) -> float:
	var host: String = _moon_parent(body) if _is_moon(body) else body
	var a: float = float((PlanetData.PLANETS.get(host, {}) as Dictionary).get("semi_major_axis_au", 0.0))
	if a <= 0.0:
		return 1.0
	var a_earth: float = float(PlanetData.PLANETS["earth"]["semi_major_axis_au"])
	return (a_earth / a) * (a_earth / a)

## `counted` is a tally already taken from the roster this world holds now, passed when only the
## light has moved since (see _recompute_production_cache).  Empty means count the roster here.
func _planet_contribution(planet_name: String, solar_factor: float,
		counted: Dictionary = {}) -> Dictionary:
	var pmc: float = 0.0
	var pfarm: float = 0.0
	var phab: float = 0.0
	var pranch: float = 0.0
	var compute:  float = 0.0
	var minerals: float = 0.0
	var energy:   float = 0.0
	var radiator: float = 0.0
	var beam_send: float = 0.0
	var beam_recv: float = 0.0
	var detection: float = 0.0
	var nuclear: float = 0.0
	var upkeep: float = 0.0
	var fuel: Dictionary = {}          # fuel → g/game-day
	var plants: Dictionary = {}        # building → {"energy", "fuel"}
	# building → {"farm", "hab", "ranch"}: the part of the three sums above that a structure with
	# a "consumption" block gives, which only counts for the share of its inputs that is met.
	var gated: Dictionary = {}
	# Tally the roster ONCE, then work per building TYPE.  A world holds thousands of
	# structures but only tens of kinds, so every per-building dictionary lookup below
	# happens once per kind instead of once per instance.
	var roster: Array = planet_buildings.get(planet_name, [])
	var tally: Dictionary = counted
	if tally.is_empty():
		for bn in roster:
			tally[bn] = int(tally.get(bn, 0)) + 1
	var act_map: Dictionary = active_buildings.get(planet_name, {})
	# The light at THIS world, which solar_factor (the Sun's output and the shades) leaves out.
	# It is fixed per world — the orbits do not move — so the cache's freshness test on
	# solar_factor alone still catches everything that changes it.
	var insol: float = _insolation_at(planet_name)
	# Everything below is roster-derived, so it is summed HERE (once per roster change)
	# rather than by re-walking thousands of buildings on every single frame.
	var st: Dictionary = {
		"mine": 0.0, "atmo": 0.0,        # extraction rates
		"co2_base": 0.0, "co2_fuel": {}, # emissions: always-on vs fuel-gated
		"e_total": 0.0, "e_dirty": 0.0,  # non-fuel energy, and how much of it emits
		"e_fuel_dirty": {},              # fuel-gated energy that emits, by building
		"compute": 0.0,                  # this world's building compute, active copies only
		"disasm": 0.0,                   # grams/day of this world being taken apart
	}
	for b_name: String in tally:
		var standing: int = int(tally[b_name])
		# Only SWITCHED-ON buildings produce, draw, burn, or vent.  Absent from the map means
		# all of them; a stored figure is clamped in case some were demolished since.
		var n: float = float(clampi(int(act_map.get(b_name, standing)), 0, standing))
		if n <= 0.0:
			continue
		var bdef: Dictionary = _bdef_cache.get(b_name, {})
		var prod: Dictionary = bdef.get("production", {})
		compute  += (prod.get("compute",  0.0) as float) * n
		st["compute"] = float(st["compute"]) + (prod.get("compute", 0.0) as float) * n
		minerals += (prod.get("minerals", 0.0) as float) * n
		pmc      += float(bdef.get("mc_capacity", 0.0)) * n
		pfarm    += float(bdef.get("farm_capacity", 0.0)) * n
		phab     += float(bdef.get("habitat", 0.0)) * n
		pranch   += float(bdef.get("ranch_capacity", 0.0)) * n
		radiator += float(bdef.get("radiator_capacity", 0.0)) * n
		beam_send += float(bdef.get("beam_send", 0.0)) * n
		beam_recv += float(bdef.get("beam_recv", 0.0)) * n
		upkeep   += float(bdef.get("_upkeep", 0.0)) * n
		st["mine"] = float(st["mine"]) + (prod.get("minerals", 0.0) as float) * n
		st["atmo"] = float(st["atmo"]) + float(bdef.get("atmo_rate", 0.0)) * n
		st["disasm"] = float(st["disasm"]) + float(bdef.get("disassembly_rate", 0.0)) * n
		detection += float(bdef.get("detection", 0.0)) * n
		# Fissile capability tracks REACTOR CAPACITY, so a higher tier counts for as much
		# more as it generates — and every tier counts, which plain name-matching missed.
		if str(bdef.get("base_name", "")) == "Nuclear Plant":
			nuclear += pow(BuildingData.LEVEL_OUTPUT_MULT, float(int(bdef.get("level", 1)) - 1)) * n
		var co2f: float = float(bdef.get("co2_per_energy", 0.0))
		# A plant with a fuel line is only as productive as its supply, so hold its energy
		# aside (and tally its draw) instead of counting it as always-on.
		var burn: Dictionary = bdef.get("consumption", {})
		var e: float = (prod.get("energy", 0.0) as float) * n
		# A solar collector's yield tracks the star it collects from, so the fleet brightens
		# with the ageing Sun and dies with it (see the "solar" flag in buildings.gd).  Shades
		# stand between the star and the planets, so a shaded world's collectors see exactly
		# what the sails let past — both are in solar_factor.
		if bool(bdef.get("solar", false)):
			e *= solar_factor * insol
		if burn.is_empty():
			energy += e
			st["e_total"] = float(st["e_total"]) + e
			if co2f > 0.0:
				st["co2_base"] = float(st["co2_base"]) + e * co2f
				st["e_dirty"] = float(st["e_dirty"]) + e
			continue
		for f: String in burn:
			fuel[f] = float(fuel.get(f, 0.0)) + float(burn[f]) * n
		plants[b_name] = {"energy": e, "fuel": burn}
		var g_farm: float = float(bdef.get("farm_capacity", 0.0)) * n
		var g_hab: float = float(bdef.get("habitat", 0.0)) * n
		var g_ranch: float = float(bdef.get("ranch_capacity", 0.0)) * n
		if g_farm > 0.0 or g_hab > 0.0 or g_ranch > 0.0:
			gated[b_name] = {"farm": g_farm, "hab": g_hab, "ranch": g_ranch}
		if co2f > 0.0:
			var cf: Dictionary = st["co2_fuel"]
			cf[b_name] = float(cf.get(b_name, 0.0)) + e * co2f
			var ed: Dictionary = st["e_fuel_dirty"]
			ed[b_name] = float(ed.get(b_name, 0.0)) + e
	return {
		"tally": tally, "roster": roster, "roster_n": roster.size(), "solar_factor": solar_factor,
		"st": st, "mc": pmc, "farm": pfarm, "hab": phab, "ranch": pranch,
		"compute": compute, "minerals": minerals, "energy": energy, "radiator": radiator,
		"beam_send": beam_send, "beam_recv": beam_recv, "upkeep": upkeep,
		"detection": detection, "nuclear": nuclear, "fuel": fuel, "plants": plants,
		"gated": gated,
	}


## Whether a stored record was taken from the roster `planet_name` holds NOW: the same list, at
## the same length.  The backstops for a change nobody announced with _mark_prod_dirty.
##
## LENGTH catches an entry appended or removed in place: a tally whose counts no longer add up to
## the roster it was taken from belongs to one that has since changed.  IDENTITY catches a roster
## replaced wholesale, which can keep its length — load_game does it to every world and then
## reads the swarm count three hundred lines before it marks anything dirty, so a save loaded
## over a running game took the old run's Sun.
func _rec_is_roster(planet_name: String, rec: Dictionary) -> bool:
	if rec.is_empty():
		return false
	var roster: Variant = planet_buildings.get(planet_name)
	return roster is Array and is_same(rec.get("roster"), roster) \
		and int(rec["roster_n"]) == (roster as Array).size()


## Whether a world's stored record was counted from the roster it holds now, with nothing since
## said to have changed there: everything about it is still right except, possibly, the light.
func _planet_rec_counted(planet_name: String, rec: Dictionary) -> bool:
	if rec.is_empty() or _prod_dirty_all or _prod_dirty_set.has(planet_name):
		return false
	return _rec_is_roster(planet_name, rec)


## Whether a world's stored contribution can still be trusted.
func _planet_rec_fresh(planet_name: String, rec: Dictionary, solar_factor: float) -> bool:
	if not _planet_rec_counted(planet_name, rec):
		return false
	# And the solar collectors are rated against a factor that moves on its own.
	var sf: float = float(rec["solar_factor"])
	return absf(sf - solar_factor) <= absf(solar_factor) * PROD_SOLAR_TOL \
		or (sf == 0.0 and solar_factor == 0.0)


## The swarm's output as the last rebuild rated it.  _combine_production adds it to the grid and
## offers it to the link from this one figure: reading the live _swarm_power() for the second
## while the first was cached let the two drift apart as the Sun's light moved, and the
## difference turned up as power from nowhere when the star dimmed or a brownout when it grew.
var _bld_swarm: float = 0.0
## The solar factor (luminosity x insolation) the last rebuild rated the collectors against.
var _prod_solar_factor: float = 0.0
## Relative move in the solar factor that makes a rebuild due by itself, with no roster change.
## The Sun ages, is lifted and is rejuvenated without touching any roster, and nothing else would
## re-rate the Solar Farms and the swarm for it.  A tenth of a percent is below the three figures
## any readout shows.  At 1B× on the main sequence it is about one rebuild a second rather than
## one a frame, and each costs per kind, not per structure (see _recompute_production_cache).
const SOLAR_DRIFT_TOL: float = 1.0e-3

## Mark the cache stale once the light the collectors were rated against has drifted.
func _check_solar_drift() -> void:
	if _prod_dirty:
		return
	var sf: float = SolarSystem.sun_luminosity_lsun(float(year)) * SolarSystem.insolation_mult()
	if absf(sf - _prod_solar_factor) > absf(_prod_solar_factor) * SOLAR_DRIFT_TOL:
		_prod_dirty = true


## Re-sum the building-derived contributions (compute/minerals/energy/MC/radiator/storage).
## Runs ONLY when the roster changes (_prod_dirty) — NOT every frame.  Population and boosts
## are applied cheaply afterwards by _combine_production, so this O(buildings) sweep happens
## only on build/demolish/colony/swarm changes — and then only over the worlds that moved.
func _recompute_production_cache() -> void:
	# The Sun's current output, in today's units, times whatever the star shades let past: one
	# figure, read once per rebuild, applied to every solar collector.
	var insol: float = SolarSystem.insolation_mult()
	var solar_factor: float = SolarSystem.sun_luminosity_lsun(float(year)) * insol
	var compute:  float = 0.0
	var minerals: float = 0.0
	var energy:   float = 0.0
	var radiator: float = 0.0
	var beam_send: float = 0.0
	var beam_recv: float = 0.0
	var off_energy: float = 0.0        # non-fuel generation away from the home grid
	var built_mc: Dictionary = {}
	var built_farm: Dictionary = {}
	var built_hab: Dictionary = {}
	var built_ranch: Dictionary = {}
	var fuel_demand: Dictionary = {}   # planet → { fuel → g/game-day }
	var plants: Dictionary = {}        # planet → { building → {"energy", "fuel"} }
	var gated: Dictionary = {}         # planet → { building → {"farm", "hab", "ranch"} }
	var pstats: Dictionary = {}        # planet → per-world sums the per-frame passes need
	var detection: float = 0.0         # civilisation-wide signature-detection power
	var nuclear: float = 0.0           # civilisation-wide reactor capacity, in level-1 equivalents
	var upkeep: float = 0.0            # running cost of everything switched on
	var counts: Dictionary = {}        # planet → { building → standing }, reused by the UI
	for planet_name: String in planet_buildings:
		var rec: Dictionary = _prod_planet.get(planet_name, {})
		if not _planet_rec_fresh(planet_name, rec, solar_factor):
			# When only the light has moved, the record's tally is still the roster's and only
			# the per-kind pass is redone.  That is what lets the Sun's own drift trigger a
			# rebuild (see _check_solar_drift): recounting a roster of thousands for it would not
			# be affordable as often as the fastest speeds would ask.
			var counted: Dictionary = rec["tally"] \
				if _planet_rec_counted(planet_name, rec) else {}
			rec = _planet_contribution(planet_name, solar_factor, counted)
			_prod_planet[planet_name] = rec
		counts[planet_name] = rec["tally"]
		compute   += float(rec["compute"])
		minerals  += float(rec["minerals"])
		energy    += float(rec["energy"])
		radiator  += float(rec["radiator"])
		beam_send += float(rec["beam_send"])
		beam_recv += float(rec["beam_recv"])
		upkeep    += float(rec["upkeep"])
		detection += float(rec["detection"])
		nuclear   += float(rec["nuclear"])
		if planet_name != HOME_WORLD:
			off_energy += float(rec["energy"])
		built_mc[planet_name] = float(rec["mc"])
		built_farm[planet_name] = float(rec["farm"])
		built_hab[planet_name] = float(rec["hab"])
		built_ranch[planet_name] = float(rec["ranch"])
		pstats[planet_name] = rec["st"]
		if not (rec["fuel"] as Dictionary).is_empty():
			fuel_demand[planet_name] = rec["fuel"]
		if not (rec["plants"] as Dictionary).is_empty():
			plants[planet_name] = rec["plants"]
		if not (rec.get("gated", {}) as Dictionary).is_empty():
			gated[planet_name] = rec["gated"]
	# Worlds that have stopped existing — engulfed by the growing Sun, or replaced wholesale by
	# a loaded save — keep nothing here.  Checked by count, since the common rebuild adds and
	# removes nothing at all.
	if _prod_planet.size() != planet_buildings.size():
		for p: String in (_prod_planet.keys() as Array):
			if not planet_buildings.has(p):
				_prod_planet.erase(p)
	_prod_dirty_all = false
	_prod_dirty_set.clear()
	_cached_planet_stats = pstats
	_cached_planet_counts = counts
	_bld_upkeep = upkeep
	_cached_detection = detection
	_cached_nuclear = nuclear
	_cached_planet_built_mc = built_mc
	_cached_planet_built_farm = built_farm
	_cached_planet_hab = built_hab
	_cached_planet_built_ranch = built_ranch
	_cached_planet_fuel = fuel_demand
	_cached_planet_plants = plants
	_cached_planet_gated = gated
	# Re-derive the live fuel-burning output from the last known supply ratios (a plant with no
	# recorded ratio yet is assumed fed, so a roster change never blanks the grid for a frame).
	var live: float = 0.0
	var off_live: float = 0.0
	for p: String in plants:
		var pfac: Dictionary = _fuel_factor.get(p, {})
		for b_name: String in plants[p]:
			var pe: float = float((plants[p][b_name] as Dictionary)["energy"]) \
				* clampf(float(pfac.get(b_name, 1.0)), 0.0, 1.0)
			live += pe
			if p != HOME_WORLD:
				off_live += pe
	_live_fossil_energy = live
	_off_world_base_energy = off_energy
	_off_world_energy = off_energy + off_live
	_bld_compute  = compute
	_bld_minerals = minerals
	_bld_radiator = radiator
	_bld_beam_send = beam_send
	_bld_beam_recv = beam_recv
	# Storage caps are also roster-derived — refresh them in the same dirty pass, off the tally
	# this sweep already built rather than by walking every roster a second time.
	_cached_storage_caps = _compute_storage_caps(counts)
	_cached_laser_count = 0
	for tally: Dictionary in counts.values():
		_cached_laser_count += int(tally.get("Orbital Laser", 0))
	_prod_dirty = false
	# Dyson swarm: collectors beam power to the grid, less per lane the farther out it sits.
	# After the flag is cleared, because it counts panels off the Sun's tally, which
	# _planet_tally only trusts once the cache is clean — before, every rebuild counted a roster
	# of thousands by hand, whichever world it was rebuilding for.
	_bld_swarm    = _swarm_power()
	_bld_energy   = energy + _bld_swarm
	_prod_solar_factor = solar_factor
	# The shade fraction is roster-derived too, but it must come AFTER the flag is cleared: it
	# counts what is switched on, and active_count() rebuilds this very cache while it is dirty.
	_sync_star_shades()
	# A shade raised or idled in this rebuild has just changed the light every collector above was
	# rated against.  Rated again now rather than at whichever rebuild happens next, which could
	# be a long time coming.  The second pass syncs to the shades it has already counted, so it
	# settles.
	if SolarSystem.insolation_mult() != insol:
		_prod_dirty = true
		_recompute_production_cache()

## Cheap, O(1) per-frame combine of the cached building sums with the current population and
## the research/policy multipliers, producing the live compute rate and production dict.
func _combine_production() -> void:
	var flops_per_person: float = evolution_ui.get_unlocked_compute_per_individual() \
		if evolution_ui else 1.0e17
	# People weighted by what their own stock gets out of a life, not a bare headcount: a
	# civilisation that settled its worlds with long-lived stock thinks more per head than one
	# that bred for numbers, with the same number of heads.  The sum is kept by
	# _update_population on the day clock — see _pop_weighted_compute — so this stays O(1).
	#
	# Falls back to the headcount before the first population tick, when the weighted sum has not
	# been built yet and a zero here would blank the grid for a frame.
	# The SOLAR SYSTEM's minds, not the galaxy's. An interstellar colony's population is real and
	# is counted everywhere a headcount belongs, but it is not thinking for you: a question put
	# to it is answered four hundred years later, which is the same light-lag that makes it
	# ungovernable in the first place. What it does produce reaches you as freight, through
	# _advance_colony_economy and the consignment system, not as research done here this year.
	#
	# Falls back to the solar headcount before the first population tick, when the weighted sum
	# has not been built yet and a zero here would blank the grid for a frame.
	var thinkers: float = _pop_weighted_compute_sol
	if thinkers <= 0.0:
		thinkers = _solar_population()
	# No research term here any more: thinking faster and getting more out of a thought are
	# different things, and only the second is what the compute lane actually buys.
	var compute_mult: float = _policy_compute_mult()
	var human_compute: float = thinkers * flops_per_person * compute_mult
	var ai_compute: float = _bld_compute * compute_mult
	var compute: float = human_compute + ai_compute
	var minerals: float = _bld_minerals \
		* (1.0 + ResearchTree.get_boost("matter_production")) * _policy_minerals_mult()
	# Always-on generation plus however much of the fuel-burning fleet is actually fed.
	var energy: float = _bld_energy + _live_fossil_energy

	# -- Transmission throttle --------------------------------------------------
	# The swarm hangs inside Mercury's orbit and the colonies are worlds away; none of that
	# power is where it is spent.  Only as much as the beam network can carry actually arrives,
	# and what it cannot carry is simply never collected -- the collectors sit idle facing a
	# link that is already full.
	_link_offered = _off_world_energy + _bld_swarm
	var link_cap: float = _link_capacity()
	_link_delivered = minf(_link_offered, link_cap)
	energy -= _link_offered - _link_delivered
	# The boosts go on what arrives, after the throttle.  Applied before it, the stranded share
	# came off unboosted, so the boost's cut of every off-world watt got through whatever the
	# link could carry.
	energy *= (1.0 + ResearchTree.get_boost("energy_production")) * _policy_energy_mult()

	# ── Waste-heat throttle ────────────────────────────────────────────────────
	_cached_radiator_cap = (BASE_RADIATOR_W + _bld_radiator) \
		* (1.0 + ResearchTree.get_boost("heat_management")) * _thermal_coldness()
	_thermal_ratio = energy / maxf(_cached_radiator_cap, 1.0)
	energy *= _thermal_efficiency(energy, _cached_radiator_cap)
	# Everything switched on draws maintenance power off the top.  This can go negative: a grid
	# that can't carry its own infrastructure drains the reserve until the player idles something.
	# ── Brownout ───────────────────────────────────────────────────────────────
	# Upkeep comes off the top.  If the infrastructure draws more than the plants make, the
	# grid cannot simply run a deficit: there is nowhere for the missing joules to come from.
	# What actually happens is a brownout — everything keeps standing, but industry runs at
	# the fraction of its draw the grid can still carry, and net generation floors at zero
	# rather than sliding negative for ever.
	_grid_ratio = 1.0
	if _bld_upkeep > energy and _bld_upkeep > 0.0:
		_grid_ratio = clampf(energy / _bld_upkeep, 0.0, 1.0)
		energy = 0.0
	else:
		energy -= _bld_upkeep

	# A browned-out grid cannot run the factories or the mine hoists.  Curtailing output here
	# — rather than letting the pool go negative — is what makes an over-built infrastructure
	# a crisis the player can see and answer by idling something.
	compute  *= _grid_ratio
	minerals *= _grid_ratio
	human_compute *= _grid_ratio
	ai_compute    *= _grid_ratio

	_cached_compute = compute
	# Set BEFORE the science figure below, which reads them back through compute_shares().
	_cached_compute_human = human_compute
	_cached_compute_ai    = ai_compute
	# Science's own budget, from the same allocation the simulations draw on.  What a forecast
	# spends, research does not — the split is just no longer a single number.
	#
	# Each pool's share is multiplied by ITS OWN efficiency before the two are added, so the
	# answer depends on where the budget came from and not only on how big it is.  A civilisation
	# that has put its machines on the tree and its people on forecasting gets a different number
	# from one that did the reverse with the same total compute.
	var sci_shares: Dictionary = compute_shares().get("science", {})
	var sci_human: float = human_compute * float(sci_shares.get("human", 1.0)) \
		* human_research_efficiency()
	var sci_ai: float = ai_compute * float(sci_shares.get("ai", 1.0)) \
		* ai_research_efficiency()
	var sci_budget: float = sci_human + sci_ai
	_cached_prod = {
		"science":  sci_budget * science_multiplier * _policy_science_mult()
					* (1.0 + ResearchTree.get_boost("science_production")),
		"minerals": minerals,
		"energy":   energy,
	}

# ── Policy multipliers ────────────────────────────────────────────────────────
# The formulas live in PoliticsData so the politics screen can display the exact
# same values it shows the player.  These thin wrappers apply them to live state.

func _policy_science_mult() -> float:
	return PoliticsData.science_mult(policies)

func _policy_compute_mult() -> float:
	return PoliticsData.compute_mult(policies)

func _policy_minerals_mult() -> float:
	return PoliticsData.minerals_mult(policies)

func _policy_energy_mult() -> float:
	return PoliticsData.energy_mult(policies)

func _on_policy_changed(policy_id: String, value: Variant) -> void:
	policies[policy_id] = value
	_pop_cap_mult_cache = -1.0      # capacity multiplier is derived from these
	_mark_prod_dirty()

# ── Founding stock ────────────────────────────────────────────────────────────

## The stock the population of `world` descends from.  Baseline for anything unrecorded: Earth
## before a run has set it, a world from a save written before stocks existed, a statistical
## region that holds people but not a lineage.
func stock_of(world: String) -> Dictionary:
	# A LOOKUP, not a validation. _world_stock only ever holds well-formed records: load puts
	# every one through StockData.normalise, _settle_stock builds them through found(), and the
	# adaptation pass mutates fields on records that were already valid. Validating again here
	# would be doing it once per inhabited world per day for an answer that cannot have changed.
	var st: Variant = _world_stock.get(world)
	return st if st is Dictionary else StockData.baseline()


## Set the standing order for what the next colony ship carries.  Returns "" on success or why
## it could not be set, the same way propose_trade does — the panel and the console both check
## first, and this is the authority.
func set_colony_stock(founders_id: String, traits: Array) -> String:
	if not StockData.is_founders(founders_id):
		return "No such founder group: %s (%s)." % [
			founders_id, ", ".join(StockData.founders_ids())]
	if traits.size() > StockData.MAX_TRAITS:
		return "A genome holds %d written traits at most." % StockData.MAX_TRAITS
	# A ship can only be spliced for a sequence the civilisation HAS.  The same test the
	# population panel uses, so an order and a splice cannot disagree about what is writable.
	for v in traits:
		var id: String = str(v)
		if not StockData.is_trait(id):
			return "No such trait: %s (%s)." % [id, ", ".join(StockData.trait_ids())]
		if not _trait_available(id):
			return "%s is not held — research Synthetic Biology, or have a colony that worked it out send the sequence home." \
				% StockData.trait_label(id)
	colony_stock = {"founders": founders_id, "traits": StockData.canon_traits(traits)}
	return ""


## Whether the civilisation can put `trait_id` into a population at all: either the sequence is
## in the archive, or Synthetic Biology can write it from first principles.
func _trait_available(trait_id: String) -> bool:
	return lineage_archive.has(trait_id) or can_engineer_lineages()


## Tell the launch panel what the order is and what a ship leaving the world being viewed would
## actually carry — which is not the same thing, because the settlers are drawn from that world.
func _push_colony_stock() -> void:
	if launch_panel == null:
		return
	var order: Dictionary = StockData.normalise(colony_stock)
	# The panel also needs to know which sequences are WRITABLE, because the trait menu offers
	# them and the order would be refused otherwise.
	var held: Array = []
	for id: String in StockData.trait_ids():
		if _trait_available(id):
			held.append(id)
	launch_panel.set_colony_stock(str(order["founders"]), order["traits"] as Array, held,
		StockData.mass_mult_of(order), StockData.effects_text(founding_stock(current_planet)))


## The launch panel asked for a different founding population.  Game is the authority — the
## panel shows whatever comes back, so a refused order simply leaves the dropdowns where they
## were rather than letting the display drift from the simulation.
func _on_colony_stock_changed(founders_id: String, traits: Array) -> void:
	var err: String = set_colony_stock(founders_id, traits)
	if err != "":
		push_warning("colony stock refused: %s" % err)
	_push_colony_stock()


## The stock a colony founded from `origin` would carry under the current standing order.
##
## This is where "which population is sent" actually happens: the settlers are drawn from the
## origin world, so what they are is decided by what IT is, and the order only says how many go
## and what they were selected for.  Selecting against the origin costs variation — see
## StockData.found — which is what makes the choice available in 1945, before any lineage has
## had the half-million years it takes to diverge on its own.
##
## `booked` is the order a ship took aboard when it launched (see _on_launch_requested); without
## one, the order standing now.
func founding_stock(origin: String, booked: Variant = null) -> Dictionary:
	var order: Dictionary = StockData.normalise(colony_stock if booked == null else booked)
	return StockData.found(str(order["founders"]), order["traits"] as Array, stock_of(origin))


## The stock a von Neumann probe from `origin` founds a colony with: the launching lineage's own
## sequences, with the standing order's added — the order is civilisation-wide, and the lineage is
## what the machine was built from.  Through _settle_stock it took the order's traits alone, so
## a sequence a colony worked out for itself never left it with the swarm.
func _vn_founding_stock(origin: String) -> Dictionary:
	var order: Dictionary = StockData.normalise(colony_stock)
	var parent: Dictionary = stock_of(origin)
	var traits: Array = (parent["traits"] as Array).duplicate()
	for t: Variant in (order["traits"] as Array):
		if not traits.has(t):
			traits.append(t)
	return StockData.found(str(order["founders"]), traits, parent)


## Record the stock of a world just settled from `origin`, and hand it back.
func _settle_stock(world: String, origin: String, booked: Variant = null) -> Dictionary:
	var st: Dictionary = founding_stock(origin, booked)
	_world_stock[world] = st
	return st


# ── Evolution / population divergence ─────────────────────────────────────────

## Check every populated world (Earth plus each colony) and, once its population has
## been sustained past its random divergence threshold, branch a new lineage off the
## population it descends from.  Idempotent — safe to call every year / fast tick.
## Years of isolation before a world's population is a distinct lineage.
##
## Scaled by the founding stock's variation: genetic drift goes as the inverse of effective
## population, so a thin founder group becomes something else sooner.  That is the other half of
## shipping light — it is cheap, and it buys diversity faster, which is the thing a civilisation
## of identical colonies has none of.
func _stock_split_threshold(world: String, stock: Dictionary) -> int:
	var base: int = _roll_int("split_threshold", 500_000, 1_000_000, world.hash())
	return maxi(1, int(round(float(base) * StockData.drift_mult_of(stock))))


# ── Trading lineage data with your own colonies ───────────────────────────────
#
# A colony four hundred light-years out is yours on the map and autonomous in every way that
# matters: the round trip is eight hundred years. What can cross that gap usefully is not ore —
# it is information, which has no mass, does not spoil, and is nothing against the two million
# years its lineage spent being selected into something. Genetic data is the one cargo
# interstellar distance does not make absurd, which is why this exists at all.
#
# What comes back is the ANSWER, not the adaptation. Holding it means a colony can be founded
# that way without the variation that selecting blind costs, and an existing world can be bred
# toward it eight times faster than finding it again. It does not mean anybody is it yet.

## Traits a colony's lineage worked out that the archive does not hold: what is worth asking for.
## [{world, traits, label, dist_ly, years}] — sorted nearest first, because the wait is the
## price and the player should see it before choosing.
##
## One row per WORLD and not per trait: a request is a message asking a colony for what it has
## written, and everything it has written comes back in the same transmission.  Splitting that
## into one round trip per sequence would be eight hundred years apiece for no reason.
func lineage_offers() -> Array:
	var out: Array = []
	for w: String in _world_stock:
		if float(world_pop.get(w, 0.0)) <= 0.0 or not _lineage_distinct(w):
			continue
		var novel: Array = _novel_traits(w)
		if novel.is_empty() or _lineage_enroute(w):
			continue
		var d: float = _lineage_distance(w)
		out.append({"world": w, "traits": novel, "dist_ly": d, "years": 2.0 * d,
			"label": _trait_list_text(novel)})
	out.sort_custom(func(x, y): return float(x["dist_ly"]) < float(y["dist_ly"]))
	return out


## The traits `world` holds that the archive does not.
func _novel_traits(world: String) -> Array:
	var out: Array = []
	for id: String in (stock_of(world)["traits"] as Array):
		if not lineage_archive.has(id):
			out.append(id)
	return out


## "High Intelligence and Extended Lifespan" — a list of trait ids as a readable phrase.
func _trait_list_text(ids: Array) -> String:
	var parts: Array = []
	for id: String in ids:
		parts.append(StockData.trait_label(id))
	if parts.size() <= 1:
		return "" if parts.is_empty() else str(parts[0])
	return "%s and %s" % [", ".join(parts.slice(0, parts.size() - 1)), str(parts[-1])]


## How far a world is from Sol, where the request goes out from and the answer comes back to.
func _lineage_distance(world: String) -> float:
	if _col_star_set.has(world) or colonized_stars.has(world):
		return _star_distance_ly(world)
	return 0.0                    # in-system: the delay is hours, which is no delay at all here


func _lineage_enroute(world: String) -> bool:
	for t in lineage_transfers:
		if str((t as Dictionary).get("world", "")) == world:
			return true
	return false


## Energy to fly one bundle to or from `star`. Zero for anything weightless — energy and science
## are a transmission, and the transmission is already paid for.
func consignment_energy(star: String, bundle: Dictionary) -> float:
	var grams: float = 0.0
	for k: String in bundle:
		if k in GLOBAL_POOLS:
			continue
		grams += maxf(float(bundle[k]), 0.0)
	if grams <= 0.0:
		return 0.0
	return grams * CONSIGNMENT_ENERGY_PER_GRAM_LY * maxf(_star_distance_ly(star), 0.01)


## Why a colony's lineage data cannot be asked for, or "" when it can.
##
## One function so the button and the action cannot disagree: the info box greys itself with the
## reason this returns, and request_lineage refuses on the same test rather than a second copy
## of the rules that drifts away from it.
func lineage_block_reason(world: String) -> String:
	if game_over:
		return "The run has ended."
	if not _world_stock.has(world):
		return "Nothing of ours lives at %s." % _body_display_name(world)
	if float(world_pop.get(world, 0.0)) <= 0.0:
		return "%s is uninhabited." % _body_display_name(world)
	if not _lineage_distinct(world):
		return "Not yet a lineage of its own — %s has not been isolated long enough." \
			% _body_display_name(world)
	var traits: Array = stock_of(world)["traits"] as Array
	if traits.is_empty():
		return "Unedited stock — there is nothing here to learn."
	if _novel_traits(world).is_empty():
		return "The archive already holds everything %s has written." % _body_display_name(world)
	if _lineage_enroute(world):
		return "A request is already in flight."
	return ""


## Ask a colony for its lineage data. Returns "" on success, or why it could not be sent.
func request_lineage(world: String) -> String:
	var why: String = lineage_block_reason(world)
	if why != "":
		return why
	var novel: Array = _novel_traits(world)
	var d: float = _lineage_distance(world)
	lineage_transfers.append({"world": world, "traits": novel, "start_year": float(year),
		"end_year": float(year) + 2.0 * d})
	_announce("Sequence data requested",
		"A request goes out to %s (%.1f ly) for the %s sequence%s its laboratories wrote. Expected back in ~%s." % [
			_body_display_name(world), d, _trait_list_text(novel),
			"" if novel.size() == 1 else "s", Units.format_si(2.0 * d, "yr")],
		"lineage_req_%s_%s" % [world, year])
	return ""


## Whether `world` was still a living world of ours when a request reached it in year `reach`.
## Judged by the secession's own date where there is one, so a check made late (a fast frame
## that crossed the whole round trip) still gets a colony that left after the request right.
func _lineage_answers(world: String, reach: float) -> bool:
	if _seceded.has(world):
		return float(_seceded[world]) > reach
	return _world_stock.has(world) and float(world_pop.get(world, 0.0)) > 0.0


## Deliver any lineage data whose round trip is up.
func _check_lineage_transfers() -> void:
	if lineage_transfers.is_empty():
		return
	var still: Array = []
	for t in lineage_transfers:
		var m: Dictionary = t
		# Whether anyone was there to answer is settled when the request arrives, halfway round:
		# a colony that seceded or died before then sends nothing back, whatever it held when
		# the request left.  A lineage goes with a colony that leaves.
		var reach: float = 0.5 * (float(m.get("start_year", 0.0)) + float(m.get("end_year", INF)))
		if not m.has("answered") and float(year) >= reach:
			m["answered"] = _lineage_answers(str(m.get("world", "")), reach)
		if float(year) < float(m.get("end_year", INF)):
			still.append(m)
			continue
		if not bool(m.get("answered", true)):
			_announce("No answer from %s" % _body_display_name(str(m.get("world", ""))),
				"The request to %s for its sequence data has gone unanswered." % \
					_body_display_name(str(m.get("world", ""))),
				"lineage_none_%s_%s" % [str(m.get("world", "")), year])
			continue
		var got: Array = []
		for v in (m.get("traits", []) as Array):
			var id: String = str(v)
			if StockData.is_trait(id) and not lineage_archive.has(id):
				lineage_archive[id] = true
				got.append(id)
		if got.is_empty():
			continue              # somebody else's data got here first
		_announce("Sequence data received",
			"The %s sequence%s written on %s %s in the archive. Any world can now be spliced for %s, and a colony ship can be founded carrying %s." % [
				_trait_list_text(got), "" if got.size() == 1 else "s",
				_body_display_name(str(m.get("world", ""))),
				"is" if got.size() == 1 else "are",
				"it" if got.size() == 1 else "them",
				"it" if got.size() == 1 else "them"],
			"lineage_got_%s_%s" % ["_".join(got), year])
	lineage_transfers = still


## The map's selection moved — tell the info box about that world's lineage and, if it is one of
## ours, its infrastructure: both are sent for the selected star alone.
func _on_star_selected_info(star: String) -> void:
	if sidebar and sidebar.star_map:
		sidebar.star_map.set_lineage_state(lineage_ui_state(star))
		sidebar.star_map.set_colony_intel(_selected_colony_intel(star))
		_push_action_refusals()


## The map's refusals for the selected star and for the open dialog's target, which can differ.
func _push_action_refusals() -> void:
	var sm: StarMapPanel = sidebar.star_map
	var out: Dictionary = {}
	for st: String in [str(sm.selected_star()), sm.dialog_target()]:
		if st != "" and not out.has(st):
			out[st] = action_refusals(st)
	sm.set_action_refusals(out)


## Why each order the star map can give at `star` would be refused now, by the tests the order's
## own handler makes: action → reason, and no entry where it would go ahead.
##
## The map gates its buttons on research and stock, which it is told, but not on what is already
## in the air, which it is not: a second colony ship, a probe to a system already probed or one
## already on its way, a message while the last one awaits its reply, a laser while a strike is
## in flight.  Each of those handlers returns without a word, so the button pressed and nothing
## happened.  The reasons come from here so that the button and the handler cannot disagree.
##
## Keys: "colonize", "vnprobe", "probe" (and "probed" as well when it is refused for having been
## probed already), "message" (contact, alliance and war: one transmission at a time), "transmit"
## (contact and alliance, which cost energy where a declaration does not), "war", "laser",
## "fleet".
func action_refusals(star: String) -> Dictionary:
	var out: Dictionary = {}
	if star == "":
		return out
	for m in interstellar_missions:
		if str(m.get("target", "")) == star:
			var craft: String = "von Neumann probe" if bool(m.get("vn", false)) else "colony ship"
			var why: String = "A %s is already on its way to %s." % [craft, star]
			out["colonize"] = why
			out["vnprobe"] = why
			break
	if _infra_probed.has(star):
		out["probe"] = "%s has been probed: everything there is already on record." % star
		out["probed"] = out["probe"]
	else:
		for m in probe_missions:
			if str(m.get("target", "")) == star:
				out["probe"] = "A recon probe is already on its way to %s." % star
				break
	for m in outgoing_messages:
		if str(m.get("target", "")) == star:
			out["message"] = "A message to %s is already in transit; nothing more can be sent until its reply is in, %s." % [
				star, FactionIntel.fmt_year(float(m.get("end_year", year)))]
			break
	if float(ResearchTree.resources.get("energy", 0.0)) < MSG_ALLY_ENERGY:
		out["transmit"] = "A transmission takes %s; the reserve holds %s." % [
			Units.format_si(MSG_ALLY_ENERGY, "J"),
			Units.format_si(float(ResearchTree.resources.get("energy", 0.0)), "J")]
	match str(_diplo_status.get(star, "")):
		"war":
			out["war"] = "Already at war with %s." % star
		"allied":
			out["fleet"] = "%s is already allied to us." % star
	if _attack_in_flight(star):
		out["laser"] = "A strike of ours is already on its way to %s; the laser fires again once it lands." % star
	return out


## The info box asked a colony for its lineage data.
func _on_lineage_requested(world: String) -> void:
	var err: String = request_lineage(world)
	if err != "":
		push_warning("lineage request refused: %s" % err)
	_on_star_selected_info(world)
	refresh_star_map()


## The info box asked for a sequence to be spliced into a world's people.
func _on_lineage_direct_requested(world: String, trait_id: String) -> void:
	var err: String = splice_trait(world, trait_id)
	if err != "":
		push_warning("splice refused: %s" % err)
	else:
		_announce("Splice begun",
			"The %s sequence is going into the population of %s. A rollout takes about %s." % [
				StockData.trait_label(trait_id), _body_display_name(world),
				Units.format_si(StockData.splice_years_needed(stock_of(world)), "yr")],
			"splice_%s_%s_%s" % [world, trait_id, year])
	_on_star_selected_info(world)
	refresh_star_map()


## What the Population tab shows and offers about this world's own people.
##
## Empty until Synthetic Biology is researched: before that the only sequences the civilisation
## has are the ones its colonies wrote and sent home, and the place to ask for those is the star
## map, next to the colony that has them.
func population_lineage_state(world: String) -> Dictionary:
	# A world with nobody on it has no people to show or to splice into, whatever record of
	# them is left.
	if not can_engineer_lineages() or not _world_stock.has(world) \
			or float(world_pop.get(world, 0.0)) <= 0.0:
		return {}
	var st: Dictionary = stock_of(world)
	var line: String = "%s, variation %d%%." % [
		StockData.traits_text(st).capitalize(),
		int(round(StockData.diversity_of(st) * 100.0))]
	var splicing: String = str(st.get("splice", ""))
	if splicing != "":
		var left: float = maxf(StockData.splice_years_needed(st)
			- float(st.get("splice_done", 0.0)), 0.0)
		line += " %s is going in, ~%s to go." % [
			StockData.trait_label(splicing), Units.format_si(left, "yr")]
	elif (st["traits"] as Array).size() >= StockData.MAX_TRAITS:
		line += " The genome will not hold another written sequence."
	else:
		line += " Nothing is being written into it."
	# Everything that could go in: every sequence the civilisation can write that this world
	# does not already carry and is not already taking up.
	var targets: Array = []
	for row: Dictionary in StockData.TRAITS:
		var id: String = str(row["id"])
		if splice_block_reason(world, id) == "":
			targets.append({"id": id, "label": str(row["label"]),
				"blurb": str(row.get("blurb", ""))})
	return {"unlocked": true, "world": world, "text": line, "targets": targets}


## Everything the star map's info box says and offers about one world's lineage.
##
## Built for the SELECTED world only. A per-world push would be tens of thousands of entries for
## the one the player is looking at.
func lineage_ui_state(world: String) -> Dictionary:
	if world == "" or not _world_stock.has(world):
		return {}
	var st: Dictionary = stock_of(world)
	var line: String = "%s · variation %d%%" % [
		StockData.traits_text(st).capitalize(),
		int(round(StockData.diversity_of(st) * 100.0))]
	if not _lineage_distinct(world):
		var owed: int = int(_split_thresholds.get(world, 0)) - int(_world_age(world))
		line += "\nStill the stock it was founded with — a lineage of its own in ~%s." \
			% Units.format_si(maxf(float(owed), 0.0), "yr")
	var splicing: String = str(st.get("splice", ""))
	if splicing != "":
		var left: float = maxf(StockData.splice_years_needed(st)
			- float(st.get("splice_done", 0.0)), 0.0)
		var done: float = float(st.get("splice_done", 0.0))
		if done < 0.0:
			line += "\nThe order for %s is on its way — ~%s until it arrives, then ~%s of work." % [
				StockData.trait_label(splicing), Units.format_si(-done, "yr"),
				Units.format_si(StockData.splice_years_needed(st), "yr")]
		else:
			line += "\n%s is going into its people — ~%s to go." % [
				StockData.trait_label(splicing), Units.format_si(left, "yr")]
	# What could be spliced into this world: everything the civilisation can write that it is
	# not already carrying and is not already taking up.
	var targets: Array = []
	for t: String in StockData.trait_ids():
		if splice_block_reason(world, t) == "":
			targets.append({"id": t, "label": StockData.trait_label(t)})
	return {"text": line, "why": lineage_block_reason(world),
		"years": 2.0 * _lineage_distance(world), "in_flight": _lineage_enroute(world),
		"targets": targets}


## Whether the civilisation can write a sequence rather than having to be given one.
##
## Without Synthetic Biology the only way to hold a trait is for some colony to have worked it
## out over three hundred thousand years of isolation and sent the sequence home; with it, any
## of them can be written from first principles and put into any world.
##
## What it does NOT buy is instant people. Writing the genome is information; getting it into a
## living population is still a couple of generations of germ-line work, which is what
## SPLICE_YEARS is — the same wait a traded sequence has, because having the answer was never
## the slow part of a splice.
func can_engineer_lineages() -> bool:
	return ResearchTree.is_unlocked("synthetic_biology")


## Why `trait_id` cannot be spliced into `world`, or "" when it can.
##
## One function behind both the control and the action, so a panel can never offer a splice the
## simulation would refuse — the same split lineage_block_reason makes for the other half.
func splice_block_reason(world: String, trait_id: String) -> String:
	# Living people, not just a stock record: _advance_lineages only works on a populated world,
	# so a splice accepted on an empty one would never finish.
	if not _world_stock.has(world) or float(world_pop.get(world, 0.0)) <= 0.0:
		return "Nothing of ours lives at %s." % _body_display_name(world)
	if not StockData.is_trait(trait_id):
		return "No such trait: %s." % trait_id
	if not _trait_available(trait_id):
		return "Not held, and cannot be written — research Synthetic Biology, or have a colony that worked %s out send the sequence home." \
			% StockData.trait_label(trait_id)
	var st: Dictionary = stock_of(world)
	if (st["traits"] as Array).has(trait_id):
		return "%s already carries %s." % [_body_display_name(world),
			StockData.trait_label(trait_id)]
	if str(st.get("splice", "")) == trait_id:
		return "%s is already going in." % StockData.trait_label(trait_id)
	if (st["traits"] as Array).size() >= StockData.MAX_TRAITS:
		return "%s already carries %d written sequences, which is as much as a genome holds." % [
			_body_display_name(world), StockData.MAX_TRAITS]
	return ""


## Splice a sequence into a settled world's people — one the archive holds, or any of them once
## Synthetic Biology can write it. Returns "" or why not.
##
## One splice at a time per world: a second request replaces the first and starts the rollout
## again, because half of one edit is not half of another.
func splice_trait(world: String, trait_id: String) -> String:
	var why: String = splice_block_reason(world, trait_id)
	if why != "":
		return why
	var st: Dictionary = stock_of(world)
	st["splice"] = trait_id
	# The order is a transmission, and a colony light-centuries out starts work when it arrives:
	# the clock starts that far behind.  It was taking effect the moment it was given, so a
	# colony 860 ly away carried the sequence forty-five years after the order left Sol.
	st["splice_done"] = -_lineage_distance(world)
	_world_stock[world] = st
	return ""


## The three raw materials this colony's system yields, rolled from its own name so the answer
## is the same every time it is asked and the same in every session of the same galaxy.
func colony_exports(star: String) -> Array:
	var out: Array = []
	var pool: Array = COLONY_EXPORTS.duplicate()
	for i in range(mini(COLONY_EXPORT_KINDS, pool.size())):
		var k: int = _roll_pick("colony_export", pool.size(), star.hash(), i)
		out.append(str(pool[k]))
		pool.remove_at(k)
	return out


## How built-up a colony is, 0..1 — its Dyson swarm, which grows from its founding year. Stands
## in for industrial maturity because it is the one thing about a distant colony the game
## already derives, and a civilisation that has enclosed its star can certainly run a mine.
func colony_maturity(star: String) -> float:
	return clampf(float(_colony_infra_at(star).get("dyson", 0.0)), 0.0, 1.0)


## Grams per year this colony adds to its own stores, across all of its exports.
func colony_output(star: String) -> float:
	return float(world_pop.get(star, 0.0)) * COLONY_YIELD_PER_CAPITA * colony_maturity(star)


## Let a slice of the colonies mine their own systems for another span.
##
## They stockpile WITHOUT being asked, which is the whole point: a colony four hundred
## light-years out cannot be managed, only traded with. What it has when a request arrives is
## whatever it has been doing in the centuries since anyone last looked.
func _advance_colony_economy(dt_years: float) -> void:
	if dt_years <= 0.0 or colonized_stars.is_empty():
		return
	var n: int = colonized_stars.size()
	var visited: int = mini(ECON_PER_TICK, n)
	for _i in range(visited):
		_econ_cursor = (_econ_cursor + 1) % n
		var s: String = str(colonized_stars[_econ_cursor])
		var rate: float = colony_output(s)
		if rate <= 0.0:
			continue
		# The span between this colony's own visits, as the lineage pass does it.
		var span: float = dt_years * float(n) / float(maxi(visited, 1))
		var kinds: Array = colony_exports(s)
		var each: float = rate * span / float(maxi(kinds.size(), 1))
		for k: String in kinds:
			_add_stockpile(str(k), each, s)


# ── Allegiance, and what you know about it ────────────────────────────────────
#
# Two features that are really one.  A colony four hundred light-years out cannot be governed —
# every order describes a four-hundred-year-old situation and every answer is four hundred years
# old on arrival — so loyalty drifts with distance (see allegiance.gd).  And because the same
# light-lag applies to the news, you find out it has gone when the news gets here, not when it
# happens.  The map goes on showing a colony that stopped being yours centuries ago.

## star → 0..1. Absent means loyal: a colony earns an entry the first time it is advanced.
var colony_loyalty: Dictionary = {}

## star → the year it declared for itself. The TRUTH, not what the player knows.
var _seceded: Dictionary = {}

## star → the last report that has arrived, and the one still crossing.
##
##   at / pop / loyalty / gone     the report in hand, sampled at year `at`
##   tx / tx_pop / tx_loyalty / tx_gone   the next one, sampled at `tx`, due at tx + dist
##
## Both in one record because there is one of these per colony and a late run holds fifteen
## thousand of them: two dictionaries per colony would be the memory of the roster twice over.
## A colony broadcasts continuously, so the next sample is taken as soon as the last one lands —
## which makes the report in hand between one and two light-crossings old, and its age is shown
## rather than hidden.
var _colony_news: Dictionary = {}

## Round-robin cursor over colonized_stars, like _econ_cursor and _adapt_cursor.
var _allegiance_cursor: int = 0
const ALLEGIANCE_PER_TICK: int = 48


## What the player BELIEVES they hold: every colony that is theirs, plus every colony that has
## declared independence and whose declaration has not reached Sol yet.
##
## The simulation is always truthful — a seceded colony leaves colonized_stars the moment it
## goes, and stops producing, growing and being taxed on that same tick.  This is what the MAP
## is told, and the gap between the two is the point of the feature.
func believed_colonies() -> Array:
	var out: Array = colonized_stars.duplicate()
	for star: String in _seceded:
		if not _news_knows_gone(star):
			out.append(star)
	return out


## Whether `star` is in believed_colonies(), without building it.
func _believed_colony(star: String) -> bool:
	return _col_star_set.has(star) or (_seceded.has(star) and not _news_knows_gone(star))


## Whether the report in hand says this colony is gone.
func _news_knows_gone(star: String) -> bool:
	var rec: Variant = _colony_news.get(star)
	if not (rec is Dictionary):
		return true          # nothing was ever heard from it; nothing is being believed
	return bool((rec as Dictionary).get("gone", false))


## Give a slice of the colonies another span of drift, and move their post along.
##
## Sliced like _advance_colony_economy and _advance_lineages, and for the same reason: the
## roster runs to tens of thousands and allegiance moves on a clock measured in millennia.
func _advance_allegiance(dt_years: float) -> void:
	if dt_years <= 0.0:
		return
	# Before the empty-roster return: the last colony to go is the one whose news most needs
	# to arrive.
	_land_secession_news()
	if colonized_stars.is_empty():
		return
	var n: int = colonized_stars.size()
	var visited: int = mini(ALLEGIANCE_PER_TICK, n)
	# Collected and acted on after the walk: seceding mutates colonized_stars, and this loop is
	# indexing it.
	var gone: Array = []
	for _i in range(visited):
		_allegiance_cursor = (_allegiance_cursor + 1) % n
		var star: String = str(colonized_stars[_allegiance_cursor])
		# The span between this colony's own visits, as the other sliced passes do it.
		var span: float = dt_years * float(n) / float(maxi(visited, 1))
		var dist: float = _star_distance_ly(star)
		var loy: float = AllegianceData.drifted(
			float(colony_loyalty.get(star, AllegianceData.FOUNDED_AT)), dist, span)
		colony_loyalty[star] = loy
		_tick_colony_news(star, dist, loy, false)
		if AllegianceData.has_seceded(loy):
			gone.append(star)
	for star: String in gone:
		_secede_colony(star)


## Seceded colonies whose declaration has not reached Sol yet.  A colony that secedes leaves
## colonized_stars, so the walk above never visits it again, and its last report has to be
## landed from here or it never lands: the map would show it as ours for ever.
##
## Derived rather than saved, and kept apart from _seceded because that only grows — a late run
## can hold thousands, and only the few still in transit need looking at each tick.  Rebuilt
## whenever _seceded is not the dictionary it was built from, which is what a load or a new
## game does to it.
var _unheard_secessions: Dictionary = {}
var _unheard_built_from: Dictionary = {}

func _land_secession_news() -> void:
	if not is_same(_unheard_built_from, _seceded):
		_unheard_built_from = _seceded
		_unheard_secessions = {}
		for star: String in _seceded:
			if not _news_knows_gone(star):
				_unheard_secessions[star] = true
	if _unheard_secessions.is_empty():
		return
	for star: String in _unheard_secessions.keys():
		_tick_colony_news(star, _star_distance_ly(star), 0.0, true)
		if _news_knows_gone(star):
			_unheard_secessions.erase(star)


## Advance one colony's post: land the report that has finished crossing, and start the next.
func _tick_colony_news(star: String, dist: float, loy: float, is_gone: bool) -> void:
	var pop: float = float(world_pop.get(star, 0.0))
	var rec: Variant = _colony_news.get(star)
	if not (rec is Dictionary):
		# First asked about.  What you know is what you sent: a loyal colony, dated from its
		# founding.  How it is today goes out below and crosses like any other report — the
		# record used to start with today's figures, so one fast frame that drained a far colony
		# had it read "in open secession" at Sol with no delay at all.
		rec = {
			"at": minf(float(_colony_year.get(star, year)), float(year)), "pop": pop,
			"loyalty": AllegianceData.FOUNDED_AT, "gone": false,
			"tx": -1.0, "tx_pop": 0.0, "tx_loyalty": 0.0, "tx_gone": false,
		}
	var r: Dictionary = rec
	var tx: float = float(r.get("tx", -1.0))
	if tx >= 0.0 and float(year) >= tx + dist:
		r["at"] = tx
		r["pop"] = float(r.get("tx_pop", 0.0))
		r["loyalty"] = float(r.get("tx_loyalty", 0.0))
		r["gone"] = bool(r.get("tx_gone", false))
		r["tx"] = -1.0
		# Granted on ARRIVAL, not on the secession itself. The colony stopped being ours
		# centuries ago, but the whole point of the lag is that you did not know — and an
		# achievement announced the moment it happened would tell you, which is the one thing
		# the feature exists to withhold.
		if bool(r["gone"]):
			_secession_heard(star)
			grant_achievement("harsh_mistress")
			if float(year) - tx >= ACH_LATE_NEWS_YEARS:
				grant_achievement("no_reply")
	if float(r.get("tx", -1.0)) < 0.0:
		r["tx"] = float(year)
		r["tx_pop"] = pop
		r["tx_loyalty"] = loy
		r["tx_gone"] = is_gone
	_colony_news[star] = r


## A colony declares for itself.  It stops being the player's on this tick; the player hears
## about it when the light gets here.
func _secede_colony(star: String) -> void:
	if _seceded.has(star):
		return
	_seceded[star] = float(year)
	colony_loyalty[star] = 0.0
	# The declaration is sampled NOW and crosses like any other report — pushed into the
	# outgoing slot whatever was sitting in it, because this is the news that matters.
	var dist: float = _star_distance_ly(star)
	_tick_colony_news(star, dist, 0.0, false)
	var rec: Dictionary = _colony_news.get(star, {})
	rec["tx"] = float(year)
	rec["tx_pop"] = float(world_pop.get(star, 0.0))
	rec["tx_loyalty"] = 0.0
	rec["tx_gone"] = true
	_colony_news[star] = rec
	_unheard_secessions[star] = true    # landed by _land_secession_news when the light arrives
	# Truth, immediately: it is not ours, its people are not ours, and its lineage — traits and
	# all — goes with it.  That is the real cost of letting a colony drift: a world that worked
	# out a sequence nobody else has takes it with it when it leaves.
	colonized_stars.erase(star)
	_col_star_set.erase(star)
	world_pop.erase(star)
	_world_stock.erase(star)
	_split_thresholds.erase(star)
	compound_inventory.erase(star)      # its stores are its own now
	_end_vn_lineage(star)               # and so do its probe works
	_invalidate_pop_parts()
	_mark_prod_dirty()
	# It becomes a state of its own, by the same route an alien colony that outgrew its
	# government does — Polities.splinter_of, with humanity as the parent race.  Its temperament
	# is rolled like any government's, but it parts friendly: it wanted to govern itself, not to
	# fight us.  What it thinks of us from here on is what passes between us — a strike puts it
	# at war like anyone — and the states that break from it in turn roll their own.
	var parent: Dictionary = {"race_name": AllegianceData.HUMAN_RACE,
		"name": player_faction_name, "alignment": "peaceful"}
	var splinter: Dictionary = Polities.splinter_of(parent, _star_pos(star),
		galaxy_seed, _next_polity_serial(), _hostile_share(), "friendly")
	# Where it came from, as a breakaway alien state keeps it, for its page.  No parent_id: it is
	# not any government's offshoot, and that is how an old save tells one of ours apart.
	splinter["parent_name"] = "our colony at %s" % star
	splinter["founded"] = float(year)
	# When it stops counting itself our friend: see _fade_kinship.
	splinter["kin_until"] = float(year) + AllegianceData.goodwill_years(_star_distance_ly(star))
	_kin_next = minf(_kin_next, float(splinter["kin_until"]))
	_factions[str(splinter["id"])] = splinter
	_attach_star_to_polity(star, str(splinter["id"]))
	_alien_since[star] = float(year)   # its signature begins here, en route to Sol like any other


## A consignment landed at one of our own colonies: somebody at home still cares, and the far
## end can tell.  This is the lever the player actually has against the drift.
func _supply_allegiance(star: String) -> void:
	if not _col_star_set.has(star):
		return
	colony_loyalty[star] = AllegianceData.supplied(
		float(colony_loyalty.get(star, AllegianceData.FOUNDED_AT)))


## What the player knows about one colony: the last report, and how old it is.
func colony_report(star: String) -> Dictionary:
	var rec: Variant = _colony_news.get(star)
	if not (rec is Dictionary):
		return {}
	var r: Dictionary = rec
	var age: float = maxf(0.0, float(year) - float(r.get("at", year)))
	return {
		"age": age,
		"pop": float(r.get("pop", 0.0)),
		"loyalty": clampf(float(r.get("loyalty", 1.0)), 0.0, 1.0),
		"gone": bool(r.get("gone", false)),
		"text": AllegianceData.describe(
			clampf(float(r.get("loyalty", 1.0)), 0.0, 1.0), age),
	}


## A world's age in years: when its people arrived, whichever route they came by.
func _world_age(world: String) -> float:
	if _colonized_year.has(world):
		return maxf(0.0, float(year) - float(_colonized_year[world]))
	if _colony_year.has(world):
		return maxf(0.0, float(year) - float(_colony_year[world]))
	return 0.0


## Whether a world's population has been isolated long enough to be its own lineage.
##
## The same question _check_population_splits asks, asked of EVERY world rather than only the
## ten in the solar system. The evolution tree draws the in-system ones and could not draw
## thirty thousand; selection does not care whether anybody drew it.
func _lineage_distinct(world: String) -> bool:
	if not _split_thresholds.has(world):
		_split_thresholds[world] = _stock_split_threshold(world, stock_of(world))
	return _world_age(world) >= float(_split_thresholds[world])



## Give a slice of the settled worlds another span of time.
##
## Three things happen to a population that has been left alone, and they run on wildly
## different clocks — which is the shape of the whole system.
##
##   VARIATION recovers by mutation, over millions of years.
##   A SPLICE IN PROGRESS finishes, over decades.  This is gene splicing and not selection: a
##     written sequence goes through a population in a couple of generations, and that is why
##     splicing a trait is something a player does and then sees rather than something a run is
##     too short to contain.
##   A DISTINCT COLONY WORKS OUT A SEQUENCE OF ITS OWN, over a few hundred thousand years.  This
##     is the slow clock that is left, and deliberately so: having a trait is the scarce thing
##     now, not distributing one.  A colony four hundred light-years out, with its own
##     laboratories and nobody to share with, is the only way a sequence enters the game that
##     nobody wrote — and it is what gives the player something to ask it for.
func _advance_lineages(dt_years: float) -> void:
	if dt_years <= 0.0 or _world_stock.is_empty():
		return
	var worlds: Array = _world_stock.keys()
	var n: int = worlds.size()
	var visited: int = mini(ADAPT_PER_TICK, n)
	for _i in range(visited):
		_adapt_cursor = (_adapt_cursor + 1) % n
		var w: String = str(worlds[_adapt_cursor])
		if float(world_pop.get(w, 0.0)) <= 0.0:
			continue
		var st: Dictionary = stock_of(w)
		# Each world is credited with the span between ITS OWN visits: the slice covers
		# `visited` of `n` worlds, so a world comes round every n/visited passes.  Against the
		# number VISITED and not against the cap — with a roster shorter than the slice every
		# world is seen every pass, and dividing by the cap there would have a two-world
		# civilisation adapting thirty-two times too slowly.
		var span: float = dt_years * float(n) / float(maxi(visited, 1))
		st["diversity"] = StockData.recovered_diversity(float(st["diversity"]), span)
		# A splice runs wherever it was started, lineage or not — it is laboratory work on a
		# living population and owes nothing to isolation.
		var splicing: String = str(st.get("splice", ""))
		if splicing != "":
			st["splice_done"] = float(st.get("splice_done", 0.0)) + span
			if float(st["splice_done"]) >= StockData.splice_years_needed(st):
				var now: Array = (st["traits"] as Array).duplicate()
				now.append(splicing)
				StockData.set_traits(st, now)
				st["splice"] = ""
				st["splice_done"] = 0.0
				# Checked here rather than swept: the trait set of a world only changes when a
				# splice lands, and sweeping it would mean walking fifteen thousand stock records
				# a year for an answer that moves perhaps a dozen times in a run.
				_check_trait_achievements(st)
				_announce("Sequence in the population",
					"Everyone born on %s now carries %s." % [
						_body_display_name(w), StockData.trait_label(splicing)],
					"spliced_%s_%s_%s" % [w, splicing, year])
			_world_stock[w] = st
			continue
		# Only a lineage of its own writes anything: a colony that is still recognisably the
		# population it was founded from is still reading the same literature as everybody else.
		if not _lineage_distinct(w):
			_world_stock[w] = st
			continue
		if (st["traits"] as Array).size() >= StockData.MAX_TRAITS:
			_world_stock[w] = st
			continue
		st["discover"] = float(st.get("discover", 0.0)) + span
		# One sequence per DISCOVER_YEARS of the span, not one per visit.  A visit at the
		# fastest timescales spans tens of millions of years, and resetting the clock on the
		# first find threw the rest of that span away, so discovery ran hundreds of times slower
		# in game time than it does at a crawl.  The remainder carries to the next visit.
		while float(st["discover"]) >= StockData.DISCOVER_YEARS \
				and (st["traits"] as Array).size() < StockData.MAX_TRAITS:
			st["discover"] = float(st["discover"]) - StockData.DISCOVER_YEARS
			var found: String = _colony_discovery(w, st)
			if found == "":
				break
			var now2: Array = (st["traits"] as Array).duplicate()
			now2.append(found)
			StockData.set_traits(st, now2)
			# Announced only when it is NEWS.  A swarm of fifteen thousand colonies will
			# write Extended Lifespan thousands of times over a few million years, and
			# every one of those after the first is a second copy of something the player
			# already knows they can ask for — which would be the timeline's whole
			# content.  So: once per sequence, and not at all once the archive holds it.
			if not lineage_archive.has(found) and not _trait_news.has(found):
				_trait_news[found] = true
				_announce("A colony writes its own sequence",
					"The laboratories of %s have worked out %s, and their people carry it. The sequence can be asked for." % [
						_body_display_name(w), StockData.trait_label(found)],
					"wrote_%s_%s_%s" % [w, found, year])
		_world_stock[w] = st


## Which sequence an isolated colony works out, chosen from the ones it does not already have.
##
## A deterministic roll on the world and the year, so a reloaded save discovers the same thing:
## the rest of the simulation is repeatable and a trait appearing out of a different RNG draw
## would be the one place it is not.
func _colony_discovery(world: String, stock: Dictionary) -> String:
	var open: Array = []
	for id: String in StockData.trait_ids():
		if not (stock["traits"] as Array).has(id):
			open.append(id)
	if open.is_empty():
		return ""
	return str(open[_roll_pick("colony_trait", open.size(), world.hash(), year)])


func _check_population_splits() -> void:
	if not evolution_ui:
		return
	for world: String in _colonized_year:
		if _variant_parent.has(world):
			continue   # already diverged
		# Only people diverge.  A world that has gone, or that nobody lives on any more, keeps
		# its clock in an older save; announcing it as a new lineage named a dead world.
		if _world_gone(world) or float(world_pop.get(world, 0.0)) <= 0.0:
			continue
		var threshold: int     = _split_thresholds.get(world, 500_000)
		var years_elapsed: float = float(year) - float(_colonized_year[world])
		if years_elapsed < threshold:
			continue

		# Descend from the world this population came from — but only if that world
		# has itself diverged; otherwise the colonists were still baseline stock.
		var origin: String = str(_colony_parent.get(world, ""))
		var parent_world: String = origin if (origin != "" and _variant_parent.has(origin)) else ""

		_variant_parent[world] = parent_world
		if not evolution_ui.add_planet_variant(world, parent_world):
			continue   # node already existed (e.g. replay) — no notification

		var epithet: String = EvolutionTreeData.epithet_for(world)
		print("[Game] Lineage divergence: H. sapiens %s after %.0f years on %s" % [
			epithet, years_elapsed, EvolutionTreeData.world_name(world)
		])
		var notif: Dictionary = {
			"id":       "split_" + world,
			"year":     year,
			"title":    "Lineage Divergence",
			"desc":     "The population of %s has been reproductively isolated for %s. It is now classified as a distinct lineage: H. sapiens %s." % [
				EvolutionTreeData.world_name(world),
				Units.format_si_verbose(float(years_elapsed), "yr"),
				epithet
			],
			"category": "civilization",
		}
		_pending_event_notifications.append(notif)
		if timeline_panel:
			timeline_panel.add_live_event(notif)

# ── Timescale ─────────────────────────────────────────────────────────────────

## Let the galaxy form new stars up to the current year.  Cheap: the future population was
## drawn once and is sorted by birth year, so this is a pointer walk that almost always does
## nothing.  Called on the year clock rather than per frame for the same reason.
func _advance_star_formation() -> void:
	# The sky is built around where Sol is, not where it started, so the catalogue is told both
	# before it is asked to age.
	StarMapPanel.set_sky_frame(SolarSystem.sol_position(), float(year))
	StarMapPanel.set_cluster_origin(SolarSystem.sol_position())
	var born: Array = StarMapPanel.advance_star_formation(float(year))
	# A star that forms is a system that just became colonisable, and it is the SAME situation as
	# one cleared by weapons: by the time it appears, every lineage near enough to take it retired
	# long ago, when there was nowhere left to go.  Without this the swarm never touched a newborn
	# — nobody was awake to notice it, and new stars went on forming into settled space forever.
	if not born.is_empty() and _vn_unlocked():
		_vn_freed.append_array(born)
	_seed_generated_factions()

## Recompute SolarSystem.seconds_per_day: the fixed base rate divided by the player's chosen
## multiplier, so a higher multiplier is faster real time.  Called on every year change, which is
## also when a new rung of the ladder can come within reach.
func _update_timescale() -> void:
	SolarSystem.seconds_per_day = TIMESCALE_BASE / maxf(_user_speed_mult, 0.001)
	SolarSystem.current_year = year
	SolarSystem.snap_year = float(year)   # default; _prepare_snap_year() overrides on pause
	_sync_speed_unlocks()


# ── Speed ladder ──────────────────────────────────────────────────────────────

## How many rungs of SPEED_TIERS the run has reached; always at least the first.
func unlocked_speed_tiers() -> int:
	var n: int = 1
	for i in range(SPEED_TIERS.size()):
		if year >= int(SPEED_TIERS[i]["year"]):
			n = maxi(n, i + 1)
	return n


## Choose a speed.  A rung that is not unlocked yet falls back to the fastest that is, so callers
## (the settings default, a loaded save) can ask for anything and get something sensible.
func set_speed_tier(tier: int) -> void:
	_speed_tier = clampi(tier, 0, unlocked_speed_tiers() - 1)
	_user_speed_mult = float(SPEED_TIERS[_speed_tier]["mult"])
	SolarSystem.seconds_per_day = TIMESCALE_BASE / maxf(_user_speed_mult, 0.001)
	_refresh_speed_buttons()


## Note any rung the run has just reached: light its button up and say so once.
func _sync_speed_unlocks() -> void:
	var unlocked: int = unlocked_speed_tiers()
	if unlocked == _speed_tiers_unlocked:
		return
	# Only an unlock earned during play is announced — not the ladder a loaded save starts with.
	if unlocked > _speed_tiers_unlocked and _speed_tiers_unlocked > 0:
		var tier: Dictionary = SPEED_TIERS[unlocked - 1]
		_announce("Time control: %s" % str(tier["label"]),
			"The run has reached a scale where %s the base rate is worth having. The new speed is available in the top bar." % str(tier["label"]),
			"speed_tier_%d" % (unlocked - 1))
	_speed_tiers_unlocked = unlocked
	_refresh_speed_buttons()


## How fast a rung actually moves the calendar, in words: game-days a second while a run is still
## measured in days, game-years a second once it is not.
static func speed_pace_text(mult: float) -> String:
	var days_per_sec: float = mult / TIMESCALE_BASE
	if days_per_sec < 365.25:
		return "%s game-days a second" % Units.format_si(days_per_sec, "").strip_edges()
	return "%s game-years a second" % Units.format_si(days_per_sec / 365.25, "").strip_edges()


## Build the speed row in the top bar: one button per rung of the ladder, locked ones included so
## what is still to come is visible from the first minute.
func _setup_speed_buttons() -> void:
	var row := get_node_or_null("main_ui/VBoxContainer3/HBoxContainer/HBoxContainer") as HBoxContainer
	if row == null:
		return
	var group := ButtonGroup.new()
	for i in range(SPEED_TIERS.size()):
		var b := Button.new()
		b.text = str(SPEED_TIERS[i]["label"])
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(54, 36)
		b.pressed.connect(set_speed_tier.bind(i))
		row.add_child(b)
		_speed_buttons.append(b)
	_speed_tiers_unlocked = unlocked_speed_tiers()
	_refresh_speed_buttons()


## Keep the row in step with what is unlocked and what is selected.  A locked button stays in
## place and says which year opens it.
func _refresh_speed_buttons() -> void:
	var top: int = unlocked_speed_tiers() - 1
	for i in range(_speed_buttons.size()):
		var b: Button = _speed_buttons[i]
		var tier: Dictionary = SPEED_TIERS[i]
		b.disabled = i > top
		b.button_pressed = i == _speed_tier
		b.modulate = Color(1.0, 1.0, 1.0, 1.0 if i <= top else 0.45)
		b.tooltip_text = ("%s the base rate — %s" % [
				str(tier["label"]), speed_pace_text(float(tier["mult"]))]) \
			if i <= top else \
			"Locked until the year %s" % TimelineCanvas.fmt_year(float(tier["year"]))

# ── Extinction events ─────────────────────────────────────────────────────────

## The Sun's radius in AU at a year, from the star's own state (mass included).  Kept as a method
## because the engulfment checks below read it every year.
func _get_sun_radius_au(y) -> float:
	return SolarSystem.sun_radius_au(float(y))


# ── Star lifting ──────────────────────────────────────────────────────────────

## Total power the lifters standing on the Sun would draw if the reserve could feed them, in
## watts.  Only the ones switched on count, like every other structure, and every tier counts at
## its own rating — a Star Lifter III draws (and lifts) far more than the base model.
func star_lift_demand_w() -> float:
	return _sun_structure_total("star_lift_power")


## Total power the core mixing arrays would draw, in watts.
func star_husbandry_demand_w() -> float:
	return _sun_structure_total("husbandry_power")


## Sum one rated figure across everything switched on at the Sun, each tier at its own rating.
## Per kind, off the cached tally: the lifters and the mixers each ask every frame, and counting a
## roster of thousands afresh each time was most of a millisecond apiece.
func _sun_structure_total(key: String) -> float:
	var tally: Dictionary = _planet_tally("sun")
	var total: float = 0.0
	for bname: String in tally:
		var rating: float = float(_find_building_def(bname).get(key, 0.0))
		if rating > 0.0:
			total += rating * float(active_count("sun", bname))
	return total


## Point the star's shade fraction at whatever is standing.  Shades cost nothing to run — they
## are sails holding station on sunlight — so unlike the lifters they need no per-day step, only
## to be kept in step with the roster.
func _sync_star_shades() -> void:
	SolarSystem.set_star_shade(_sun_structure_total("shade_fraction"))
	# The Shkadov mirror is a sail too, and like the shades it costs nothing to run — it only
	# has to be standing.  Its coverage is what decides how hard the star is pushed.
	SolarSystem.set_star_mirror_coverage(_sun_structure_total("mirror_coverage"))


## Run the core mixing arrays for this slice: energy in, stellar age off the clock.  Like the
## lifters they spend from the reserve, and short of power they simply do less.
func _run_husbandry(delta_days: float) -> void:
	_husbandry_rate_w = 0.0
	var demand_w: float = star_husbandry_demand_w()
	if demand_w <= 0.0 or delta_days <= 0.0:
		return
	var want: float = demand_w * delta_days
	var have: float = float(ResearchTree.resources.get("energy", 0.0))
	var spend: float = minf(want, maxf(have, 0.0))
	if spend <= 0.0:
		return
	var years: float = StarModel.years_rejuvenated(spend * DAY_SECONDS)
	var gained: float = SolarSystem.rejuvenate_star(years)
	if gained <= 0.0:
		return
	if gained < years:
		spend *= gained / years            # nothing left to undo; charge only for what was
	ResearchTree.resources["energy"] = have - spend
	_husbandry_rate_w = spend / delta_days


## Run the lifters for this slice.  They draw from the civilisation's energy reserve and turn
## what they get into mass off the Sun — at the binding energy of the material removed, so the
## exchange rate is physics rather than a dial.  Short of power they simply lift less, the way a
## plant short of fuel simply makes less.
##
## The mass goes two places at once: off the star (which dims it and, far more usefully, defers
## its death) and into the Sun's inventory as hydrogen, which is what was lifted.
func _run_star_lifters(delta_days: float) -> void:
	_star_lift_rate_w = 0.0
	var demand_w: float = star_lift_demand_w()
	if demand_w <= 0.0 or delta_days <= 0.0:
		return
	# The reserve is held in watt-days, so demand converts straight across.
	var want: float = demand_w * delta_days
	var have: float = float(ResearchTree.resources.get("energy", 0.0))
	var spend: float = minf(want, maxf(have, 0.0))
	if spend <= 0.0:
		return
	var mass_msun: float = StarModel.mass_lifted_msun(spend * DAY_SECONDS)
	# Never lift past the floor: take only what there is room for, and pay only for that.
	var before: float = SolarSystem.star_mass_msun
	var taken: float = SolarSystem.lift_star_mass(mass_msun)
	if taken <= 0.0:
		return
	if taken < mass_msun:
		spend *= taken / mass_msun
	ResearchTree.resources["energy"] = have - spend
	_star_lift_rate_w = spend / delta_days
	# What came off the star is hydrogen, and it lands where it was caught.  Through
	# _add_stockpile so the Matter pool counts it: written straight into the inventory, it was
	# mass the pool had never been given, and spending it later took out grams that were never
	# put in.
	var lifted_kg: float = taken * StarModel.SUN_MASS_KG
	_add_stockpile("H2", lifted_kg * 1000.0, "sun")
	_note_dug("sun", "H2", lifted_kg * 1000.0)   # new matter, like a mine's, for the Matter cap
	_announce_star_lifting(before)


## Let the mirror push for this slice, and say so at every light-year.  The engine spends
## nothing, so unlike the lifters there is no reserve to draw on — it just runs.
func _run_star_thrust(delta_days: float) -> void:
	if SolarSystem.star_mirror_coverage <= 0.0:
		return
	# Aim at the last star the player pointed it at; with no aim it does nothing, since a thruster
	# pushing in no particular direction is just a way to lose a solar system.
	if SolarSystem.star_thrust_dir.length_squared() <= 0.0:
		return
	var before: float = SolarSystem.star_drift_dist_ly
	SolarSystem.advance_star_thrust(delta_days)
	var now: float = SolarSystem.star_drift_dist_ly
	# The cluster shell is streamed around wherever Sol has got to, so it has to be told.  Free
	# while Sol is well inside its own cluster; it only does real work on a border crossing.
	StarMapPanel.set_cluster_origin(SolarSystem.sol_position())
	if floori(now) > floori(before) and now >= 1.0:
		_announce("Sol has moved %s light-years" % Units.format_si(now, "").strip_edges(),
			"The Shkadov mirror has shifted the solar system %s light-years from where it began, at %s. Every distance measured from Sol has moved with it." % [
				Units.format_si(now, "").strip_edges(),
				Units.format_si(SolarSystem.star_velocity_ms, "m/s")],
			"star_drift_%d" % floori(now))


## Aim the thruster at a star, from the star map.  The heading is fixed when it is set: the
## mirrors push that way until they are aimed somewhere else, and the target star keeps moving on
## its own, so an aim is a heading rather than a guarantee of arrival.
func aim_star_thruster(star_name: String) -> bool:
	var entry: Dictionary = _star_lookup(star_name)
	if entry.is_empty() or not entry.has("pos"):
		return false
	var heading: Vector3 = (entry["pos"] as Vector3) - SolarSystem.sol_position()
	if heading.length_squared() <= 0.0:
		return false
	SolarSystem.aim_star_thrust(heading, star_name)
	_announce("Thruster aimed at %s" % star_name,
		"The Shkadov mirror is trimmed to push Sol towards %s, %s light-years away. The aim is a heading, not a guidance system: it holds until it is set again, and the star does not stop when it gets there." % [
			star_name, Units.format_si(heading.length(), "").strip_edges()],
		"star_aim_%s_%s" % [star_name, year])
	return true


## Tell the player when the work has actually moved something: every whole percent of Sol that
## has come off.  Silent between milestones — this is a process measured in geological time and
## a notice per tick would be a flood.
func _announce_star_lifting(mass_before: float) -> void:
	var pct_before: int = int(floor((1.0 - mass_before) * 100.0))
	var pct_now: int = int(floor((1.0 - SolarSystem.star_mass_msun) * 100.0))
	if pct_now <= pct_before or pct_now <= 0:
		return
	# Below the helium-ignition mass there is no giant branch, and the tip's year is INF: there is
	# no date to print, only the fact that it does not come.
	if not SolarSystem.sun_fate_dates_known():
		_announce("Star lifting: %d%% of Sol removed" % pct_now,
			"The lifters have taken %d%% of the Sun's mass. It burns at %.2f of its old light. At %.2f M☉ it has no giant phase, and the red-giant tip does not come." % [
				pct_now, StarModel.luminosity_mult(SolarSystem.star_mass_msun),
				SolarSystem.star_mass_msun],
			"star_lift_%d" % pct_now)
		return
	_announce("Star lifting: %d%% of Sol removed" % pct_now,
		"The lifters have taken %d%% of the Sun's mass. It burns at %.2f of its old light, and the red-giant tip now falls in year %s — %s later than it would have." % [
			pct_now, StarModel.luminosity_mult(SolarSystem.star_mass_msun),
			Units.format_si(SolarSystem.sun_red_giant_year(), "yr"),
			Units.format_si(SolarSystem.sun_red_giant_year() - StarModel.RED_GIANT_AGE, "yr")],
		"star_lift_%d" % pct_now)


## The year the Sun reaches the red-giant tip and Earth's orbit — 7.59 B for a pristine star,
## later once mass has been lifted.
func sun_red_giant_year() -> int:
	return _year_or_never(SolarSystem.sun_red_giant_year())


## When the HUD should start warning about it: a million stellar years out.
func sun_warning_year() -> int:
	return _year_or_never(SolarSystem.sun_warning_year())


## The year the envelope is ejected and everything left in the system dies.
func sun_nebula_year() -> int:
	return _year_or_never(SolarSystem.sun_nebula_year())


## The latest year an int can hold, standing for "never" in the three dates above.
const NEVER_YEAR: int = 9223372036854775807

## A fate date as a whole year.  SolarSystem answers INF for a star with no giant phase, and
## int(INF) is the most NEGATIVE int, which made "never" the earliest year there is: every
## `year >= sun_nebula_year()` came out true.  The largest int keeps those comparisons false.
static func _year_or_never(y: float) -> int:
	if is_nan(y) or y >= 9.0e18:
		return NEVER_YEAR
	return int(y)

## Called every in-game year (and from fast mode). Safe to call repeatedly.
func _check_extinction_events() -> void:
	if game_over:
		return

	# The Sun's photosphere physically swallows any planet inside its radius — destroy them
	# (and their moons/infrastructure) whether or not humanity is still there.
	#
	# The largest it has been since the last check, not its size now: at speed one tick covers
	# tens of thousands of years, and the red-giant tip is past Earth's orbit for under a million.
	# A clock that moved backwards (a new run, the console) starts the span afresh.
	var since = _extinction_checked_year
	if since < 0 or since > year:
		since = year
	_extinction_checked_year = year
	var sun_au: float = SolarSystem.sun_peak_radius_au(float(since), float(year))
	_destroy_engulfed_planets(sun_au)

	# ── Sun Red Giant ─────────────────────────────────────────────────────────
	# Extinction fires when every inhabited planet (Earth + colonies) is inside
	# the Sun's expanding radius.  Colonising outer worlds buys real time:
	#   Mars survives until ~7.6 B yr, Jupiter until ~7.8 B yr, etc.
	if not has_left_solar_system:
		var inhabited: Array = (["earth"] as Array) + colonized_planets
		var engulfed: Array = []
		for pname: String in inhabited:
			if sun_au >= PLANET_ORBIT_AU.get(pname.to_lower(), 9999.0):
				engulfed.append(pname.capitalize())
		if engulfed.size() == inhabited.size() and not engulfed.is_empty():
			var planet_str: String
			if engulfed.size() == 1:
				planet_str = engulfed[0]
			elif engulfed.size() == 2:
				planet_str = "%s and %s" % [engulfed[0], engulfed[1]]
			else:
				planet_str = ", ".join(engulfed.slice(0, engulfed.size() - 1)) \
					+ ", and " + engulfed[engulfed.size() - 1]
			var cause: String
			var event_line: String
			if year >= sun_nebula_year():
				cause = "Planetary nebula"
				event_line = "Sol has ejected its outer envelope. System-wide ultraviolet flux exceeds habitable tolerance."
			else:
				cause = "Solar envelope expansion"
				event_line = "Sol's photosphere now encloses the orbit of %s." % planet_str
			# Sol's death ends the run only if the species holds nothing outside the system — every
			# kind of holding, not just individually-simulated colony worlds.  A civilisation spread
			# across clusters and galaxy regions outlives its home star.
			var beyond: int = _holdings_beyond_sol()
			if beyond > 0:
				has_left_solar_system = true   # stops this check re-firing
				_announce(cause,
					"%s Inhabited worlds in the Sol system: 0. Settled holdings beyond Sol: %d." % [
						event_line, beyond],
					"sol_lost_%s_%s" % [cause, year])
			elif year >= sun_nebula_year():
				trigger_game_over(cause, event_line + " Inhabited worlds: 0. Remnant: white dwarf, cooling.")
			else:
				trigger_game_over(cause, event_line + " Inhabited worlds outside the photosphere: 0.")

## Planets (and their moons/infrastructure) whose orbit the Sun's photosphere has swallowed.
const _PLANET_NAMES: Array = ["mercury", "venus", "earth", "mars", "asteroid_belt",
	"jupiter", "saturn", "uranus", "neptune", "kuiper_belt"]
var _engulfed_planets: Dictionary = {}   # planet name → true once destroyed by the Sun
## The year _check_extinction_events last ran for, so the next one can take the photosphere's peak
## over the span between them.  -1 until the first check.
var _extinction_checked_year = -1

## Destroy any planet now inside the Sun's radius: remove its 3-D body (moons, rings, orbital
## infrastructure, orbit line) and wipe its colony, population and roster, and its moons' with
## it.  Idempotent per planet.
func _destroy_engulfed_planets(sun_au: float) -> void:
	var planets := get_node_or_null("WorldRoot/Planets")
	var changed: bool = false
	for pname: String in _PLANET_NAMES:
		if sun_au < float(PLANET_ORBIT_AU.get(pname, 9999.0)):
			continue
		if planets:
			var pnode := planets.get_node_or_null(pname)
			if pnode and pnode.has_method("engulf"):
				pnode.engulf()   # visual destruction (idempotent via the planet's own guard)
		if not _engulfed_planets.has(pname):
			_engulfed_planets[pname] = true
			_clear_world_holdings(pname)    # all life on it, and everything built there
			changed = true
			_announce("World destroyed",
				"%s falls within Sol's photosphere." % pname.capitalize(),
				"engulf_%s_%s" % [pname, year])
		# Its moons go with it: they orbit inside the same photosphere.  Walked for every engulfed
		# planet rather than only the newly engulfed one, so a save written before moons were
		# taken with their planet catches up on its next year.
		for mid: String in PlanetData.MOON_NAMES:
			if not mid.begins_with(pname + "_moon_") or _engulfed_planets.has(mid):
				continue
			_engulfed_planets[mid] = true
			var held: bool = colonized_planets.has(mid) or world_pop.has(mid)
			_clear_world_holdings(mid)
			changed = true
			if held:
				_announce("World destroyed",
					"%s falls within Sol's photosphere with %s." % [
						_body_display_name(mid), pname.capitalize()],
					"engulf_%s_%s" % [mid, year])
	if changed:
		_refresh_launch_endpoints()

## Pause the game and display the extinction screen.  Unconditional: callers decide whether the
## species survives somewhere else (see _check_extinction_events and _check_incoming_attacks),
## so the developer console's extinction commands always end the run.
func trigger_game_over(cause: String, description: String) -> void:
	if game_over:
		return
	_grant_ending_achievement(cause)
	game_over          = true
	SolarSystem.paused = true
	_refresh_stats()
	# Record the final moment, then mirror the run's history onto the extinction screen.
	statistics_page.push_snapshot(year, stats)
	game_over_screen.set_graph_history(statistics_page.get_graph())
	game_over_screen.show_game_over(cause, description, year, stats, _people_ever_lived,
		run_summary(), run_summary_text())

## Called when the player presses "Start New Civilization" on the game-over screen.
##
## Reloads the scene rather than resetting in place.  An in-place reset left behind everything
## start_new_game doesn't know about — planets the Sun had swallowed stayed hidden, the star
## lookup kept the previous galaxy's positions, panels kept their old state.  A fresh scene has
## none of that; the autoloads (research tree, star catalogue) are reset by start_new_game.
## The setup-screen choices in GameSession carry over, so the new run uses the same terms; a load
## puts the loaded run's choices there, so that holds for a run that was loaded too.
func _on_restart_requested() -> void:
	SolarSystem.paused = false
	SolarSystem.ui_paused = false
	get_tree().paused = false
	GameSession.should_load_on_start = false
	get_tree().change_scene_to_file("res://node_3d.tscn")

## Called in fast mode: bulk-advance the game by years_advanced years per frame.
## The fast-mode counterpart to advance_day(): called once per frame with however many years
## the clock just crossed, which in fast mode can be millions.
##
## `_years_advanced` is unused and underscored rather than removed.  Everything below works off
## the CURRENT state — the Sun's radius against the inhabited worlds, the year against each
## schedule — rather than off the size of the jump, so the count has nothing to do here.  It
## stays in the signature because it is what makes the call meaningful to read at the two places
## that make it, and it is the obvious thing to reach for if any of this work ever has to scale
## with the gap instead of being evaluated at the far end of it.
func _on_years_advanced_fast(_years_advanced) -> void:
	_advance_star_formation()   # fast-forward can cross many stellar generations at once
	_refresh_stats()
	# Snapshot interval scales with the timescale so that roughly the same
	# real-world time separates every graph point no matter how fast the sim runs.
	# Formula: interval = FAST_THRESHOLD / seconds_per_day, meaning one snapshot
	# per ~1 real second of gameplay.  At the slowest timescale (1e-9 s/day) this
	# works out to ~500 000 game-years between points; at the fast-mode boundary
	# (5e-4 s/day) it collapses back to 1 year, matching normal-mode behaviour.
	var snapshot_interval: int = maxi(1, int(FAST_THRESHOLD / SolarSystem.seconds_per_day))
	if year - _last_snapshot_year >= snapshot_interval:
		statistics_page.push_snapshot(year, stats)
		_last_snapshot_year = year
	_check_extinction_events()
	if not game_over:
		_process_launch_arrivals()   # in-system flights land on this clock too
		# Automation is not run here.  _process's per-frame game-day block runs it on both
		# clocks, this one included; a second call here ran every build rule twice and could
		# start two launches on a frame that crossed a year.
		_check_population_splits()
		# The one thing in this function that DOES scale with the gap: selection is a rate, and
		# a fast-mode frame can cross a million years of it.
		_advance_lineages(maxf(float(_years_advanced), 1.0))
		_advance_colony_economy(maxf(float(_years_advanced), 1.0))
		_advance_allegiance(maxf(float(_years_advanced), 1.0))
		_check_lineage_transfers()
		_check_interstellar_arrivals()
		_check_interstellar_attacks()
		_check_allied_strikes()
		_process_aliens()
		_update_regions()
		_advance_front(maxf(float(_years_advanced), 1.0))
		_check_incoming_attacks()
		_apply_doctrine()
		_apply_alliance_punishment()
		_check_probe_arrivals()
		_check_message_arrivals()
		_check_asteroid_impact()
		_check_pandemic()
		_check_nuclear_war()
		_check_ai_runaway()
		# Both clocks, for the reason _process_launch_arrivals documents: fast mode is where a
		# run actually crosses the deep-time thresholds, and an achievement that only the day
		# clock could grant would be unreachable in the era it is about.
		_check_achievements()
		_update_peaks()
		# Once a frame at most, and no more than the open map pushes it.  A fast frame crosses
		# many years, and Sol moves far enough over them that every push goes over the whole
		# colony roster again (_push_observation_range): 21 ms at five thousand colonies.
		var now_ms: int = Time.get_ticks_msec()
		if now_ms - _obs_pushed_ms >= int(UI_REFRESH_SEC * 1000.0):
			_obs_pushed_ms = now_ms
			_push_observation_range()
		if timeline_panel and timeline_panel.visible:
			timeline_panel.set_current_year(year)

## Process all active manufacturing jobs: consume inputs from compound_inventory
## and the main resource pools, then deposit outputs.  `delta_days` is elapsed
## game-days, so recipe throughput scales with the timescale like everything else.
##
## The capacity half runs with no jobs at all: a world with nothing on its lines still has its
## capacity, and the Production tab reads it from _last_mc_state.
func _process_production(delta_days: float) -> void:
	var panel_open: bool = production_panel.is_visible_in_tree()   # gate per-frame UI churn on visibility (it's a tab now)
	var lines_energy_wd: float = 0.0   # what the lines took from the reserve, for net_energy_w

	# ── Per-planet Manufacturing Capacity (MC) ────────────────────────────────
	# Each job demands "work" per day (≈ its material throughput).  A world's capacity
	# is its manual base plus its factories, scaled by automation and by how well the
	# civilisation's single finite labour force can staff all built capacity.  When a
	# planet's demand exceeds its capacity, every job there is throttled in proportion,
	# so MC acts as a per-day rate cap — identical behaviour at any timescale.
	var demand: Dictionary = {}              # planet → Σ rate × work
	# A job on a world that has gone is skipped in every pass below.  _clear_world_holdings drops
	# such lines, but a save written before it did still carries them, and they ran on the dead
	# world's manual capacity and the civilisation's grid.
	for job in _production_jobs:
		var r := _find_recipe_by_name(job.get("recipe", ""))
		if r.is_empty():
			continue
		var jp: String = str(job.get("planet", "earth"))
		if _world_gone(jp):
			continue
		# Rates are in normalised units (1× = 1 g of product/day), so the work a job demands
		# scales with the same factor its throughput does.
		var dk: String = jp + "|" + _recipe_pool(r)
		demand[dk] = float(demand.get(dk, 0.0)) \
			+ float(job.get("rate", 1.0)) * RecipeData.scale(r) * _recipe_work(r)

	var automation: float = _automation_factor()
	# One finite labour force staffs all built capacity; automation lowers the workers
	# each unit needs, so a heavily-automated economy decouples manufacturing from
	# population — a shrinking species can still grow its industry past the pop peak.
	var staffing: float = _mc_staffing()
	# The worlds whose floor the labour bill pays for (_mc_staffing): every world with a roster.
	# A line anywhere else has no capacity at all.  Every world named by a job used to get
	# BASE_MC of its own, which nobody staffed — a line on Luna ran on a free second floor drawing
	# Earth's stores, and one on an unsettled Mercury smelted with no one there.
	var capacity_planets: Dictionary = {}
	for p: String in _cached_planet_built_mc:
		capacity_planets[p] = true

	# Per-planet throttle factor (computed once, reused for every job on that world).
	# Each world has THREE independent pools — factory, arable, pasture — and a job is only
	# throttled by the one it actually draws on.  A steel line running flat out cannot slow the
	# harvest, and a famine cannot stall the smelters.
	var pool_left: Dictionary = {}     # planet|pool → capacity still unclaimed
	_last_mc_state = {}
	for p: String in capacity_planets:
		for pool: String in ["mc", "farm", "ranch"]:
			var cap: float = _pool_built(pool, p) * automation * staffing
			var key: String = p + "|" + pool
			pool_left[key] = cap
			var d: float = float(demand.get(key, 0.0))
			if pool == "mc":
				_last_mc_state[p] = {"capacity": cap, "demand": d}
			else:
				_last_mc_state[key] = {"capacity": cap, "demand": d}

	# Capacity is handed out in LIST ORDER, not shared out evenly: the first line on a world
	# takes what it needs and the next one gets the remainder.  That is what makes the order
	# in the Production panel a priority — move a job up and it is served first when the world
	# cannot run everything, move it down and it is what gets cut.
	var throttle: Dictionary = {}
	for job in _production_jobs:
		var jr := _find_recipe_by_name(job.get("recipe", ""))
		if jr.is_empty() or _world_gone(str(job.get("planet", "earth"))):
			continue
		var jkey: String = str(job.get("planet", "earth")) + "|" + _recipe_pool(jr)
		var want: float = float(job.get("rate", 1.0)) * RecipeData.scale(jr) * _recipe_work(jr)
		var left: float = float(pool_left.get(jkey, 0.0))
		if want <= 0.0:
			throttle[int(job.get("id", -1))] = 1.0
			continue
		var got: float = clampf(left, 0.0, want)
		throttle[int(job.get("id", -1))] = got / want
		pool_left[jkey] = maxf(0.0, left - got)

	# ── Run each job at its MC-throttled effective rate ────────────────────────
	for job in _production_jobs:
		var recipe := _find_recipe_by_name(job.get("recipe", ""))
		if recipe.is_empty():
			continue
		# A job runs on a specific planet, drawing from and feeding that planet's
		# inventory (global resources like energy are shared).
		var planet: String = str(job.get("planet", "earth"))
		if _world_gone(planet):
			continue
		var mc_throttle: float = float(throttle.get(int(job.get("id", -1)), 1.0))
		# Normalised rate: the slider's 1× is one gram of product per day, whatever the
		# recipe's raw stoichiometry says.
		var rate: float = float(job.get("rate", 1.0)) * RecipeData.scale(recipe) * mc_throttle
		var inputs: Dictionary = recipe.get("inputs", {})

		# Run the job for as much of this game-time slice as the inputs allow, instead
		# of all-or-nothing.  Over long timescales delta_days is enormous and inputs
		# arrive concurrently (mine → smelter → factory), so a full-slice buffer never
		# exists up front — producing the affordable fraction keeps the chain flowing
		# and lets resources accumulate correctly at any timescale.
		var run_days: float = delta_days
		var bottleneck: String = ""
		for key: String in inputs:
			var per_day: float = float(inputs[key]) * rate
			if per_day <= 0.0:
				continue
			var affordable_days: float = _get_stockpile(key, planet) / per_day
			if affordable_days < run_days:
				run_days = affordable_days
				bottleneck = key
		run_days = maxf(0.0, run_days)

		# Status priority: an input shortage is shown first; otherwise, if the world's
		# manufacturing capacity is the limit, flag that; else the job runs clean.  Only
		# pushed while the panel is open — updating (and re-shaping) hidden labels every
		# frame per job was the main cost that made building/producing stutter.
		if panel_open:
			var job_id := int(job.get("id", 0))
			if bottleneck != "":
				production_panel.set_job_status(job_id, false, bottleneck)
			elif mc_throttle < 0.999:
				production_panel.set_job_status(job_id, false, "capacity")
			else:
				production_panel.set_job_status(job_id, true, "")

		if run_days <= 0.0 or rate <= 0.0:
			continue

		for key: String in inputs:
			_deduct_stockpile(key, float(inputs[key]) * rate * run_days, planet)
			if key == "energy":
				lines_energy_wd += float(inputs[key]) * rate * run_days
		var outputs: Dictionary = recipe.get("outputs", {})
		for key: String in outputs:
			_add_stockpile(key, float(outputs[key]) * rate * run_days, planet)

	_lines_energy_rate_w = lines_energy_wd / delta_days if delta_days > 0.0 else 0.0
	if panel_open:
		production_panel.set_mc_state(_last_mc_state)

## O(1) recipe-def lookup via the pre-built cache (see _init_building_cache).
func _find_recipe_by_name(recipe_name: String) -> Dictionary:
	return _recipe_cache.get(recipe_name, {})

## Which capacity pool a recipe draws on.  Growing something is limited by land and season,
## not by factory floor, so agriculture and livestock have their own pools — and a world with
## a thousand factories is no closer to feeding itself for having them.
const RECIPE_POOL: Dictionary = {"agriculture": "farm", "livestock": "ranch"}

func _recipe_pool(recipe: Dictionary) -> String:
	return str(RECIPE_POOL.get(str(recipe.get("category", "")), "mc"))

## Whether a production line on `world` has any capacity to run on: a world with a roster, whose
## factory floor the one workforce staffs (_mc_staffing counts BASE_MC for exactly these).  The
## Production tab asks before it offers to add a line, so it never offers one Game would leave
## idle.  A moon or an unsettled world becomes one with its first structure.
func production_site(world: String) -> bool:
	if world == "" or _world_gone(world):
		return false
	if _prod_dirty:
		_recompute_production_cache()
	return _cached_planet_built_mc.has(world)

## Built capacity of one pool on one world, before automation and staffing.
##
## Arable and pasture count only the share of a powered farm's inputs that is being met.  Every
## switched-on Climate-Controlled Farm used to count in full with no CO₂, NH₃ or power to run it,
## while the build panel reported it as not running.
func _pool_built(pool: String, planet: String) -> float:
	match pool:
		"farm":  return maxf(0.0, float(_cached_planet_built_farm.get(planet, 0.0))
			- _supply_shortfall("farm", planet))
		"ranch": return maxf(0.0, float(_cached_planet_built_ranch.get(planet, 0.0))
			- _supply_shortfall("ranch", planet))
		_:       return BASE_MC + float(_cached_planet_built_mc.get(planet, 0.0))

## How much of a world's farm, habitat or ranch capacity (`part`) stands idle for want of inputs:
## each input-drawing structure's share times the share of its inputs NOT being met this frame
## (the same _fuel_factor the build panel's Active bar shows).  A few kinds a world at most.
func _supply_shortfall(part: String, planet: String) -> float:
	var g: Dictionary = _cached_planet_gated.get(planet, {})
	if g.is_empty():
		return 0.0
	var pfac: Dictionary = _fuel_factor.get(planet, {})
	var off: float = 0.0
	for b_name: String in g:
		off += float((g[b_name] as Dictionary).get(part, 0.0)) \
			* (1.0 - clampf(float(pfac.get(b_name, 1.0)), 0.0, 1.0))
	return off

## Manufacturing "work" one batch of a recipe demands per unit rate — its material
## throughput (sum of inputs except the energy/science it also draws from global pools),
## or an explicit "work" override.  Floored at 1 so every recipe consumes some capacity.
func _recipe_work(recipe: Dictionary) -> float:
	return RecipeData.work(recipe)

## Industrial automation multiplier (≥ 1): raises manufacturing capacity and lowers the
## labour each unit of capacity needs.  Sourced from the industry research lane, so
## self-replicating industry is what finally decouples output from population.
func _automation_factor() -> float:
	return 1.0 + ResearchTree.get_boost("automation")

## Civilisation-wide staffing fraction (0..1): how much of all built capacity the single
## finite labour force can run, with automation lowering the workers each unit needs.
## Shared by _process_production and the planet panel so both show the same numbers.
func _mc_staffing() -> float:
	var total_raw: float = 0.0
	for p: String in _cached_planet_built_mc:
		total_raw += BASE_MC + float(_cached_planet_built_mc[p])
	var labor_need: float = total_raw * LABOR_PER_CAP
	# Fields and pens need hands as much as a factory floor does — and before mechanisation they
	# needed most of them — but at their own rate per work-unit (see FARM_LABOR_PER_CAP).
	var farm_raw: float = 0.0
	for p: String in _cached_planet_built_farm:
		farm_raw += float(_cached_planet_built_farm[p])
	for p: String in _cached_planet_built_ranch:
		farm_raw += float(_cached_planet_built_ranch[p])
	labor_need += farm_raw * FARM_LABOR_PER_CAP
	# Automation lowers the hands every unit of capacity needs, on the land as on the floor.
	labor_need /= maxf(_automation_factor(), 0.001)
	if labor_need <= 0.0:
		return 1.0
	# Robots join the workforce.  They are held in grams like every other crafted good, so the
	# headcount is the stockpile divided by what one masses; each stands in for several people
	# because it works every shift and needs no housing, feeding or rest.  This is what lets
	# industry keep growing after population stops — which it does, at the carrying capacity.
	var robot_hands: float = _player_item_count("Robot") / ROBOT_MASS_G * ROBOT_LABOR_EQUIV
	# The solar system's people, not the galaxy's: an interstellar colony's millions are not on
	# these factory floors, for the same reason its robots are not counted above.
	var hands: float = _solar_population() + robot_hands
	return clampf(hands / labor_need, 0.0, 1.0)

## Effective Manufacturing Capacity (work-units/day) of a world: base + factories,
## times automation, scaled by staffing.
func _planet_mc_capacity(planet: String) -> float:
	return (BASE_MC + float(_cached_planet_built_mc.get(planet, 0.0))) \
		* _automation_factor() * _mc_staffing()

# ── Automation execution ──────────────────────────────────────────────────────
# Standing orders from the AutomationPanel, evaluated once per frame in both normal
# and fast time.  Rules are maintenance targets — build up to a count, keep a number
# of missions in flight — and each only acts when it can afford to, so it self-paces
# against the economy at any timescale.

func _on_automation_changed(rules: Array) -> void:
	_automation_rules = rules
	# Said at once, not on the next UI pass, which does not run while the game is paused.
	if sidebar and sidebar.automation_panel:
		sidebar.automation_panel.set_build_closures(build_closures())

## Toggle autonomous von Neumann colonisation.  Turning it ON kicks off seeding on the next tick;
## turning it OFF stops new seeds but can't recall a swarm already replicating in the void.

func _process_automation(delta_days: float = 0.0) -> void:
	# Cargo already on a route arrives whether or not its rule is still there or switched on: the
	# ships are in the air.
	if not _supply_routes.is_empty():
		_age_supply_routes(delta_days)
	if _automation_rules.is_empty():
		return
	var angles: Dictionary = {}
	var angles_built := false
	for rule_v in _automation_rules:
		var rule: Dictionary = rule_v
		if not bool(rule.get("enabled", true)):
			continue
		match str(rule.get("type", "")):
			"build":
				_run_build_rule(rule)
			"launch":
				if not angles_built:
					angles = _build_orbital_state()
					angles_built = true
				if _is_route_rule(rule):
					_run_supply_route(rule, angles, delta_days)
				else:
					_run_launch_rule(rule, angles)

## Maintain at least rule.target of a building on its world, building one at a time
## while affordable.  Stops the instant a build fails so it never busy-loops when broke.
func _run_build_rule(rule: Dictionary) -> void:
	var planet: String = str(rule.get("planet", "earth"))
	var building: String = str(rule.get("building", ""))
	var target: int = int(rule.get("target", 0))
	var guard: int = 0
	# Count what's already standing AND what's queued, so the rule fills the queue up to
	# the target once and then waits for construction — instead of re-queueing every frame.
	while _count_building(planet, building) + _queued_count(planet, building) < target \
			and guard < target:
		if not try_build(planet, building):
			break
		guard += 1

## Keep rule.keep missions of this kind in flight, launching at most ONE per tick — so a
## rule ramps its fleet up over successive frames (and is naturally paced by how fast the
## origin can supply rockets/fuel) rather than spawning the whole batch in a single frame.
func _run_launch_rule(rule: Dictionary, angles: Dictionary) -> void:
	var mission: String = str(rule.get("mission", ""))
	var origin: String = str(rule.get("origin", "earth"))
	var target: String = str(rule.get("target", ""))
	var keep: int = maxi(1, int(rule.get("keep", 1)))
	if _count_active_launches(mission, origin, target) >= keep:
		return   # fleet already at strength
	_auto_launch(rule, angles)   # one launch per tick; retries next tick if it can afford more

# ── Supply routes ─────────────────────────────────────────────────────────────
#
# A standing Supply Run is a ROUTE: goods moved at a rate, not a string of flights.  As flights
# it launched at most one ship a frame, which at 1× kept its fleet in the air and at 1B× — a
# frame of 180 000 years — sent one hold where the mines feeding it had dug 180 000 years' worth:
# shipping between worlds fell ten-million-fold per game-year while everything it connected kept
# pace.  A route runs on the frame's game-days like the mines and the production lines.
#
#   departures   keep ÷ flight days loads a day (the fleet a rule keeps, each ship one flight's
#                length out), as far as the origin can pay for them; a load costs what one
#                flight does — the rockets, the propellant and the hold, summed per good
#   transit      what has left arrives one flight time later.  Held as segments whose "from" and
#                "to" are days until the first and last of their cargo lands, counted from now and
#                taken down by every frame, so the delay is exact at any year, with no absolute
#                date to lose precision against.  A segment's cargo is spread evenly between the
#                two; at most ROUTE_SEGMENTS of them span a flight's length.
#
# Flights still out from before a rule became a route (an older save) hold their places in the
# fleet until they land.  A one-off Supply Run from the launch panel is still a flight.
#
# A standing Solar Deployment is a route too, with two differences, because what it carries is a
# collector array and the swarm counts them whole: its loads leave whole, the fleet's share of a
# load carried over in "due" until it comes to one, and each reserves its swarm slot as it leaves
# (_pending_swarm, as a flight's does); its road holds panels under ROUTE_PANELS, and they join
# the swarm as each whole one lands ("landed" keeps the part of the next).  "units_out" is what
# the route has reserved and not yet landed, so a load can put _pending_swarm back.

## Route key → { "origin", "target", "transit": [ {"from", "to", "cargo": {good → g}} ],
##   "rate": g/day it delivered over the last frame, "held": why it is not running at strength }
var _supply_routes: Dictionary = {}
## How finely a flight's length of transit is kept: segments a route holds at most, at 1×.
const ROUTE_SEGMENTS: float = 32.0
## The road's key for swarm panels, which land in the swarm rather than in a store.
const ROUTE_PANELS: String = "@panels"

## Whether a launch rule is a route: a mission with a hold, or one that deploys a payload.
func _is_route_rule(rule: Dictionary) -> bool:
	var m: Dictionary = _mission_def(str(rule.get("mission", "")))
	return bool(m.get("cargo", false)) or str(m.get("payload", "")) != ""

func _mission_def(mission: String) -> Dictionary:
	var i: int = _mission_index(mission)
	return MissionData.MISSION_TYPES[i] if i >= 0 else {}

## One key per rule and leg, so a rule id reused for another leg does not inherit a hold.
func _route_key(rule: Dictionary) -> String:
	return "%d|%s|%s" % [int(rule.get("id", 0)), str(rule.get("origin", "")), str(rule.get("target", ""))]

## The goods a launch may carry out of what was asked: only a mission with a hold takes one, and
## no civilisation-wide pool goes in it (MissionData.can_hold).
func _hold_manifest(mission_def: Dictionary, asked: Dictionary) -> Dictionary:
	var manifest: Dictionary = {}
	if not bool(mission_def.get("cargo", false)):
		return manifest
	for res: String in asked:
		if MissionData.can_hold(res):
			manifest[res] = maxf(0.0, SaveSchema.num(asked[res]))
	return manifest

## Grams of Rocket one launch expends: the empty vehicle, and the hold's own mass on top.
func _launch_rocket_mass(rockets: int, manifest: Dictionary) -> float:
	var cargo_mass: float = 0.0
	for res: String in manifest:
		cargo_mass += float(manifest[res])
	var cargo_rockets: int = int(ceil(cargo_mass / MissionData.CARGO_PER_ROCKET_G))
	return float(maxi(0, rockets) + cargo_rockets) * MissionData.ROCKET_UNIT_MASS_G

## Send this frame's loads down a standing Supply Run, and say why it is short if it is.
func _run_supply_route(rule: Dictionary, angles: Dictionary, delta_days: float) -> void:
	var key: String = _route_key(rule)
	var route: Dictionary = _supply_routes.get(key, {})
	if route.is_empty():
		route = {"origin": str(rule.get("origin", "earth")), "target": str(rule.get("target", "")),
			"transit": [], "rate": 0.0, "held": ""}
		_supply_routes[key] = route
	if delta_days > 0.0:
		route["held"] = _route_departures(rule, route, angles, delta_days)

## The departures themselves: "" when the route ran at strength, else what held it back.
func _route_departures(rule: Dictionary, route: Dictionary, angles: Dictionary, delta_days: float) -> String:
	var mission: String = str(rule.get("mission", ""))
	var mission_def: Dictionary = _mission_def(mission)
	var origin: String = str(route["origin"])
	var target: String = str(route["target"])
	if _world_gone(origin):
		return "%s no longer exists" % _body_display_name(origin)
	if _world_gone(target):
		return "%s no longer exists" % _body_display_name(target)
	var arrival: String = str(rule.get("arrival", "orbit"))
	if not MissionData.allows_arrival(mission_def, body_kind(target), arrival):
		return "cannot arrive there"
	var closed: String = _launch_closed(mission_def, target)
	if closed != "":
		return closed
	var fuel_id: String = str(rule.get("fuel", ""))
	if fuel_id == "":
		return "no propellant chosen"
	var manifest: Dictionary = _hold_manifest(mission_def, rule.get("cargo", {}) as Dictionary)
	var payload: String = str(mission_def.get("payload", ""))
	var cargo_mass: float = 0.0
	for res: String in manifest:
		cargo_mass += float(manifest[res])
	if cargo_mass <= 0.0 and payload == "":
		return "the hold is empty"        # a fleet flying nothing would only burn rockets
	# Priced exactly as _auto_launch prices one flight of the rule.
	var m_idx: int = _mission_index(mission)
	var origin_cap: String = origin.capitalize()
	var target_cap: String = target.capitalize()
	var mods: Dictionary = _planet_launch_mods(origin)
	var cost_mult: float = float(mods.get("cost", 1.0))
	var duration: int = LaunchPlanner.duration_days(origin_cap, target_cap, arrival,
		_fuel_accel(fuel_id), angles, 0.0, float(mods.get("duration", 1.0)))
	if duration <= 0:
		return "no such transfer"
	var bill: Dictionary = {}
	bill[fuel_id] = LaunchPlanner.propellant_mass(m_idx, origin_cap, target_cap, angles, 0.0,
		cost_mult, fuel_id)
	bill["Rocket"] = float(bill.get("Rocket", 0.0)) \
		+ _launch_rocket_mass(LaunchPlanner.rockets(m_idx, origin_cap, target_cap, cost_mult), manifest)
	for res: String in manifest:
		bill[res] = float(bill.get(res, 0.0)) + float(manifest[res])
	var per_load: int = maxi(1, int(mission_def.get("payload_per_launch", 1)))
	if payload != "":
		bill[payload] = float(bill.get(payload, 0.0)) \
			+ float(per_load) * MissionData.PAYLOAD_MASS_PER_UNIT
	# The fleet, less any of its ships still flying as flights from before it was a route.
	var ships: int = maxi(1, int(rule.get("keep", 1))) - _count_active_launches(mission, origin, target)
	if ships <= 0:
		return ""
	var loads: float = float(ships) * delta_days / float(duration)
	if payload != "":
		return _route_deploy(route, bill, per_load, loads, ships, origin, float(duration), delta_days)
	var short: String = ""
	for res: String in bill:
		var per: float = float(bill[res])
		if per <= 0.0:
			continue
		var can: float = maxf(0.0, _get_stockpile(res, origin)) / per
		if can < loads:
			loads = can
			short = res
	if loads > 0.0:
		for res: String in bill:
			_deduct_stockpile(res, float(bill[res]) * loads, origin)
		var cargo: Dictionary = {}
		for res: String in manifest:
			cargo[res] = float(manifest[res]) * loads
		_route_ship(route, cargo, float(duration), delta_days)
	return "" if short == "" else "short of %s" % TradeData.display_name(short)

## A deployment route's departures: whole loads only, each reserving its slot in the swarm.
func _route_deploy(route: Dictionary, bill: Dictionary, per_load: int, loads: float, ships: int,
		origin: String, duration: float, delta_days: float) -> String:
	var due: float = SaveSchema.num(route.get("due", 0.0)) + loads
	var n: float = floorf(due)
	var short: String = ""
	var room: float = floorf(float(swarm_room()) / float(per_load))
	if room < n:
		n = room
		short = "the swarm has no room"
	for res: String in bill:
		var per: float = float(bill[res])
		if per <= 0.0:
			continue
		var can: float = floorf(maxf(0.0, _get_stockpile(res, origin)) / per)
		if can < n:
			n = can
			short = "short of %s" % TradeData.display_name(res)
	n = maxf(n, 0.0)
	# What could not go waits, up to a fleet's worth: a route held up does not bank a backlog.
	route["due"] = minf(due - n, float(ships))
	if n > 0.0:
		for res: String in bill:
			_deduct_stockpile(res, float(bill[res]) * n, origin)
		var units: int = int(n) * per_load
		route["units_out"] = SaveSchema.whole(route.get("units_out"), 0) + units
		_pending_swarm += units
		_route_ship(route, {ROUTE_PANELS: float(units)}, duration, delta_days)
	return short

## Panels landing at the Sun: each whole one joins the swarm and gives back the slot it held.
func _land_panels(route: Dictionary, amt: float) -> void:
	var landed: float = SaveSchema.num(route.get("landed", 0.0)) + amt
	var whole: int = int(floorf(landed + 1.0e-6))
	if whole > 0:
		landed = maxf(0.0, landed - float(whole))
		route["units_out"] = maxi(0, SaveSchema.whole(route.get("units_out"), 0) - whole)
		_pending_swarm = maxi(0, _pending_swarm - whole)
		solar_satellites_deployed = clampi(
			solar_satellites_deployed + whole, 0, _swarm_max() - _swarm_built())
		_mark_prod_dirty()   # the swarm beams back more power
	route["landed"] = landed

## Put a frame's departures on the route: they left evenly through the frame, so they land evenly
## over [duration − frame, duration] from now, and whatever of that is already past is unloaded.
func _route_ship(route: Dictionary, cargo: Dictionary, duration: float, delta_days: float) -> void:
	var transit: Array = route["transit"]
	var seg: Dictionary = {}
	if not transit.is_empty():
		var last: Dictionary = transit.back()
		# Merged into the last segment while the two together span no more than a
		# ROUTE_SEGMENTS-th of a flight — and only if they meet, which a change of window does
		# not guarantee.
		var bucket: float = duration / ROUTE_SEGMENTS
		if duration - float(last["from"]) <= bucket \
				and absf(float(last["to"]) - (duration - delta_days)) <= bucket:
			seg = last
			seg["to"] = maxf(float(seg["to"]), duration)
			var held: Dictionary = seg["cargo"]
			for res: String in cargo:
				held[res] = float(held.get(res, 0.0)) + float(cargo[res])
	if seg.is_empty():
		seg = {"from": duration - delta_days, "to": duration, "cargo": cargo}
		transit.append(seg)
	var got: float = _route_unload(route, seg)
	if got > 0.0:
		route["rate"] = float(route.get("rate", 0.0)) + got / maxf(delta_days, 1.0e-9)
	if (seg["cargo"] as Dictionary).is_empty() or float(seg["to"]) <= 0.0:
		transit.erase(seg)

## Take every route's transit on by a frame, unloading what has arrived; a route nobody keeps
## any more is dropped once its last hold is in.
func _age_supply_routes(delta_days: float) -> void:
	var live: Dictionary = {}
	for rule_v in _automation_rules:
		if rule_v is Dictionary and str((rule_v as Dictionary).get("type", "")) == "launch":
			live[_route_key(rule_v)] = true
	for key: String in _supply_routes.keys():
		var route: Dictionary = _supply_routes[key]
		var transit: Array = route.get("transit", [])
		var got: float = 0.0
		if delta_days > 0.0:
			for seg: Dictionary in transit:
				seg["from"] = SaveSchema.num(seg.get("from", 0.0)) - delta_days
				seg["to"] = SaveSchema.num(seg.get("to", 0.0)) - delta_days
				got += _route_unload(route, seg)
			route["transit"] = transit.filter(func(s: Dictionary) -> bool:
				return float(s["to"]) > 0.0 and not (s.get("cargo", {}) as Dictionary).is_empty())
			route["rate"] = got / delta_days
		if (route["transit"] as Array).is_empty() and not live.has(key):
			# Everything it sent has landed, so this is nothing; but a slot left reserved by
			# a rounding would be a slot the swarm never got back.
			_pending_swarm = maxi(0, _pending_swarm - SaveSchema.whole(route.get("units_out"), 0))
			_supply_routes.erase(key)

## Unload the part of a segment that has arrived (everything with no days left to run) at the
## target — or, with the target gone, back where it came from — and keep the rest in transit.
func _route_unload(route: Dictionary, seg: Dictionary) -> float:
	var from: float = float(seg["from"])
	var to: float = float(seg["to"])
	var frac: float = 0.0
	if to <= 0.0:
		frac = 1.0
	elif from < 0.0:
		frac = -from / (to - from)
	if frac <= 0.0:
		return 0.0
	var cargo: Dictionary = seg.get("cargo", {})
	var target: String = str(route.get("target", ""))
	var unload_at: String = target
	if _world_gone(target):
		unload_at = _cargo_home(str(route.get("origin", HOME_WORLD)))
	var got: float = 0.0
	for res: String in cargo.keys():
		var have: float = maxf(0.0, SaveSchema.num(cargo[res]))
		var amt: float = have * frac
		if res == ROUTE_PANELS:
			if amt > 0.0:
				_land_panels(route, amt)
				got += amt
		elif amt > 0.0 and unload_at != "":
			_add_stockpile(res, amt, unload_at)
			got += amt
		if frac >= 1.0 or have - amt <= 0.0:
			cargo.erase(res)
		else:
			cargo[res] = have - amt
	seg["from"] = maxf(from, 0.0)
	if got > 0.0:
		grant_achievement("small_step")      # as a flight's landing does
		if unload_at != target and not bool(route.get("returned", false)):
			route["returned"] = true
			_announce("Supply route ended",
				"%s no longer exists. Cargo still on its way is unloaded at %s." % [
					_body_display_name(target), _body_display_name(unload_at)],
				"route_gone_%s_%s" % [str(route.get("origin", "")), target])
	return got

## A loaded route table with anything malformed taken out: a route needs its two ends, a segment
## its two times, and a hold of goods by weight.  What is left is what the run that wrote it had.
func _clean_supply_routes(routes: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in routes:
		var r: Variant = routes[key]
		if not (r is Dictionary) or not ((r as Dictionary).get("origin") is String) \
				or not ((r as Dictionary).get("target") is String):
			continue
		var transit: Array = []
		var raw: Variant = (r as Dictionary).get("transit", [])
		if raw is Array:
			for s: Variant in raw:
				if not (s is Dictionary) or not ((s as Dictionary).get("cargo") is Dictionary):
					continue
				var cargo: Dictionary = {}
				var c: Dictionary = (s as Dictionary)["cargo"]
				for res: Variant in c:
					var g: float = SaveSchema.num(c[res], 0.0)
					if res is String and g > 0.0:
						cargo[res] = g
				var to: float = SaveSchema.num((s as Dictionary).get("to"), 0.0)
				if cargo.is_empty() or to <= 0.0:
					continue
				transit.append({"from": minf(SaveSchema.num((s as Dictionary).get("from"), 0.0), to),
					"to": to, "cargo": cargo})
		out[key] = {"origin": str(r["origin"]), "target": str(r["target"]), "transit": transit,
			"rate": SaveSchema.num((r as Dictionary).get("rate"), 0.0),
			"held": str((r as Dictionary).get("held", "")),
			"returned": SaveSchema.flag((r as Dictionary).get("returned"), false),
			"due": SaveSchema.num((r as Dictionary).get("due"), 0.0),
			"landed": SaveSchema.num((r as Dictionary).get("landed"), 0.0),
			"units_out": maxi(0, SaveSchema.whole((r as Dictionary).get("units_out"), 0))}
	return out

## What each standing route is doing, by rule id, for the automation panel:
## { id → { "rate": delivered a day, "transit": on the way, "held": why it is short,
##   "unit": "g" for a Supply Run's goods, "panels" for a Solar Deployment's arrays } }
func supply_route_status() -> Dictionary:
	var out: Dictionary = {}
	for rule_v in _automation_rules:
		if not (rule_v is Dictionary) or not _is_route_rule(rule_v):
			continue
		var route: Dictionary = _supply_routes.get(_route_key(rule_v), {})
		var on_way: float = 0.0
		for seg: Dictionary in route.get("transit", []):
			for res: String in (seg.get("cargo", {}) as Dictionary):
				on_way += float(seg["cargo"][res])
		out[int((rule_v as Dictionary).get("id", 0))] = {"rate": float(route.get("rate", 0.0)),
			"transit": on_way, "held": str(route.get("held", "")),
			"unit": "panels" if str(_mission_def(str(rule_v.get("mission", ""))).get("payload", "")) != "" else "g"}
	return out

## Build a launch params dict from a rule (mirroring the LaunchPanel via LaunchPlanner)
## and submit it through the same _on_launch_requested path the manual UI uses.
func _auto_launch(rule: Dictionary, angles: Dictionary) -> void:
	var mission: String = str(rule.get("mission", ""))
	var m_idx: int = _mission_index(mission)
	if m_idx < 0:
		return
	var origin: String = str(rule.get("origin", "earth"))
	var target: String = str(rule.get("target", ""))
	var fuel_id: String = str(rule.get("fuel", ""))
	var arrival: String = str(rule.get("arrival", "orbit"))
	var origin_cap: String = origin.capitalize()
	var target_cap: String = target.capitalize()
	var accel: float = _fuel_accel(fuel_id)
	var mods: Dictionary = _planet_launch_mods(origin)
	var cost_mult: float = float(mods.get("cost", 1.0))
	var dur_mult: float = float(mods.get("duration", 1.0))
	var duration: int = LaunchPlanner.duration_days(
		origin_cap, target_cap, arrival, accel, angles, 0.0, dur_mult)
	if duration <= 0:
		return   # invalid combination (e.g. land on the Sun)
	# A colony ship's vehicles are mostly its founders, so the standing order's group size
	# multiplies them here exactly as LaunchPanel._mission_rockets does.  Without it a rule
	# flying a "Broad" group paid for a standard one.
	var rocket_mult: float = cost_mult
	if mission == "Colony Ship":
		rocket_mult *= StockData.mass_mult_of(colony_stock)
	_on_launch_requested({
		"mission":      mission,
		"origin":       origin,
		"target":       target,
		"start_offset": 0,
		"duration":     duration,
		"rockets":      LaunchPlanner.rockets(m_idx, origin_cap, target_cap, rocket_mult),
		"fuel_id":      fuel_id,
		"fuel_amount":  LaunchPlanner.propellant_mass(
			m_idx, origin_cap, target_cap, angles, 0.0, cost_mult, fuel_id),
		"arrival":      arrival,
		# What the rule says to put in the hold.  _on_launch_requested charges the cargo's own
		# mass in extra rockets and refuses the whole launch if the origin cannot fill the
		# manifest, so a rule asking for more than is dug simply waits — which is the same
		# thing a rule that cannot afford its rockets already does.
		"cargo":        (rule.get("cargo", {}) as Dictionary).duplicate(),
	})

## In-flight launches matching a rule's mission/origin/target.
func _count_active_launches(mission: String, origin: String, target: String) -> int:
	var c: int = 0
	for l in active_launches:
		if l.get("status", "") == "active" and l.get("mission", "") == mission \
				and l.get("origin", "") == origin and l.get("target", "") == target:
			c += 1
	return c

## Index of a mission in MissionData.MISSION_TYPES by name (-1 if not found).
func _mission_index(mission: String) -> int:
	for i in range(MissionData.MISSION_TYPES.size()):
		if str(MissionData.MISSION_TYPES[i]["name"]) == mission:
			return i
	return -1

## Acceleration (m/s²) of a fuel id, for transit-time planning.
func _fuel_accel(fuel_id: String) -> float:
	for f in MissionData.FUELS:
		if str((f as Dictionary)["id"]) == fuel_id:
			return float((f as Dictionary).get("accel", 1.0e-2))
	return 1.0e-2

## The per-planet compound inventory dict for `planet` (created on first access).
## A moon shares its parent planet's material stockpile (one colony's logistics span the
## planet and its moons), so building on a moon draws on — and its mines feed — the parent.
func _planet_inv(planet: String) -> Dictionary:
	var key: String = planet
	if _is_moon(planet):
		var parent: String = _moon_parent(planet)
		if parent != "":
			key = parent
	if not compound_inventory.has(key):
		compound_inventory[key] = {}
	return compound_inventory[key]

# ── Body helpers (planets + moons) ────────────────────────────────────────────

## True when `id` is a cosmetic moon ("<planet>_moon_<n>").
func _is_moon(id: String) -> bool:
	return id.find("_moon_") > 0

## Parent planet of a moon id, or "" when `id` is not a moon.
func _moon_parent(id: String) -> String:
	var idx: int = id.find("_moon_")
	return id.substr(0, idx) if idx > 0 else ""

## The scene node for a body id: planets (and the Sun and the belt) sit under Planets, a moon
## under the planet it orbits.  Null for anything not in the solar system.
func _body_node(id: String) -> MeshInstance3D:
	if id == "":
		return null
	var path: String = "WorldRoot/Planets/" + id
	if _is_moon(id):
		path = "WorldRoot/Planets/%s/%s" % [_moon_parent(id), id]
	return get_node_or_null(path) as MeshInstance3D


## What kind of body an id is — "star", "rocky", "gas_giant" or "belt", the same words a
## building's allowed_types uses.  A moon counts as its parent's kind of ground, i.e. rocky.
## The mission rules (MissionData.allows_target) are written against these, so the panels and
## the launch itself judge a target the same way.
func body_kind(id: String) -> String:
	if id == "":
		return ""
	if PLANET_TYPES.has(id):
		return str(PLANET_TYPES[id])
	return "rocky" if _is_moon(id) else ""


## Every launch endpoint with its kind: { id → kind }, for the panels' validity checks.
func body_kinds() -> Dictionary:
	var out: Dictionary = {}
	for e: Array in launch_endpoints():
		out[str(e[1])] = body_kind(str(e[1]))
	out["sun"] = "star"
	return out


## Any real body's info/build panel can be opened — no probe required to inspect a world.
## (Whether you can BUILD there is a separate check; see _is_body_buildable.)
func _is_body_selectable(id: String) -> bool:
	return id != ""

## Whether a body has stopped existing: taken apart, swallowed by the Sun, or a moon of a planet
## the Sun swallowed.  Terminal.  Every path that would put people, buildings or cargo on a world
## asks this first, because each of them used to bring a dead world back.
func _world_gone(id: String) -> bool:
	if _disassembled.has(id) or _engulfed_planets.has(id):
		return true
	var parent: String = _moon_parent(id)
	return parent != "" and _engulfed_planets.has(parent)

## Strip a world of everything that makes it a holding: its people, its colony status, and its
## roster, standing, switched-on and queued alike.  Disassembly, engulfment and a relativistic
## strike all end a world's economy this way.  A roster left behind went on producing, holding
## people and finishing its build queue on a world with nobody on it.
##
## Its production lines go too — a line left behind still had the manual base capacity to run
## on, drew on the grid and filled a store nobody can reach — and so does the record of its
## people's lineage, which otherwise announced a dead world diverging and offered splices into
## a population that is not there.
func _clear_world_holdings(body: String) -> void:
	world_pop.erase(body)
	colonized_planets.erase(body)
	planet_buildings.erase(body)
	active_buildings.erase(body)
	build_queue.erase(body)
	_colonized_year.erase(body)
	_split_thresholds.erase(body)
	_world_stock.erase(body)
	var lines: Array = []
	for job in _production_jobs:
		if str(job.get("planet", HOME_WORLD)) != body:
			lines.append(job)
	if lines.size() != _production_jobs.size():
		_production_jobs = lines
		if production_panel:
			production_panel.load_jobs(_production_jobs)
	_mark_prod_dirty()
	_build_ui_dirty = true

## Where a hold that cannot be delivered is unloaded instead: the world it left, else home, else
## any colony still standing.  "" when every one of them is gone.
func _cargo_home(origin: String) -> String:
	for w: String in [origin, HOME_WORLD]:
		if w != "" and not _world_gone(w):
			return w
	for cp in colonized_planets:
		if not _world_gone(str(cp)):
			return str(cp)
	return ""

## A body that can be built on: home, a colonised planet, or a moon of one — moons inherit
## their parent colony's foothold, so you build them out once the planet itself is settled.
func _is_body_buildable(id: String) -> bool:
	if _world_gone(id):
		return false
	if id == "earth" or colonized_planets.has(id):
		return true
	# Solar orbit is a build SITE, not a world: nothing lands on the Sun, but the swarm's own
	# infrastructure — receivers, relays, radiators, stores, and habitats to crew them — has to
	# hang somewhere, and it hangs here.  It opens with the same research that lets you put a
	# collector there in the first place.
	if id == "sun":
		return ResearchTree.is_unlocked(SOLAR_ORBIT_RESEARCH)
	var parent: String = _moon_parent(id)
	return parent != "" and (parent == "earth" or colonized_planets.has(parent))

## Every body a launch may depart from or arrive at: the planets, every buildable moon, and
## (as a target only) the Sun.  Returned as [display name, body id] pairs because a moon's two
## names differ and the panel needs both.
##
## Ordered outward from the Sun, each planet immediately followed by its own moons, so the
## launch panel can fold the moons under their planet.
##
## A world that has gone (see _world_gone) is left out, so it is neither offered as an origin nor
## as a target.  `include_gone` gives the whole catalogue, for the achievements that are measured
## against every world there ever was.
func launch_endpoints(include_gone: bool = false) -> Array:
	var out: Array = []
	for pn: String in PLANET_TYPES:
		if pn == "sun":
			continue
		if include_gone or not _world_gone(pn):
			out.append([_body_display_name(pn), pn])
		for mid: String in PlanetData.MOON_NAMES:
			if mid.begins_with(pn + "_moon_") and (include_gone or not _world_gone(mid)):
				out.append([_body_display_name(mid), mid])
	return out

## Hand the launch panels the endpoints that still exist.  Called when a world goes, and after a
## load: the panels are given the list once at startup and keep it.
func _refresh_launch_endpoints() -> void:
	if launch_panel == null:
		return
	var eps: Array = launch_endpoints()
	launch_panel.set_bodies(eps, [["Sun", "sun"]] + eps)
	launch_panel.set_body_kinds(body_kinds())
	if sidebar and sidebar.automation_panel:
		sidebar.automation_panel.set_body_kinds(body_kinds())

## Human-readable name for a planet or moon (capitalised id, or the moon's proper name).
func _body_display_name(id: String) -> String:
	return str(PlanetData.MOON_NAMES.get(id, id.capitalize()))

## Composition (with crust) for ore-mining + the panel; moons use a generic regolith.
func _body_composition(id: String) -> Dictionary:
	if PlanetData.PLANETS.has(id):
		return (PlanetData.PLANETS[id] as Dictionary).get("composition_g", {})
	if _is_moon(id):
		return MOON_COMPOSITION
	return {}

## The three abstract civilisation-wide pools.  Everything else is a physical compound held in
## a specific world's inventory — and its mass is aggregated into "minerals" (the Matter readout).
const GLOBAL_POOLS: Array = ["science", "minerals", "energy"]

## Current held amount of a resource.  science/minerals/energy are global pools;
## every other compound is stored per-planet (mined and crafted locally).
func _get_stockpile(key: String, planet: String) -> float:
	if key in GLOBAL_POOLS:
		return float(ResearchTree.resources.get(key, 0.0))
	return float(_planet_inv(planet).get(key, 0.0))

## Total count of a crafted item (e.g. "Missile", "Berserker") across every planet inventory.
## How much of a crafted item the civilisation has ON HAND — in the solar system, where it can
## actually be used.
##
## An interstellar colony's stores are NOT this civilisation's pool, and the trade system is the
## proof: a consignment from a colony exists precisely because what it has mined is not already
## yours until it has been flown home. Counting those stores here would say the opposite — that
## a robot four hundred light-years away is on the factory floor, and a missile out there is in
## the silo.
##
## It is also what made the late game drag. compound_inventory held ten worlds before colonies
## had an economy and fifteen thousand after, and this walks all of them; it is called twice a
## simulated day through _mc_staffing alone, and three more times whenever the star map
## refreshes.
func _player_item_count(item: String) -> float:
	var n: float = 0.0
	for p: String in _home_stores():
		n += float((compound_inventory.get(p, {}) as Dictionary).get(item, 0.0))
	return n

## _player_item_count as a whole number, for the star map's launch buttons and for messages.
##
## Capped, because int() of a float past 2^63 (about 9.2e18) wraps to the most negative int: the
## sandbox holds 1e18 of every item on each of its ten worlds, and its 1e19 probes read as
## -9.2e18, so the Seed, Fire missiles and Berserker buttons all said there were none.
const ITEM_COUNT_CAP: float = 1.0e18

func _item_stock(item: String) -> int:
	return int(minf(_player_item_count(item), ITEM_COUNT_CAP))


## The compound_inventory key a body's stores are kept under: its own, or its planet's for a
## moon.  The rule _planet_inv applies, without creating an entry for a body that holds nothing.
func _inv_key(body: String) -> String:
	if _is_moon(body):
		var parent: String = _moon_parent(body)
		if parent != "":
			return parent
	return body


## The home worlds' stores, each once: _home_worlds() mapped through _inv_key.
##
## Not _home_worlds() itself, which names a colonised moon by its own id.  Its goods are under
## its planet's key, so reading the moon's id found nothing — Robots landed at a Titan colony
## counted as none while Saturn was unsettled.  And a moon settled beside its planet, or Luna
## beside Earth, maps onto a key already listed, which must not be counted twice.
func _home_stores() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for w: String in _home_worlds():
		var k: String = _inv_key(w)
		if not seen.has(k):
			seen[k] = true
			out.append(k)
	return out


## The worlds whose stores are this civilisation's own: Earth and the in-system colonies.
##
## Driven FROM that list rather than filtered out of compound_inventory, which is the whole
## point — walking fifteen thousand entries to reject all but ten is the same cost as walking
## them to add them up. Moons are listed by their own id, which is what population, food and the
## impact code key by; their inventory is under their parent's key (see _planet_inv), so anything
## that reads the stores goes through _home_stores().
##
## Earth is first while it exists, and left out once it has been taken apart or swallowed: the
## impact roll, the food loop and the item count all walk this list, and a gone Earth on it was
## struck, fed and counted as a world.  The list can therefore be empty.
func _home_worlds() -> Array:
	var out: Array = [] if _world_gone(HOME_WORLD) else [HOME_WORLD]
	for cp in colonized_planets:
		# Earth is already the first entry, and a list with it twice is not a cosmetic fault:
		# _player_item_count adds a world's stores once per appearance, so the civilisation
		# reads as holding twice what it has and _consume_player_item then "succeeds" having
		# spent half of it.  _consume_food feeds the duplicate as a second world.
		var w: String = str(cp)
		if w != HOME_WORLD:
			out.append(w)
	return out

## Remove `amount` of a crafted item from planet inventories (Earth first).  Returns false and
## deducts nothing if the total on hand is short.
func _consume_player_item(item: String, amount: float) -> bool:
	if _player_item_count(item) < amount:
		return false
	var need: float = amount
	# The same stores _player_item_count counted: spending has to draw on exactly what was
	# reported as on hand, or a launch is affordable right up until it is paid for.
	var order: Array = _home_stores()
	for p: String in order:
		if not compound_inventory.has(p):
			continue
		var inv: Dictionary = compound_inventory[p]
		var take: float = minf(float(inv.get(item, 0.0)), need)
		if take > 0.0:
			inv[item] = float(inv.get(item, 0.0)) - take
			_mirror_matter(-take)   # a fired missile is mass that has left the civilisation
			need -= take
		if need <= 0.0:
			break
	return true

## Deducts from the global pool (science/minerals/energy) or the planet's inventory.
func _deduct_stockpile(key: String, amount: float, planet: String) -> void:
	if key in GLOBAL_POOLS:
		ResearchTree.resources[key] = maxf(0.0, float(ResearchTree.resources.get(key, 0.0)) - amount)
		return
	var inv: Dictionary = _planet_inv(planet)
	var had: float = float(inv.get(key, 0.0))
	var removed: float = minf(amount, had)   # mirror what ACTUALLY left, not what was asked for
	inv[key] = had - removed
	if _is_solar_store(planet):
		_mirror_matter(-removed)

## Apply the Inventory tab's standing storage limits: discard whatever is over the line on
## every world that has one.  Runs after extraction and manufacturing have both deposited, so
## a limit holds regardless of which of them delivered the surplus.
func _enforce_keep_limits() -> void:
	_fold_moon_keep_limits()
	for planet: String in keep_limits:
		var limits: Dictionary = keep_limits[planet]
		if limits.is_empty():
			continue
		var inv: Dictionary = _planet_inv(planet)
		for compound: String in limits:
			var lim: float = float(limits[compound])
			if lim < 0.0:
				continue                      # no limit set for this one
			var held: float = float(inv.get(compound, 0.0))
			if held > lim:
				_deduct_stockpile(compound, held - lim, planet)

## Limits saved under a moon's own id, from before they were keyed by stores, moved onto its
## planet's key.  Where both name a compound the lower wins, which is what enforcing the two
## side by side on the one inventory already did.  A handful of keys; nothing to do on almost
## every tick.
func _fold_moon_keep_limits() -> void:
	for body: String in keep_limits.keys():
		var key: String = _inv_key(body)
		if key == body:
			continue
		var into: Dictionary = keep_limits.get(key, {})
		var from: Dictionary = keep_limits[body]
		for compound: String in from:
			var lim: float = float(from[compound])
			into[compound] = minf(lim, float(into[compound])) if into.has(compound) else lim
		keep_limits.erase(body)
		if not into.is_empty():
			keep_limits[key] = into

## The player set (or cleared) a standing storage limit in the Inventory tab.  A negative limit
## clears the order; the excess is discarded immediately rather than waiting for the next tick.
##
## Keyed by the STORES the tab shows (_inv_key), not by the body: a moon's Inventory tab is its
## planet's inventory.  Kept under the moon's id, a limit set on Luna held Earth's water to it
## while Earth's own tab read "Keep all", and stayed after Luna itself was gone.
func _on_inventory_keep(compound: String, limit: float) -> void:
	_fold_moon_keep_limits()
	var key: String = _inv_key(current_planet)
	var limits: Dictionary = keep_limits.get(key, {})
	if limit < 0.0:
		limits.erase(compound)
	else:
		limits[compound] = limit
	if limits.is_empty():
		keep_limits.erase(key)
	else:
		keep_limits[key] = limits
	_enforce_keep_limits()
	if _inventory_page:
		_inventory_page.set_inventory(current_planet, get_planet_data(current_planet))

## Player confirmed a dump in the Inventory tab: discard `amount` grams of a compound from the
## currently-viewed body (clamped to what's actually held, since stock can tick down between the
## dialog opening and the confirm).  Mining refills over time.
func _on_inventory_dump(compound: String, amount: float) -> void:
	if current_planet == "" or amount <= 0.0:
		return
	var held: float = _get_stockpile(compound, current_planet)
	if held <= 0.0:
		return
	# _deduct_stockpile mirrors the loss into the Matter pool for us, so the top-bar readout
	# drops by exactly what was jettisoned.
	_deduct_stockpile(compound, minf(amount, held), current_planet)
	if _inventory_page and _inventory_page.visible:
		_inventory_page.set_inventory(current_planet, get_planet_data(current_planet))
	_update_hud()   # reflect the loss in the Matter box immediately, even while paused

## Player redistributed a world's mining allocation in the Extraction tab.
func _on_extraction_focus_changed(planet: String, weights: Dictionary) -> void:
	set_extraction_focus(planet, weights)
	if _extraction_page and _extraction_page.visible:
		_extraction_page.set_extraction(planet, extraction_data(planet))

## Adds to the global pool (science/minerals/energy) or the planet's inventory.
func _add_stockpile(key: String, amount: float, planet: String) -> void:
	if key in GLOBAL_POOLS:
		ResearchTree.resources[key] = float(ResearchTree.resources.get(key, 0.0)) + amount
		return
	var inv: Dictionary = _planet_inv(planet)
	inv[key] = float(inv.get(key, 0.0)) + amount
	if _is_solar_store(planet):
		_mirror_matter(amount)

## Keep the Matter pool in step with the compound inventories it aggregates.  Every gram that
## enters or leaves a world's stockpile moves it, so building, crafting, burning fuel, and
## dumping all register — where before only mining ever touched it and it just climbed.
## Recipes are not mass-conserving (13 g of ore and coke yield 6 g of iron), so the difference
## correctly leaves the total as slag and flue gas.
func _mirror_matter(delta: float) -> void:
	if delta == 0.0:
		return
	ResearchTree.resources["minerals"] = maxf(
		0.0, float(ResearchTree.resources.get("minerals", 0.0)) + delta)

## Whether a body's stores are part of the Matter pool: the solar system's, a moon's being its
## planet's.  An interstellar colony's are not — they are the colony's own until shipped, the
## rule _player_item_count already keeps — and the cap they would be weighed against is the
## solar system's storage alone.  Counted in, a late run's colonies stockpiling on their own
## would fill the pool past any cap, and Sol's mines would never be let dig again.
func _is_solar_store(body: String) -> bool:
	return PLANET_TYPES.has(_inv_key(body))

## What the solar system's stores hold, in grams: the sum the Matter pool mirrors.  A full walk of
## a dozen inventories, so it is for a load (which takes the pool from the stores, not from the
## save) and for the frames the pool says are over the cap, never for every frame.
func _solar_matter_total() -> float:
	var t: float = 0.0
	for body: String in PLANET_TYPES:
		var inv: Dictionary = compound_inventory.get(body, {})
		for c: String in inv:
			t += maxf(0.0, float(inv[c]))
	return t

## What the mines, condensers, disassemblers and star lifters brought in this frame: store key →
## compound → grams.  New matter, which _enforce_matter_cap takes back out of when the stores are
## over the cap.  Cleared at the top of every frame's economy.
var _frame_dug: Dictionary = {}
var _frame_pool0: float = 0.0   # the Matter pool as the frame began

func _note_dug(body: String, compound: String, grams: float) -> void:
	if grams <= 0.0 or not _is_solar_store(body):   # only the pool's stores are under its cap
		return
	var key: String = _inv_key(body)
	var m: Dictionary = _frame_dug.get(key, {})
	m[compound] = float(m.get(compound, 0.0)) + grams
	_frame_dug[key] = m

## Make the Matter cap a cap on what the stores take in, not on the readout.
##
## Everything the frame dug was put in the stores at once, so the plants could burn this frame's
## coal and the lines work this frame's ore.  Whatever of it still sits there over the cap once
## the frame has been spent and eaten is lost — the wiki's "anything above the cap is lost" — in
## proportion across what was dug.  Nothing held before the frame is touched, however far over
## the cap it stands: a full store stops the digging, and nothing else.
##
## A frame that began under the cap and ended over it filled part-way through, and only what came
## in after that is over.  Taking the whole excess from the rock, as if the frame had begun full,
## would let a year-long frame keep less rock than a run of day-long ones that filled by spring.
## So what came in is taken as arriving evenly through the frame, and only what the days after the
## store filled would have dropped is dropped.
##
## Production output is not cut, nor is arriving cargo.  Every recipe but a farm's makes less mass
## than it uses, so it can only make room.  A farm's harvest does add mass, and is still kept:
## a full store of rock is not a reason to burn the grain, and taking it back made the larder
## depend on the frame — a run of short frames, full by spring, lost most of each year's surplus
## that one year-long frame kept.  A hold arriving was loaded from stores already counted, or
## bought.  Both count toward the total, so they displace the mines instead, and a store kept
## over the cap by its harvest shows it.
func _enforce_matter_cap() -> void:
	if not _frame_dug.is_empty():
		var cap: float = float(_cached_storage_caps.get("minerals", 0.0))
		var pool: float = float(ResearchTree.resources.get("minerals", 0.0))
		var over: float = pool - cap
		if over > 0.0:
			var held: Dictionary = _frame_dug_held()
			var dug_left: float = 0.0
			for key: String in held:
				for c: String in (held[key] as Dictionary):
					dug_left += float(held[key][c])
			var came: float = pool - _frame_pool0   # the frame's net addition to the stores
			var off: float = minf(dug_left, over)
			if _frame_pool0 < cap and came > over:
				# Full (came − over)/came of the way through; each day after it, the day's dig
				# went, up to what the stores were still gaining.
				off = minf(dug_left, came) * over / came
			if dug_left > 0.0 and off > 0.0:
				var share: float = minf(1.0, off / dug_left)
				for key: String in held:
					for c: String in (held[key] as Dictionary):
						_deduct_stockpile(c, float(held[key][c]) * share, key)
	_frame_dug.clear()

## What of this frame's digging is still in the stores — some of it has been burned or used since:
## store key → compound → grams.
func _frame_dug_held() -> Dictionary:
	var left: Dictionary = {}
	for key: String in _frame_dug:
		var inv: Dictionary = compound_inventory.get(key, {})
		var m: Dictionary = _frame_dug[key]
		var lm: Dictionary = {}
		for c: String in m:
			var g: float = minf(float(m[c]), maxf(0.0, float(inv.get(c, 0.0))))
			if g > 0.0:
				lm[c] = g
		left[key] = lm
	return left

## What a colony ship sets down: [building, how many, what stands in for it where it cannot
## stand].  A gas giant has no ground for a mine, a reactor's pad or a dome, so there the
## founders draw on the envelope with condensers and live in an Orbital Habitat, the only
## housing there is over a gas giant.  A row with no stand-in is left out where it does not fit.
##
## The reactors are power for life support — and overwhelmingly for FOOD.  A world with no sky
## grows everything under lamps, and photosynthesis is inefficient enough that lighting a
## million people's diet is most of what a colony's grid does at all (see Algae Culture).  Two
## burners used to be enough because food was free; it no longer is, so the founders bring
## reactors.  The dome is somewhere to actually live: nothing off Earth has a biosphere, so a
## colony's ceiling is exactly what has been built for it — founders who arrived with no
## housing would have a carrying capacity of zero and die on the first tick.
const COLONY_BASE: Array = [
	["Mine", 3, "Atmospheric Condenser"],
	["Nuclear Plant", 24, ""],
	["Colony Dome", 1, "Orbital Habitat"],
]

## A colony ship delivers a foothold so the new world can bootstrap its own
## (per-planet) economy: a few mines to extract local materials, plus a small cache
## of construction supplies to raise the first structures.  Without this the colony
## would start with an empty inventory and be unable to afford anything.
func _establish_colony_base(planet_name: String) -> void:
	if not planet_buildings.has(planet_name):
		planet_buildings[planet_name] = []
	# Fuel the founders' own plants burn, grams/day, gathered as they are set down.
	var burn: Dictionary = {}
	for row: Array in COLONY_BASE:
		var b_name: String = str(row[0])
		if not _fits_body(_find_building_def(b_name), planet_name):
			b_name = str(row[2])
			if b_name == "" or not _fits_body(_find_building_def(b_name), planet_name):
				continue
		var fuel: Dictionary = _find_building_def(b_name).get("consumption", {})
		for _i in range(int(row[1])):
			planet_buildings[planet_name].append(b_name)
		for f: String in fuel:
			if not (f in GLOBAL_POOLS):
				burn[f] = float(burn.get(f, 0.0)) + float(fuel[f]) * float(int(row[1]))
	# Through _add_stockpile so the delivered supplies register in the Matter aggregate.
	_add_stockpile("Concrete", 50_000.0 * Units.MASS_SCALE, planet_name)
	_add_stockpile("Steel",    20_000.0 * Units.MASS_SCALE, planet_name)
	# The reactors come fuelled for a decade, as the founders come fed for one: a plant with an
	# empty bunker makes nothing, and the colony has no enrichment line yet to fill it.
	for f: String in burn:
		_add_stockpile(f, float(burn[f]) * 3652.5, planet_name)
	# Founders arrive with a decade of rations.  Nothing grows on an airless world until a
	# Hydroponics Bay is standing, so this buffer is the whole margin a colony gets to build
	# one — let it run out and the settlement starves before it is self-sufficient.
	# Rations scale with the mouths that arrived: a decade of them, whatever the group's size.
	var founders: float = StockData.pop_of(stock_of(planet_name))
	_add_stockpile("Algae", founders * FOOD_PER_CAPITA * 3652.5, planet_name)
	world_pop[planet_name] = maxf(float(world_pop.get(planet_name, 0.0)), founders)
	_mark_prod_dirty(planet_name)
	_build_ui_dirty = true   # an open build panel is showing this roster's old counts

func _on_production_changed(jobs: Array) -> void:
	_production_jobs = jobs.duplicate(true)

## Returns { node_id: true } for every completed research node — used to gate recipes.
func _completed_research_map() -> Dictionary:
	var result: Dictionary = {}
	for node in ResearchTree.get_unlocked_nodes():
		result[node.id] = true
	return result

## Distribute mine output (boosted) into compound_inventory by crust mass
## fractions.  `delta_days` is elapsed game-days so extraction scales with the
## timescale, matching the bulk minerals accumulation.
func _accumulate_compounds(delta_days: float) -> void:
	if _prod_dirty:
		_recompute_production_cache()
	# A browned-out grid runs the hoists and the condensers at the share of their draw it can
	# carry: the same _grid_ratio that curtails production.minerals in _combine_production.
	var minerals_mult: float = (1.0 + ResearchTree.get_boost("matter_production")) \
		* _policy_minerals_mult() * _grid_ratio
	for planet_name: String in _cached_planet_stats:
		var st: Dictionary = _cached_planet_stats[planet_name]
		var mine_rate: float = float(st["mine"])
		var atmo_rate: float = float(st["atmo"])
		if mine_rate <= 0.0 and atmo_rate <= 0.0:
			continue
		# Mines split their yield across the CRUST, and what lands is mirrored into the Matter pool
		# here, gram for gram.  It used to be put in by _process as production.minerals, with the
		# crust's shortfall taken back out; but this now runs before that figure is worked out
		# (the plants have to be able to burn this frame's coal), and two grid ratios a frame
		# apart would have let the pool drift from the stores in every brownout.
		if mine_rate > 0.0:
			_extract_layer(planet_name, _layer_remaining(planet_name, "crust"),
				mine_rate * minerals_mult * delta_days, true, "crust")
		# Condensers split theirs across the ATMOSPHERE, mirrored the same way.
		if atmo_rate > 0.0:
			_extract_layer(planet_name, _layer_remaining(planet_name, "atmosphere"),
				atmo_rate * minerals_mult * delta_days, true, "atmosphere")

## Share of everything a mine lifts that is the ground as it lies, whatever the Extraction tab
## says.  A mine cannot take only coal out of a crust that is 0.05 % coal: the seam comes up with
## the rock around it.  So each compound's share has a floor of this times its share of what is
## left of the crust, and only the rest of the throughput goes where it is sent.  The crust's
## bulk — silica, alumina, iron oxide — arrives whatever the allocation, and a rare deposit can
## have at most (1 − this) of a mine's output.
##
## Crust only.  A condenser fractionates air, and separating one gas from the others is exactly
## what an air-separation plant does, so the atmosphere follows the allocation as it always has.
const EXTRACTION_BULK_FLOOR: float = 0.5

## How one layer's yield divides between compounds: compound -> share of the total, summing
## to 1.  Without a focus, the split is the layer's own composition.  With one, `bulk_floor` of
## it still is (see EXTRACTION_BULK_FLOOR), and the rest follows the player's allocation — which
## is what makes a rare-but-concentrated resource like coal extractable at industrial rates at all.
##
## This is THE definition of the split.  get_planet_data's per-compound readout used to carry
## its own copy that divided by crustal mass fraction and never learned about the allocation,
## so a world mining no coal at all still reported coal arriving at its abundance rate.
func _extraction_split(planet_name: String, layer: Dictionary,
		bulk_floor: float = EXTRACTION_BULK_FLOOR) -> Dictionary:
	var mass: float = 0.0
	for compound: String in layer:
		mass += maxf(float(layer[compound]), 0.0)
	if mass <= 0.0:
		return {}
	var aimed: Dictionary = _steered_allocation(planet_name, layer)
	var f: float = clampf(bulk_floor, 0.0, 1.0)
	var out: Dictionary = {}
	for compound: String in layer:
		var abundance: float = maxf(float(layer[compound]), 0.0) / mass
		# An allocation that targets nothing present here falls back to abundance, so a
		# misconfigured world still mines something rather than silently producing nothing.
		var steered: float = float(aimed.get(compound, 0.0)) if not aimed.is_empty() else abundance
		var share: float = f * abundance + (1.0 - f) * steered
		if share > 0.0:
			out[compound] = share
	return out

## The player's allocation over what is present in `layer`, normalised to sum to 1 — the part of
## the throughput that can be steered.  {} when there is none, or none of it names anything here.
func _steered_allocation(planet_name: String, layer: Dictionary) -> Dictionary:
	var focus: Dictionary = extraction_focus.get(planet_name, {})
	var out: Dictionary = {}
	var total: float = 0.0
	for compound: String in layer:
		var w: float = float(focus.get(compound, 0.0))
		if w > 0.0:
			out[compound] = w
			total += w
	if total <= 0.0:
		return {}
	for compound: String in out:
		out[compound] = float(out[compound]) / total
	return out

## Split `mass` grams across one composition layer and deposit the result in the world's
## inventory.  `mirror` also adds that mass to the Matter aggregate -- set it only for sources
## the production pipeline doesn't already account for.
##
## `layer` is what is LEFT of it (_layer_remaining), and no compound gives more than that: a long
## fast-mode slice asks for more than a deposit holds, and handing over the difference made mass
## out of nothing.  Returns the grams actually taken.
func _extract_layer(planet_name: String, layer: Dictionary, mass: float, mirror: bool,
		layer_name: String = "crust") -> float:
	if layer.is_empty() or mass <= 0.0:
		return 0.0
	var inv: Dictionary = _planet_inv(planet_name)
	var split: Dictionary = _extraction_split(planet_name, layer,
		EXTRACTION_BULK_FLOOR if layer_name == "crust" else 0.0)
	if split.is_empty():
		return 0.0
	var taken: float = 0.0
	for compound: String in split:
		var g: float = minf(float(split[compound]) * mass, float(layer.get(compound, 0.0)))
		if g <= 0.0:
			continue
		taken += g
		inv[compound] = float(inv.get(compound, 0.0)) + g
		# Recorded against the body as well as handed to the player.  Mining and disassembly
		# are the same act at different scales and now keep one ledger, so what a world has
		# left is a fact about the world rather than about what its owner happens to be
		# holding at the time.
		_record_removed(planet_name, layer_name, compound, g)
		_note_dug(planet_name, compound, g)
	if mirror:
		_mirror_matter(taken)
	return taken

# ── Taking a world apart ──────────────────────────────────────────────────────
#
# What has been REMOVED from each body, as stored state: body → layer → compound → grams.
#
# Stored and not derived, and that is the whole reason this exists.  The composition readout
# used to work out what was left as `crust mass − what the world currently holds`, which is a
# neat trick for a mining display and wrong the moment anything LEAVES the inventory: spend the
# ore on a building or ship it away and the crust quietly grew back.  Harmless while the only
# consumer was a readout and nothing could exhaust a crust; fatal for disassembly, where it
# would let a planet be eaten for ever.  Mining writes here too now, so both read the same
# ledger and the planet panel answers the same question the simulation does.
var _body_removed: Dictionary = {}

## Bodies that have been taken apart completely.  Terminal, like _engulfed_planets.
var _disassembled: Dictionary = {}

## The removal ledger for one body, created on demand.
func _removed_of(body: String) -> Dictionary:
	if not _body_removed.has(body):
		_body_removed[body] = {}
	return _body_removed[body]


## Grams of `compound` already taken out of this body's `layer`.
func _removed_grams(body: String, layer: String, compound: String) -> float:
	var byl: Dictionary = _body_removed.get(body, {})
	return float((byl.get(layer, {}) as Dictionary).get(compound, 0.0))


## Write `grams` of `compound` out of `layer` into the ledger.
func _record_removed(body: String, layer: String, compound: String, grams: float) -> void:
	if grams <= 0.0:
		return
	var byl: Dictionary = _removed_of(body)
	var m: Dictionary = byl.get(layer, {})
	m[compound] = float(m.get(compound, 0.0)) + grams
	byl[layer] = m
	# "Mine a world down to its mantle": the first gram out of a mantle, or a core under it.  It
	# was granted only when the whole world was gone, which is the far side of the mantle.
	if layer == "mantle" or layer == "core":
		grant_achievement("core_sample")


## What is left of one layer: compound → grams, with anything exhausted dropped.
func _layer_remaining(body: String, layer: String) -> Dictionary:
	var base: Dictionary = (_body_composition(body) as Dictionary).get(layer, {})
	if base.is_empty():
		return {}
	var out: Dictionary = {}
	for compound: String in base:
		var left: float = float(base[compound]) - _removed_grams(body, layer, compound)
		# The atmosphere is the one layer something ADDS to: combustion puts CO2 back.
		if layer == "atmosphere" and compound == "CO2":
			left += float(atmospheric_co2.get(body, 0.0))
		if left > 0.0:
			out[compound] = left
	return out


## Grams left in one layer.
##
## The remaining map is built ONCE.  Written the obvious way it called _layer_remaining in the
## loop header and again for every compound inside it, so a twenty-compound layer rebuilt the
## dictionary twenty-one times — and _next_layer does this for up to four layers of every body
## with machinery on it, every frame.  Measured at ~1 ms a frame for work that is a few hundred
## multiplications.
func _layer_mass_left(body: String, layer: String) -> float:
	var left: Dictionary = _layer_remaining(body, layer)
	var t: float = 0.0
	for compound: String in left:
		t += float(left[compound])
	return t


## The outermost layer of `body` that still has anything in it, or "" when the body is gone.
## Outside in: you cannot reach a core through a mantle.
func _next_layer(body: String) -> String:
	var comp: Dictionary = _body_composition(body)
	for layer: String in DisassemblyData.LAYER_ORDER:
		var base: Dictionary = comp.get(layer, {})
		if base.is_empty():
			continue
		# Short-circuited on the first compound with anything left, and without building the
		# remaining map: this runs for every body being taken apart on every frame, and the
		# answer is almost always "yes, the outermost layer" on the first compound tested.
		for compound: String in base:
			var left: float = float(base[compound]) - _removed_grams(body, layer, compound)
			if layer == "atmosphere" and compound == "CO2":
				left += float(atmospheric_co2.get(body, 0.0))
			if left > 0.0:
				return layer
	return ""


## How much of a body is still there, 0..1 — the figure its carrying capacity is scaled by.
func _body_remaining_fraction(body: String) -> float:
	if _disassembled.has(body):
		return 0.0
	var comp: Dictionary = _body_composition(body)
	if comp.is_empty():
		return 1.0
	var base: float = 0.0
	var left: float = 0.0
	for layer: String in comp:
		for compound: String in (comp[layer] as Dictionary):
			var b: float = float((comp[layer] as Dictionary)[compound])
			base += b
			left += maxf(0.0, b - _removed_grams(body, layer, compound))
	if base <= 0.0:
		return 1.0
	return clampf(left / base, 0.0, 1.0)


## The layers that make up what a body LOOKS like, outside in: every layer it has, except the air
## over a solid crust.
##
## Only the layers this body HAS: a gas giant has no crust, and counting one would stall its depth
## a quarter of the way down a layer that was never there.
##
## And not the air over a crust.  A world with a crust shows its crust; its atmosphere, however
## much of the sky it fills, is not its surface and taking it away uncovers nothing.  Counted as a
## layer of the look it was a quarter of the way down: Mercury's eight tonnes of exosphere went in
## a Disassembler's first day and left the planet half molten with its crust untouched.  A giant
## has no crust, and there the cloud tops ARE the surface, so its envelope counts.
func _look_layers(body: String) -> Array:
	var comp: Dictionary = _body_composition(body)
	var solid: bool = _has_crust(body)
	var out: Array = []
	for layer: String in DisassemblyData.LAYER_ORDER:
		if (comp.get(layer, {}) as Dictionary).is_empty():
			continue
		if layer == "atmosphere" and solid:
			continue
		out.append(layer)
	return out


## Whether a body has a solid surface: a crust.  Everything without one is a giant, whose map is
## cloud tops over fluid all the way down to its core — see DisassemblyData.look.
func _has_crust(body: String) -> bool:
	return not ((_body_composition(body) as Dictionary).get("crust", {}) as Dictionary).is_empty()


## How far through the layers the excavation has reached: 0 at an untouched world, 1 at the last
## of the core.  What the body's appearance is driven from — see DisassemblyData.look.
##
## Measured in LAYERS, not in mass.  A core is most of a planet by mass, so a mass fraction would
## leave a world looking untouched long after its crust was gone and then race through the
## interesting part.  Layers are what the player is actually watching, and they are what the
## simulation removes one at a time.  The layers of the LOOK (_look_layers), so a rocky world's
## air is no part of it.
func _disassembly_depth(body: String) -> float:
	var comp: Dictionary = _body_composition(body)
	if comp.is_empty():
		return 0.0
	var present: Array = _look_layers(body)
	if present.is_empty():
		return 0.0
	var done: int = 0
	for layer: String in present:
		var base: float = 0.0
		for compound: String in (comp[layer] as Dictionary):
			base += float((comp[layer] as Dictionary)[compound])
		var left: float = _layer_mass_left(body, layer)
		if left <= 0.0:
			done += 1
			continue
		# Part-way through this one: the depth is the layers finished plus how much of this
		# layer has gone.
		var within: float = 1.0 - clampf(left / maxf(base, 1.0), 0.0, 1.0)
		return clampf((float(done) + within) / float(present.size()), 0.0, 1.0)
	return 1.0


## Tell the body's own node how much of it is left and how deep the excavation has reached, so it
## shrinks and stops looking like a surface.  Cheap enough to call on every body being worked on:
## Planet.set_disassembly returns immediately when nothing has moved.
func _sync_disassembly_visual(body: String) -> void:
	var planets := get_node_or_null("WorldRoot/Planets")
	if planets == null:
		return
	var node := planets.get_node_or_null(body)
	if node == null or not node.has_method("set_disassembly"):
		return
	node.set_disassembly(_body_remaining_fraction(body), _disassembly_look(body))


## How the body should be shaded now, from the ledger: DisassemblyData.look with this body's
## depth, how much of its map is gone, and whether it is a giant.
func _disassembly_look(body: String) -> Dictionary:
	return DisassemblyData.look(_disassembly_depth(body), _disassembly_surface_gone(body),
		not _has_crust(body))


## How much of the surface map has been taken away, 0 to 1.
##
## A world with a crust: the map IS the crust, so it is taken away exactly as fast as the crust is
## and is gone when the crust is.  That is the depth times the layer count — inside the first layer
## of the look it is the share of it removed, and past it one or more.
##
## A giant: none of it while the envelope (and an ice giant's mantle) goes — under cloud there is
## only more cloud, and the planet just gets smaller — and then all of it over the first
## CORE_BREACH of the core, which is the first thing under it that is not.
func _disassembly_surface_gone(body: String) -> float:
	if _has_crust(body):
		var n: int = _look_layers(body).size()
		if n == 0:
			return 0.0
		return clampf(_disassembly_depth(body) * float(n), 0.0, 1.0)
	# Layers come off strictly outside in (_next_layer), so a core with anything taken out of it
	# has nothing left over it: its own share taken is the whole question.
	var core: Dictionary = (_body_composition(body) as Dictionary).get("core", {})
	if core.is_empty():
		return 0.0
	var base: float = 0.0
	for compound: String in core:
		base += float(core[compound])
	var taken: float = 1.0 - clampf(_layer_mass_left(body, "core") / maxf(base, 1.0), 0.0, 1.0)
	return clampf(taken / DisassemblyData.CORE_BREACH, 0.0, 1.0)


## Push the look of every body anything has been taken out of.  For the cases that are not a
## disassembly tick: a load, and the first frame of a run.
func _sync_all_disassembly_visuals() -> void:
	for body: String in _body_removed:
		if not _disassembled.has(body):
			_sync_disassembly_visual(body)


## Everything the planet panel shows about a body being taken apart.
func disassembly_state(body: String) -> Dictionary:
	if _disassembled.has(body):
		return {"gone": true, "fraction": 0.0, "layer": "", "rate": 0.0}
	var comp: Dictionary = _body_composition(body)
	if comp.is_empty():
		return {}
	var rate: float = float((_cached_planet_stats.get(body, {}) as Dictionary).get("disasm", 0.0))
	var layer: String = _next_layer(body)
	var left: float = _layer_mass_left(body, layer) if layer != "" else 0.0
	var pd: Dictionary = PlanetData.PLANETS.get(body, {})
	var years: float = -1.0
	if rate > 0.0:
		var total_left: float = 0.0
		for l: String in DisassemblyData.LAYER_ORDER:
			total_left += _layer_mass_left(body, l)
		years = total_left / (rate * 365.25)
	return {
		"gone": false,
		"fraction": _body_remaining_fraction(body),
		"depth": _disassembly_depth(body),
		"layer": layer,
		"layer_label": DisassemblyData.layer_label(layer),
		"layer_left": left,
		"rate": rate,
		"years": years,
		"j_per_gram": DisassemblyData.binding_j_per_gram(
			float(pd.get("mass_kg", 0.0)), float(pd.get("radius_km", 0.0))),
	}


## Take another `delta_days` out of every world that has disassembly machinery standing on it.
##
## The rate comes from the machinery and the bill comes from physics: lifting a gram off a body
## costs its binding energy, which for a planet is four to five orders of magnitude less per
## kilogram than lifting the same mass off Sol (see disassembly.gd).  Short of energy, the tick
## takes proportionally less rather than refusing — a half-powered operation runs slowly.
func _run_disassembly(delta_days: float) -> void:
	_disasm_rate_w = 0.0
	if delta_days <= 0.0 or _cached_planet_stats.is_empty():
		return
	for body: String in _cached_planet_stats:
		if _disassembled.has(body) or _engulfed_planets.has(body):
			continue
		# Not a moon, even one an older save built a Disassembler on.  The bill is the body's
		# binding energy, from its mass in PlanetData, which has no moons — so a moon was taken
		# apart for nothing — and every moon shares one generic crust far heavier than most of
		# them, so Deimos gave up some seven thousand times its own mass.  _fits_body refuses
		# the building there now; this keeps a standing one from digging.
		if _is_moon(body):
			continue
		var rate: float = float((_cached_planet_stats[body] as Dictionary).get("disasm", 0.0))
		if rate <= 0.0:
			continue
		var pd: Dictionary = PlanetData.PLANETS.get(body, {})
		var per_gram_j: float = DisassemblyData.binding_j_per_gram(
			float(pd.get("mass_kg", 0.0)), float(pd.get("radius_km", 0.0)))
		# Layer by layer through the frame's days.  One layer a frame, a frame that emptied a layer
		# stopped there and the rest of its days went for nothing: Mercury's 8 t of exosphere
		# cost a day at 1× and a whole year at 10 000×, half of a two-year run.
		var days_left: float = delta_days
		var took_any: bool = false
		for _guard in range(DisassemblyData.LAYER_ORDER.size() + 1):
			var layer: String = _next_layer(body)
			if layer == "" or days_left <= 0.0:
				break
			# Never take more than the layer holds.  Capped BEFORE the bill is worked out, so only
			# what is taken is paid for — charged for the full rate, the last scrap of every layer
			# cost as much as a full tick, which in fast mode emptied the reserve at each layer.
			var remaining: Dictionary = _layer_remaining(body, layer)
			var left: float = 0.0
			for compound: String in remaining:
				left += float(remaining[compound])
			var take: float = minf(rate * days_left, left)
			if take <= 0.0:
				break
			var short_of_power: bool = false
			# The reserve is held in watt-days, the same unit _run_star_lifters spends from, so the
			# joules the physics is stated in have to be converted before they can be paid.
			if per_gram_j > 0.0:
				var need_wd: float = take * per_gram_j / DAY_SECONDS
				var have_wd: float = maxf(float(ResearchTree.resources.get("energy", 0.0)), 0.0)
				var spend_wd: float = minf(need_wd, have_wd)
				if spend_wd <= 0.0:
					break
				if spend_wd < need_wd:
					take *= spend_wd / need_wd
					short_of_power = true
				ResearchTree.resources["energy"] = have_wd - spend_wd
				_disasm_rate_w += spend_wd / delta_days
			# Split by what the layer is actually made of.  Not through _extraction_split: an
			# excavation that lifts the whole layer has nothing to prioritise, and the player's
			# mining allocation is about which seams to work.
			var inv: Dictionary = _planet_inv(body)
			for compound: String in remaining:
				var share: float = float(remaining[compound]) / left
				var g: float = take * share
				inv[compound] = float(inv.get(compound, 0.0)) + g
				_record_removed(body, layer, compound, g)
				_note_dug(body, compound, g)
			_mirror_matter(take)
			took_any = true
			if short_of_power or take < left:
				break   # the power ran out, or the frame's days did, inside this layer
			days_left -= take / rate
		if took_any:
			# The ground being lifted has people standing on it.
			if float(world_pop.get(body, 0.0)) > 0.0:
				grant_achievement("pulling_up_ladder")
			# Capacity follows mass, so the world holds fewer people as it goes and the population
			# loop sheds them down to it.  Nothing else has to kill anybody.
			_pop_cap_mult_cache = -1.0
			_sync_disassembly_visual(body)
		if _next_layer(body) == "":
			_finish_disassembly(body)


## The last layer has gone.  The body stops existing, by the same route the Sun's expansion
## takes one — see _destroy_engulfed_planets, whose consequences are identical.
func _finish_disassembly(body: String) -> void:
	if body == HOME_WORLD:
		grant_achievement("pale_blue_dot")
	if _disassembled.has(body):
		return
	_disassembled[body] = true
	# Whatever was still sitting in its stores is in orbit, not on a planet that no longer
	# exists, so it comes home rather than evaporating with the ground it was dug out of — to
	# Earth, or to a colony still standing when Earth is the world that went (_cargo_home).
	#
	# Unless one of its moons is still lived on or built on.  A moon's stores are kept under its
	# planet's key (see _planet_inv) and the moon outlives its planet being taken apart, so this
	# store is the moon's own: moving it home starved a Titan colony when Saturn went.
	var inv: Dictionary = compound_inventory.get(body, {})
	var carried: float = 0.0
	var moons_hold: bool = false
	for mid: String in PlanetData.MOON_NAMES:
		if mid.begins_with(body + "_moon_") and (colonized_planets.has(mid)
				or float(world_pop.get(mid, 0.0)) > 0.0
				or not (planet_buildings.get(mid, []) as Array).is_empty()):
			moons_hold = true
			break
	var dest: String = "" if moons_hold else _cargo_home(HOME_WORLD)
	if dest != "" and _inv_key(dest) != body and not inv.is_empty():
		var home: Dictionary = _planet_inv(dest)
		for compound: String in inv:
			var g: float = float(inv[compound])
			if g > 0.0:
				home[compound] = float(home.get(compound, 0.0)) + g
				carried += g
		compound_inventory[body] = {}
	_clear_world_holdings(body)     # the build queue too, or it raises a roster on nothing
	_refresh_launch_endpoints()
	var planets := get_node_or_null("WorldRoot/Planets")
	if planets:
		var pnode := planets.get_node_or_null(body)
		if pnode and pnode.has_method("engulf"):
			pnode.engulf()        # the same visual an engulfed world gets: it is simply gone
	_mark_prod_dirty()
	_pop_cap_mult_cache = -1.0
	grant_achievement("core_sample")
	var stores: String = "Nothing of it is left in place."
	if carried > 0.0:
		stores = "Its stores came home." if dest == HOME_WORLD \
			else "Its stores went to %s." % _body_display_name(dest)
	elif moons_hold and not inv.is_empty():
		stores = "Its stores stay with its moons."
	_announce("World disassembled",
		"The last of %s is in orbit. %s" % [_body_display_name(body), stores],
		"disasm_%s_%s" % [body, year])


## Per-world extraction allocation: planet → { compound → weight }.  Empty (the default) means
## the operation takes whatever the ground gives, split by crustal abundance.
var extraction_focus: Dictionary = {}

## Standing storage limits set in the Inventory tab: planet → { compound → grams }.  Anything
## above the limit is discarded as it arrives, so a mine pointed at ore you only need a little
## of stops quietly filling the hold.  A missing entry (or a negative one) means no limit.
var keep_limits: Dictionary = {}

## The extraction picture for one world, for the Extraction panel: every crust compound with its
## natural abundance, the player's current allocation, and the resulting yield.
func extraction_data(planet_name: String) -> Dictionary:
	# What is LEFT of the crust, which is what the mining splits over (_accumulate_compounds).
	# Read off the composition as it was, a deposit already dug out was still listed at its old
	# share and shown arriving.
	var crust: Dictionary = _layer_remaining(planet_name, "crust")
	var total_crust: float = 0.0
	for c in crust:
		total_crust += float(crust[c])
	# Live throughput from the production cache, NOT a fresh sum over the roster: that private
	# copy counted every standing mine whether or not it was switched on, so idling half the
	# fleet left this page still advertising full output.
	var mine_rate: float = _planet_mine_rate(planet_name)
	var focus: Dictionary = extraction_focus.get(planet_name, {})
	# The mining's own split: the floor every compound gets from the ground as it lies, plus its
	# part of the steered rest.  An allocation whose deposits are all gone falls back to
	# abundance, as the mining does.
	var split: Dictionary = _extraction_split(planet_name, crust)
	var aimed: Dictionary = _steered_allocation(planet_name, crust)
	var rows: Array = []
	for compound: String in crust:
		var abundance: float = float(crust[compound]) / total_crust if total_crust > 0.0 else 0.0
		rows.append({
			"compound": compound,
			"abundance": abundance,
			# The least it can get, and its share of the part that can be steered.
			"floor": EXTRACTION_BULK_FLOOR * abundance,
			"alloc": float(aimed.get(compound, 0.0)) if not aimed.is_empty() else abundance,
			"weight": float(split.get(compound, 0.0)),
		})
	return {"rows": rows, "mine_rate": mine_rate, "focused": not focus.is_empty(),
		"bulk_floor": EXTRACTION_BULK_FLOOR}

## Store a world's extraction allocation (weights are normalised by the panel).  An allocation
## for no world is refused: it would be saved under "" and steer nothing.
func set_extraction_focus(planet_name: String, weights: Dictionary) -> void:
	if planet_name == "":
		return
	if weights.is_empty():
		extraction_focus.erase(planet_name)
	else:
		extraction_focus[planet_name] = weights.duplicate()

## Vent CO₂ from combustion power plants into each planet's atmosphere, in
## proportion to the energy they generate (production.energy × co2_per_energy),
## scaled by elapsed game-days so it tracks the timescale like all other flows.
## Burn this slice's fuel for every plant with a "consumption" block, drawing from the world it
## stands on.  A world that can only cover part of its demand runs its whole fuel fleet at that
## fraction (and burns only that fraction), so power fades as the seams run dry rather than
## cutting out.  Sets _fuel_factor per planet and the live fuel-burning output for _combine_production.
##
## The off-world share of that output is what the link is offered (_combine_production), so it is
## refreshed here too.  Left to the last rebuild, which may be many ticks old, the link carried
## plants that had run dry and turned away fuel delivered since.
func _consume_fuel(delta_days: float) -> void:
	if _prod_dirty:
		_recompute_production_cache()
	if _cached_planet_fuel.is_empty():
		_fuel_factor = {}
		_live_fossil_energy = 0.0
		_off_world_energy = _off_world_base_energy
		return
	var live: float = 0.0
	var off_live: float = 0.0
	var factors: Dictionary = {}
	for planet_name: String in _cached_planet_fuel:
		var demand: Dictionary = _cached_planet_fuel[planet_name]
		# One ratio PER FUEL: every plant burning it draws on the same pool and is cut back
		# together, while a plant burning a different fuel is untouched.
		var ratio: Dictionary = {}
		for fuel: String in demand:
			# The energy reserve is not drawn here.  This runs before the frame's generation is
			# credited, so drawing it now paid the habitats out of the last frame's leftovers;
			# _draw_life_support takes it once the frame's own generation is in.
			if fuel in GLOBAL_POOLS:
				continue
			var need: float = float(demand[fuel]) * delta_days
			ratio[fuel] = 1.0 if need <= 0.0 \
				else clampf(_get_stockpile(fuel, planet_name) / need, 0.0, 1.0)
			var burned: float = need * float(ratio[fuel])
			if burned > 0.0:
				_deduct_stockpile(fuel, burned, planet_name)
		# A plant runs at the share of its scarcest input — one fuel short throttles only it.
		# A draw on the reserve counts as met until _draw_life_support settles it; nothing that
		# generates power draws on the reserve, so the energy summed below is final here.
		var pfac: Dictionary = {}
		for b_name: String in _cached_planet_plants.get(planet_name, {}):
			var rec: Dictionary = _cached_planet_plants[planet_name][b_name]
			var f: float = 1.0
			for fuel: String in (rec["fuel"] as Dictionary):
				f = minf(f, float(ratio.get(fuel, 1.0)))
			pfac[b_name] = f
			live += float(rec["energy"]) * f
			if planet_name != HOME_WORLD:
				off_live += float(rec["energy"]) * f
		factors[planet_name] = pfac
	_fuel_factor = factors
	_live_fossil_energy = live
	_off_world_energy = _off_world_base_energy + off_live

## What the structures with a "consumption" draw on the energy reserve — habitats, domes,
## Hydroponics Bays, Climate-Controlled Farms — took this frame, in watts averaged over it.  The
## top bar takes it off net generation (net_energy_w), as the wiki's "habitat draws come off
## generation first" says; left out, the bar promised more than the reserve ever got.
var _life_support_rate_w: float = 0.0

## Take this frame's draws on the global pools (in practice the energy reserve), after the frame's
## generation has been credited, and settle the supply share of everything that makes them.
##
## One ratio per pool across EVERY world, where _consume_fuel's ratios are per world: the reserve
## is one civilisation-wide store, so everything drawing on it is cut back together.  Walked world
## by world, the first world in the list took its whole draw and the last one took what was left.
func _draw_life_support(delta_days: float) -> void:
	_life_support_rate_w = 0.0
	if delta_days <= 0.0 or _cached_planet_fuel.is_empty():
		return
	var want: Dictionary = {}          # pool → what every world together asks of it this frame
	for planet_name: String in _cached_planet_fuel:
		var demand: Dictionary = _cached_planet_fuel[planet_name]
		for fuel: String in demand:
			if fuel in GLOBAL_POOLS:
				want[fuel] = float(want.get(fuel, 0.0)) + float(demand[fuel]) * delta_days
	if want.is_empty():
		return
	var ratio: Dictionary = {}
	for pool: String in want:
		var need: float = float(want[pool])
		var r: float = 1.0 if need <= 0.0 \
			else clampf(_get_stockpile(pool, HOME_WORLD) / need, 0.0, 1.0)
		ratio[pool] = r
		var drawn: float = need * r
		if drawn > 0.0:
			_deduct_stockpile(pool, drawn, HOME_WORLD)
		if pool == "energy":
			_life_support_rate_w = drawn / delta_days
	for planet_name: String in _cached_planet_plants:
		var pfac: Dictionary = _fuel_factor.get(planet_name, {})
		for b_name: String in _cached_planet_plants[planet_name]:
			for fuel: String in ((_cached_planet_plants[planet_name][b_name] as Dictionary)["fuel"] as Dictionary):
				if ratio.has(fuel):
					pfac[b_name] = minf(float(pfac.get(b_name, 1.0)), float(ratio[fuel]))
		_fuel_factor[planet_name] = pfac

## What the production lines' "energy" inputs took from the reserve this frame, in watts.
var _lines_energy_rate_w: float = 0.0

## Net generation as the reserve actually sees it, in watts: production.energy (generation after the
## link, the heat limit and upkeep) less everything that drew on the reserve this frame —
## life support, the production lines, the star lifters, the core mixers and the disassemblers.
## What the top bar shows, so it is what the reserve gains while it is neither full nor empty.
## Builds and launches are left out: they are single payments, not rates.
func net_energy_w() -> float:
	return float(_get_total_production().get("energy", 0.0)) - _life_support_rate_w \
		- _lines_energy_rate_w - _star_lift_rate_w - _husbandry_rate_w - _disasm_rate_w

func _accumulate_emissions(delta_days: float) -> void:
	# Per-planet emission rate (grams/game-day) from combustion plants.
	if _prod_dirty:
		_recompute_production_cache()
	var emit_rate: Dictionary = {}
	for planet_name: String in _cached_planet_stats:
		var st: Dictionary = _cached_planet_stats[planet_name]
		# Always-on emitters are a cached constant; fuel-gated ones are scaled by how well each
		# was fed this tick — a handful of building TYPES, not thousands of buildings.
		var pfac: Dictionary = _fuel_factor.get(planet_name, {})
		var co2_rate: float = float(st["co2_base"])
		for b_name: String in (st["co2_fuel"] as Dictionary):
			co2_rate += float(st["co2_fuel"][b_name]) 				* clampf(float(pfac.get(b_name, 1.0)), 0.0, 1.0)
		if co2_rate > 0.0:
			emit_rate[planet_name] = co2_rate * PoliticsData.co2_mult(policies)

	# Integrate emission AND natural sequestration in closed form: the exact solution
	# of dCO₂/dt = rate − CO₂/τ.  Correct for any delta_days (so a single deep-time
	# frame is right), and CO₂ relaxes toward rate·τ — zero once emissions stop, which
	# is what lets the climate recover when the grid goes clean.
	var decay: float = exp(-delta_days / CO2_SEQUESTRATION_DAYS)
	var gain: float = CO2_SEQUESTRATION_DAYS * (1.0 - decay)
	var planets: Dictionary = {}
	for p: String in atmospheric_co2:
		planets[p] = true
	for p: String in emit_rate:
		planets[p] = true
	for p: String in planets:
		var co2: float = float(atmospheric_co2.get(p, 0.0)) * decay + float(emit_rate.get(p, 0.0)) * gain
		if co2 < 1.0:
			atmospheric_co2.erase(p)
		else:
			atmospheric_co2[p] = co2

## Current life expectancy in years: the 1945 baseline raised by each unlocked medical
## research node and reduced by pollution from a CO2-emitting power grid.
func _life_expectancy() -> float:
	var le: float = BASE_LIFE_EXPECTANCY
	for node_id: String in MEDICAL_RESEARCH:
		if ResearchTree.is_unlocked(node_id):
			le += float(MEDICAL_RESEARCH[node_id])
	le -= _dirty_power_fraction() * POLLUTION_LE_PENALTY
	le += PoliticsData.life_expectancy_bonus(policies)   # healthcare vs pollution
	# What medicine and politics reach, the population's own life history scales.  One figure
	# rather than one per world, because every consumer of this — the stats line, the quality
	# index, people-ever-lived — is civilisation-wide, and a population-weighted average is the
	# honest single number for a civilisation of several stocks.
	return maxf(MIN_LIFE_EXPECTANCY, le * _pop_weighted_life)

## Fraction of total power generation (buildings + Dyson swarm) that comes from
## CO2-emitting plants — drives the pollution penalty on life expectancy.
func _dirty_power_fraction() -> float:
	var dirty: float = 0.0
	var total: float = 0.0
	if _prod_dirty:
		_recompute_production_cache()
	for p_name: String in _cached_planet_stats:
		var st: Dictionary = _cached_planet_stats[p_name]
		var pfac: Dictionary = _fuel_factor.get(p_name, {})
		total += float(st["e_total"])
		dirty += float(st["e_dirty"])
		# Idle (unfuelled) plants neither generate nor pollute — they scale out of both sides.
		for b_name: String in (_cached_planet_plants.get(p_name, {}) as Dictionary):
			var f: float = clampf(float(pfac.get(b_name, 1.0)), 0.0, 1.0)
			total += float((_cached_planet_plants[p_name][b_name] as Dictionary)["energy"]) * f
			dirty += float((st["e_fuel_dirty"] as Dictionary).get(b_name, 0.0)) * f
	# Only the swarm power that actually landed counts -- what the link could not carry was
	# never generated, so it belongs in neither side of the ratio.
	var offered: float = _link_offered
	total += _bld_swarm * (_link_delivered / offered if offered > 0.0 else 1.0)
	return dirty / total if total > 0.0 else 0.0

# Returns compute rate (population + buildings, boosted by tech and policy).
func _get_compute_rate() -> float:
	if _prod_dirty:
		_recompute_production_cache()
	_combine_production()
	return _cached_compute

# Returns per-second production of every storable resource.
#
# The frame's production pass comes through here, so this is where the Sun's drift is noticed.
func _get_total_production() -> Dictionary:
	_check_solar_drift()
	if _prod_dirty:
		_recompute_production_cache()
	_combine_production()
	return _cached_prod

func get_planet_data(planet_name: String) -> Dictionary:
	var d := {
		"name":       _body_display_name(planet_name),
		# Population is global and attributed to Earth (humanity's home); colonies
		# show 0 here.  Always a whole number of people.
		"population": int(world_pop.get(planet_name, 0)),   # this world's own population
		"energy":     0.0,
		"compute":    0.0,
	}

	# The Sun is a body the player can eventually re-engineer, so its panel carries the star's
	# state instead of a colony's: what is left of it, what it puts out, and the two dates that
	# end the solar system.  All of it moves once mass is lifted.
	if planet_name == "sun":
		d["star"] = {
			"mass_msun":    SolarSystem.star_mass_msun,
			"luminosity":   SolarSystem.sun_luminosity_lsun(float(year)),
			"radius_solar": SolarSystem.sun_radius_solar(float(year)),
			"ageing":       1.0 / StarModel.lifetime_stretch(SolarSystem.star_mass_msun),
			"red_giant":    SolarSystem.sun_red_giant_year(),
			"nebula":       SolarSystem.sun_nebula_year(),
			"engineered":   SolarSystem.star_is_engineered(),
			"fate":         SolarSystem.sun_fate_text(),
			"dated_fate":   SolarSystem.sun_fate_dates_known(),
			"shade":        SolarSystem.star_shade_fraction,
			"rejuvenated":  SolarSystem.star_age_offset_years,
			"drift":        SolarSystem.star_drift_dist_ly,
			"drift_speed":  SolarSystem.star_velocity_ms,
			"thrust_aim":   SolarSystem.star_thrust_target,
			"mirrors":      SolarSystem.star_mirror_coverage,
			# What the sail is actually pushing with.  The journey is the wrong readout to
			# judge the mirror by — drift is 0.000 ly and the speed a ten-thousandth of a metre
			# per second for the whole of a normal run, at every size of mirror — so without
			# this line retrofitting it to twice the sky changes nothing the player can see.
			"mirror_thrust": StarModel.shkadov_thrust_n(
				SolarSystem.star_mirror_coverage, SolarSystem.sun_luminosity_lsun()),
		}

	# Larder: what this world holds to eat, what it eats per day, and how long that lasts.
	var inv_f: Dictionary = _planet_inv(planet_name)
	var stored_food: float = 0.0
	for fk: String in FOOD_TYPES:
		stored_food += maxf(0.0, float(inv_f.get(fk, 0.0)))
	var eat_rate: float = float(world_pop.get(planet_name, 0.0)) * FOOD_PER_CAPITA
	# Carrying capacity, split the way _world_capacity computes it, so the planet panel can show
	# where a world's ceiling actually comes from.
	var cap_mult: float = _capacity_scale(planet_name)
	d["natural_capacity"]    = _natural_capacity(planet_name) * cap_mult
	d["artificial_capacity"] = _artificial_capacity(planet_name) * cap_mult
	_fold_moon_keep_limits()
	d["keep_limits"] = (keep_limits.get(_inv_key(planet_name), {}) as Dictionary).duplicate()
	d["food_stored"] = stored_food
	d["food_demand"] = eat_rate
	d["food_days"]   = (stored_food / eat_rate) if eat_rate > 0.0 else -1.0
	d["famine"]      = float(_famine.get(planet_name, 0.0))

	var built: Array = planet_buildings.get(planet_name, [])
	var counts: Dictionary = {}
	var mine_output_rate: float = 0.0
	for b_name in built:
		counts[b_name] = counts.get(b_name, 0) + 1
	# Live output, not nameplate: these come from the production cache, which already counts
	# only the switched-on copies, and from the fuel factors, which say how much of the
	# fuel-burning fleet is actually fed.  Summing the roster here instead meant the readouts
	# sat still while the grid browned out underneath them.
	if _prod_dirty:
		_recompute_production_cache()
	var pst: Dictionary = _cached_planet_stats.get(planet_name, {})
	d["energy"]  = _planet_power(planet_name)
	d["compute"] = float(pst.get("compute", 0.0)) * _policy_compute_mult()
	mine_output_rate = _planet_mine_rate(planet_name)
	# Power made anywhere but the home world has to be beamed there, and the link delivers the
	# same fraction of everything offered to it.  This world's part of what it could not carry
	# is what the panel's "link full" warning reports.
	if planet_name != HOME_WORLD and float(d["energy"]) > 0.0 and _link_offered > 0.0:
		d["link_offered"]   = float(d["energy"])
		d["link_delivered"] = float(d["energy"]) * _link_delivered / _link_offered

	# A planet's compute is dominated by its people: every individual contributes
	# the best unlocked evolution node's FLOP/s (buildings add on top).  Without
	# this the panel only showed the tiny building compute, missing the population.
	var flops_per_person: float = evolution_ui.get_unlocked_compute_per_individual() \
		if evolution_ui else 1.0e17
	# A brownout curtails the minds and the machines alike, as it does the global figure in
	# _combine_production — and policy lifts the minds as it does the machines there.  The
	# people's share went without it, so the Info tab read a quarter under the top bar on a world
	# that was the whole civilisation.
	d["compute"] = (d["compute"] + float(d["population"]) * flops_per_person \
		* _policy_compute_mult()) * _grid_ratio

	var buildings_list: Array = []
	for b_name in counts:
		buildings_list.append({"name": b_name, "count": counts[b_name]})
	d["buildings"] = buildings_list
	# Composition as the removal ledger leaves it: every layer net of what mining and
	# disassembly have taken out of it, with the CO2 combustion has put back.
	var inv: Dictionary = _planet_inv(planet_name)
	var raw_comp: Dictionary = _body_composition(planet_name)
	if raw_comp.is_empty():
		d["composition_g"] = raw_comp
	else:
		var comp: Dictionary = {}
		for layer: String in raw_comp:
			# Straight off the removal ledger, which already folds in the CO2 combustion put
			# back.  This used to subtract whatever the world was HOLDING, so spending the ore
			# grew the crust back and a body could never be exhausted.
			comp[layer] = _layer_remaining(planet_name, layer)
		d["composition_g"] = comp
	d["compound_inventory"] = inv.duplicate()
	d["disassembly"] = disassembly_state(planet_name)

	# Per-compound mine output: distribute mine_output_rate by crust mass fractions.
	var crust_comp: Dictionary = (_body_composition(planet_name) as Dictionary).get("crust", {})
	var mined: Dictionary = {}
	if mine_output_rate > 0.0 and not crust_comp.is_empty():
		# The SAME split the mining itself uses, over what is LEFT of the crust, so a deposit the
		# player has allocated away from, or has dug out, reads as zero here instead of going on
		# reporting its crustal share.
		var split: Dictionary = _extraction_split(planet_name,
			_layer_remaining(planet_name, "crust"))
		for compound: String in split:
			mined[compound] = float(split[compound]) * mine_output_rate
		# A crust compound allocated nothing still belongs in the list, at zero — dropping it
		# would make the row vanish the moment the player turned it off.
		for compound: String in crust_comp:
			if not mined.has(compound):
				mined[compound] = 0.0

	# Also surface any compounds currently in this planet's inventory that were
	# produced by manufacturing recipes (not mined), so the panel shows them.
	# Use a rate of 0 so they appear in the list without a misleading +x/s figure.
	for compound: String in inv:
		if float(inv[compound]) > 0.0 and not mined.has(compound):
			mined[compound] = 0.0

	d["mined_resources"] = mined

	# Manufacturing Capacity — effective work/day and the load the active recipes place
	# on it, so the panel shows how much industry this world can run (and whether it's
	# saturated).  Factories raise the capacity.
	d["mc_capacity"] = _planet_mc_capacity(planet_name)
	d["mc_used"]     = float((_last_mc_state.get(planet_name, {}) as Dictionary).get("demand", 0.0))
	# Civilisation-wide labour staffing fraction (0..1): the finite workforce can only run so
	# much built capacity, so a shrinking population throttles every world's MC until
	# automation research offsets it.
	d["labor_staffing"] = _mc_staffing()

	# Active construction on this world — its building speed is this planet's MC, so the
	# panel can show what's being raised and how close it is.
	var queue: Array = build_queue.get(planet_name, [])
	var mc_rate: float = _planet_free_mc(planet_name)   # spare capacity after recipes
	var con_list: Array = []
	for job: Dictionary in queue:
		var work: float = maxf(1.0, float(job.get("work", 1.0)))
		var prog: float = float(job.get("progress", 0.0))
		var eta: float = (work - prog) / mc_rate if mc_rate > 0.0 else -1.0
		con_list.append({
			"name": str(job.get("building", "")),
			"frac": clampf(prog / work, 0.0, 1.0),
			"eta_days": eta,   # of the front job; later jobs wait their turn
		})
	d["construction"] = con_list

	# Storage — per-planet capacity and global usage for the info panel.
	d["storage_cap"]        = _get_planet_storage_cap(planet_name)
	d["global_storage_cap"] = _cached_storage_caps.duplicate()
	d["global_resources"]   = {
		"minerals": ResearchTree.resources.get("minerals", 0.0),
		"energy":   ResearchTree.resources.get("energy",   0.0),
	}

	return d

## Current stockpile of every resource/compound that appears in any building cost,
## for the build panel's live affordability colouring (uses the viewed planet's
## inventory, since you build with what's stored on that planet).
func _build_cost_stockpiles() -> Dictionary:
	var have: Dictionary = {}
	for b: Dictionary in BuildingData.all():
		for res: String in (b.get("cost", {}) as Dictionary):
			if not have.has(res):
				have[res] = _get_stockpile(res, current_planet)
	return have

func _get_catalog_for_display() -> Array:
	var has_colony: bool   = _is_body_buildable(current_planet)
	var built: Array = planet_buildings.get(current_planet, [])
	# Tally once instead of rescanning the roster per catalogue entry.  With single-building
	# scale a world holds thousands of structures, and the old nested scan was O(built × catalogue)
	# — tens of millions of comparisons per refresh.
	var tally: Dictionary = {}
	for bn in built:
		tally[bn] = int(tally.get(bn, 0)) + 1
	var result: Array = []
	for b: Dictionary in BuildingData.all():
		var cnt: int = int(tally.get(b["name"], 0))
		# Non-buildable 1945 power plants always remain listed on Earth (their home),
		# even after the player demolishes the last one — so the entry never vanishes.
		# On other worlds they show only while owned.
		var buildable: bool = b.get("buildable", true)
		# A retired tier (buildings.gd "build_levels") is listed only where copies still stand,
		# Earth included: there is nothing to do with its row but run or demolish what is there.
		if not buildable and cnt == 0 and (bool(b.get("retired", false)) or current_planet != "earth"):
			continue
		# Buildings incompatible with this planet type are hidden entirely —
		# not grayed out.  There is no point advertising a Mine on a gas giant.  Through
		# _fits_body, the rule try_build applies, so nothing is offered that it would refuse
		# (a Disassembler on a moon).
		if not _fits_body(b, current_planet):
			continue
		var entry: Dictionary = b.duplicate()
		var req: String = _unmet_requirement(b)
		var tech_ok: bool = req == ""
		entry["available"] = has_colony and tech_ok
		if not has_colony:
			entry["requires"] = "colony_mission"
		elif not tech_ok:
			entry["requires"] = req
		else:
			entry["requires"] = ""
		entry["count"] = cnt
		entry["active"] = clampi(int((active_buildings.get(current_planet, {}) as Dictionary)
			.get(b["name"], cnt)), 0, cnt)
		entry["upkeep"] = float(b.get("_upkeep", 0.0))
		# Share of this type's inputs actually being met on this world (see _consume_fuel).  A
		# building with no consumption block never appears in the map and is always running, so
		# the default is 1.0.  The panel turns this into the green/red split on the Active bar:
		# switched ON is a permission, RUNNING is what the supply chain allows.
		entry["supply"] = clampf(float((_fuel_factor.get(current_planet, {}) as Dictionary)
			.get(b["name"], 1.0)), 0.0, 1.0)
		entry["in_progress"] = _queued_count(current_planet, b["name"])
		# How many more of it this world will take — BUILD_ROOM_UNLIMITED for everything with
		# no "max_count" and no swarm slot to fill, so the panel's batch buttons can compare
		# against it unconditionally.
		entry["build_room"] = build_room(current_planet, str(b["name"]))
		# Current stockpile (on this planet) of each cost resource so the panel can
		# dim the ones the player can't yet afford here.
		var have: Dictionary = {}
		for res: String in (b.get("cost", {}) as Dictionary):
			have[res] = _get_stockpile(res, current_planet)
		entry["have"] = have
		# Upgrade path: what this tier becomes, what the retrofit costs, and whether it can be
		# done right now (one standing, the next tier researched, and the difference affordable).
		var nxt: String = _next_level_name(str(b["name"]))
		entry["next_level"] = nxt
		if nxt != "":
			var up_cost: Dictionary = _upgrade_cost(str(b["name"]), nxt)
			entry["upgrade_cost"] = up_cost
			entry["upgrade_label"] = str(_find_building_def(nxt).get("name", nxt))
			var nreq: String = _unmet_requirement(_find_building_def(nxt))
			var afford: bool = true
			for res: String in up_cost:
				have[res] = _get_stockpile(res, current_planet)   # so it dims like a build cost
				if float(have[res]) < float(up_cost[res]):
					afford = false
			# Copies a queued retrofit has already claimed are not there to upgrade, the same
			# count try_upgrade refuses on.  Counted from the roster alone, one Workshop with its
			# retrofit queued still offered the button, which then did nothing.
			var free: int = maxi(0, cnt - _queued_upgrades(current_planet, str(b["name"])))
			entry["upgrade_free"] = free
			# Everything but the materials, so the panel can re-check those as stock moves
			# without asking for the whole catalogue again.
			entry["upgrade_open"] = free > 0 and nreq == "" and has_colony
			entry["can_upgrade"] = bool(entry["upgrade_open"]) and afford
		result.append(entry)
	return result

## Produces a human-readable label for the planet-type requirement,
## e.g. ["rocky"] → "rocky planet"  |  ["rocky","gas_giant"] → "rocky or gas giant planet"
func _building_type_label(allowed_types: Array) -> String:
	# "star" is solar orbit rather than a kind of planet, so it is named separately instead of
	# reading as "star planet".
	# The same goes for the belts, which are not a kind of planet either.
	var orbit: bool = allowed_types.has("star")
	var belt: bool = allowed_types.has("belt")
	var names: Array = []
	for t: String in allowed_types:
		if t != "star" and t != "belt":
			names.append(str(t).replace("_", " "))
	var extra: Array = []
	if belt:
		extra.append("the asteroid and Kuiper belts")
	if orbit:
		extra.append("solar orbit")
	if names.is_empty():
		return " or ".join(extra)
	return " or ".join([" or ".join(names) + " planet"] + extra)

func select_planet(planet_name: String) -> void:
	# Any body can be inspected without a probe; only an empty id is rejected.
	if not _is_body_selectable(planet_name):
		return
	current_planet = planet_name
	sidebar.hide_all()
	# Populate every tab up front, then reveal the merged panel (tabs switch between them).
	planet_info_page.set_planet_info(get_planet_data(planet_name))
	build_panel.set_planet(planet_name, _get_catalog_for_display())
	if _population_page:
		_population_page.set_stats(_population_stats(current_planet))
		_population_page.set_lineage(population_lineage_state(current_planet))
		_push_evolution_population()
	if _inventory_page:
		_inventory_page.set_inventory(planet_name, get_planet_data(planet_name))
	if _extraction_page:
		_extraction_page.set_extraction(planet_name, extraction_data(planet_name))
	if production_panel:
		production_panel.set_planet(planet_name)
		production_panel.set_mc_state(_last_mc_state)
	_build_ui_dirty = false
	if _planet_tabs:
		_planet_tabs.show()

## Whether a building can stand on this kind of body (its "allowed_types").  The build panel
## hides what can't, but automation rules call try_build directly, so the rule is enforced here
## too — otherwise a standing order could raise a coal plant in a belt.
##
## A structure that takes its body apart does not fit a moon.  The bill is the body's binding
## energy, from its mass, and PlanetData has no moons, so a moon came apart for nothing; and every
## moon shares one generic crust of about 1e25 g, so tiny Deimos gave up some seven thousand times
## its own mass.  Until moons carry their own masses there is nothing honest to charge.
func _fits_body(building: Dictionary, planet_name: String) -> bool:
	if _is_moon(planet_name) and float(building.get("disassembly_rate", 0.0)) > 0.0:
		return false
	var allowed: Array = building.get("allowed_types", [])
	return allowed.is_empty() or allowed.has(str(PLANET_TYPES.get(planet_name, "rocky")))   # moons → rocky

## Stand-in for "no cap at all", which is every structure in the catalogue but the Shkadov
## Mirror and the swarm's arrays.  Returned
## as a number rather than handled with a special case so every caller can just compare against
## how many it wants to build; it is far larger than any batch the panel offers.
const BUILD_ROOM_UNLIMITED: int = 1 << 24

## How many more `building_name` this body will take.
##
## A structure carrying "max_count" (see BuildingData) is counted across its WHOLE FAMILY —
## every tier of it together — because a cap of one Shkadov Mirror means one mirror and not one
## of each size.  Standing structures and queued ones both count, so the cap cannot be beaten by
## filling the build queue.
##
## A queued RETROFIT is deliberately NOT counted: an upgrade consumes the structure it replaces
## rather than adding one (see _complete_build), so the copy it will eat is already in the tally
## and counting the job as well would read the family as over its cap while it is being levelled.
##
## A swarm array is bounded by the swarm's lanes as well: as many as the slots left will hold,
## the same swarm_room() try_build refuses on.  Without it the catalogue offered the Build
## buttons on a full swarm and every press did nothing.
func build_room(planet_name: String, building_name: String) -> int:
	var def: Dictionary = _find_building_def(building_name)
	var room: int = BUILD_ROOM_UNLIMITED
	var panels: int = int(def.get("swarm_panels", 0))
	if panels > 0:
		room = swarm_room() / panels
	var cap: int = int(def.get("max_count", 0))
	if cap <= 0:
		return room
	var base: String = str(def.get("base_name", building_name))
	var spoken_for: int = 0
	for tier: String in BuildingData.tiers(base):
		spoken_for += _count_building(planet_name, tier)
	for job: Dictionary in (build_queue.get(planet_name, []) as Array):
		if str(job.get("upgrade_from", "")) != "":
			continue
		if str(_find_building_def(str(job.get("building", ""))).get("base_name", "")) == base:
			spoken_for += 1
	return mini(room, maxi(0, cap - spoken_for))

## Attempt to build one `building_name` on `planet_name`.  Returns true on success,
## false if it's invalid, research-locked, or unaffordable (the automation executor
## relies on the return value to know when to stop topping up a maintained count).
func try_build(planet_name: String, building_name: String) -> bool:
	var building := _find_building_def(building_name)
	if building.is_empty():
		return false

	if not _is_body_buildable(planet_name):
		return false
	if not _fits_body(building, planet_name):
		return false
	# The swarm is bounded by lane geometry, not by what the player can pay for, and the build
	# queue has no notion of a cap — so it is enforced here, against everything already spoken
	# for: panels standing, satellites in flight, and arrays already queued.
	if int(building.get("swarm_panels", 0)) > 0 and swarm_room() <= 0:
		return false
	# A structure there can only be one of.  The build panel greys its buttons out, but
	# automation rules and the dev console call try_build directly, so the cap is enforced here
	# for the same reason _fits_body is.
	if build_room(planet_name, building_name) <= 0:
		return false

	# A retired tier keeps its definition for the copies still standing, and no more are built.
	# The panel greys it out; automation and the console come through here.
	if not bool(building.get("buildable", true)):
		return false
	if _unmet_requirement(building) != "":
		return false

	# Pay with global resources (energy) and this planet's local compound inventory.
	var cost: Dictionary = building.get("cost", {})
	for resource: String in cost:
		if _get_stockpile(resource, planet_name) < float(cost[resource]):
			return false

	for resource: String in cost:
		_deduct_stockpile(resource, float(cost[resource]), planet_name)

	# Queue the structure for construction rather than raising it instantly: it now takes
	# work that the planet's Manufacturing Capacity grinds through over game-time.
	if not build_queue.has(planet_name):
		build_queue[planet_name] = []
	build_queue[planet_name].append({
		"building": building_name,
		"work": _building_work(building),
		"progress": 0.0,
	})

	# Panels refresh on the throttled tick in _process (coalesced), not per queued build —
	# rebuilding the BuildPanel node tree on every try_build was a construction-lag source.
	_build_ui_dirty = true
	return true

# ── Building levels ───────────────────────────────────────────────────────────

## The next tier up from `building_name` ("Mine" → "Mine II"), or "" at the top of the line.
func _next_level_name(building_name: String) -> String:
	var def: Dictionary = _find_building_def(building_name)
	if def.is_empty():
		return ""
	var base: String = str(def.get("base_name", building_name))
	var want: int = int(def.get("level", 1)) + 1
	for b: Dictionary in BuildingData.all():
		if str(b.get("base_name", "")) == base and int(b.get("level", 1)) == want:
			# Nothing is retrofitted INTO a retired tier, so the line ends below it.
			return "" if not bool(b.get("buildable", true)) else str(b["name"])
	return ""

## The first research a building still needs, or "" when it can be built as far as research goes.
##
## A generated tier needs its level's research AND the base building's own unlock.  It used to be
## the level's research alone, so a tier II came open with precision_manufacturing whatever its
## base was gated on: an Orbital Power Grid II, an Orbital Compute Core II or a Swarm Relay Network II
## could be built before the research that opens the building at all.
func _unmet_requirement(def: Dictionary) -> String:
	var base_req: String = str(BuildingUnlocks.BUILDING_UNLOCK_REQUIREMENTS.get(
		str(def.get("base_name", def.get("name", ""))), ""))
	if base_req != "" and not ResearchTree.is_unlocked(base_req):
		return base_req
	var lreq: String = str(def.get("level_research", ""))
	if lreq != "" and not ResearchTree.is_unlocked(lreq):
		return lreq
	return ""

## What a retrofit costs: the DIFFERENCE between the two tiers, so the materials already
## standing in the old structure count toward the new one.  Resources the higher tier needs
## less of simply drop out (no refunds).
func _upgrade_cost(from_name: String, to_name: String) -> Dictionary:
	var from_cost: Dictionary = _find_building_def(from_name).get("cost", {})
	var to_cost:   Dictionary = _find_building_def(to_name).get("cost", {})
	var out: Dictionary = {}
	for res: String in to_cost:
		var delta: float = float(to_cost[res]) - float(from_cost.get(res, 0.0))
		if delta > 0.0:
			out[res] = delta
	return out

## How many upgrades OUT of `building_name` are already queued on this world — so the player
## can't queue more retrofits than they have standing structures to retrofit.
func _queued_upgrades(planet_name: String, building_name: String) -> int:
	var n: int = 0
	for job: Dictionary in build_queue.get(planet_name, []):
		if str(job.get("upgrade_from", "")) == building_name:
			n += 1
	return n

## Retrofit one standing `building_name` into the next tier up.  Charges only the difference in
## materials and queues the work like any other construction — the old structure keeps running
## until the retrofit completes, then is consumed by it (see _complete_build).
func try_upgrade(planet_name: String, building_name: String) -> bool:
	var to_name: String = _next_level_name(building_name)
	if to_name == "" or not _is_body_buildable(planet_name):
		return false
	# Need a structure that isn't already spoken for by a queued retrofit.
	if _count_building(planet_name, building_name) - _queued_upgrades(planet_name, building_name) <= 0:
		return false
	var to_def: Dictionary = _find_building_def(to_name)
	if _unmet_requirement(to_def) != "":
		return false
	var cost: Dictionary = _upgrade_cost(building_name, to_name)
	for res: String in cost:
		if _get_stockpile(res, planet_name) < float(cost[res]):
			return false
	for res: String in cost:
		_deduct_stockpile(res, float(cost[res]), planet_name)
	if not build_queue.has(planet_name):
		build_queue[planet_name] = []
	# Half the work of building the tier outright — you are enlarging a structure, not
	# raising one from nothing.
	build_queue[planet_name].append({
		"building": to_name,
		"upgrade_from": building_name,
		"work": _building_work(to_def) * 0.5,
		"progress": 0.0,
	})
	_build_ui_dirty = true
	return true

## Whether `origin` holds the whole bill of materials for one `building_name`, and whether the
## structure is unlocked at all.  Used by the carriers that fly a finished structure to the Sun:
## it is built at the origin's expense, so it costs exactly what building it there would.
func _can_afford_structure(building_name: String, origin: String) -> bool:
	var def: Dictionary = _find_building_def(building_name)
	if def.is_empty():
		return false
	if not bool(def.get("buildable", true)) or _unmet_requirement(def) != "":
		return false
	for resource: String in (def.get("cost", {}) as Dictionary):
		if _get_stockpile(resource, origin) < float(def["cost"][resource]):
			return false
	return true


## Charge one structure's full bill of materials to `origin`.
func _charge_structure(building_name: String, origin: String) -> void:
	var cost: Dictionary = _find_building_def(building_name).get("cost", {})
	for resource: String in cost:
		_deduct_stockpile(resource, float(cost[resource]), origin)


## Work (MC·days) needed to assemble a building: the bulk of its material bill, so larger
## structures take proportionally longer.  A planet builds at its MC (work/day), so the
## build time is _building_work / mc_capacity — higher industry ⇒ faster construction.
func _building_work(building: Dictionary) -> float:
	var w: float = 0.0
	for key: String in (building.get("cost", {}) as Dictionary):
		if key == "energy" or key == "science":
			continue          # global pools, not assembled mass
		w += float(building["cost"][key])
	return maxf(BASE_MC * 0.25, w)   # floor so even cheap builds take a beat

## Advance every planet's construction queue.  Each world pours its Manufacturing Capacity
## (work-units/day) into its queued builds in order; a structure is raised the instant its
## work is met, and a fast world can finish several in one time-slice.
func _process_construction(delta_days: float) -> void:
	if build_queue.is_empty() or delta_days <= 0.0:
		return
	for planet: String in build_queue.keys():
		var jobs: Array = build_queue[planet]
		if jobs.is_empty():
			continue
		# Construction uses the manufacturing capacity left AFTER recipes — a world running
		# its factories flat-out has nothing spare to build with until it adds capacity.
		var budget: float = _planet_free_mc(planet) * delta_days   # spare work available
		while budget > 0.0 and not jobs.is_empty():
			var job: Dictionary = jobs[0]
			var need: float = float(job["work"]) - float(job["progress"])
			if budget >= need:
				budget -= need
				jobs.pop_front()
				_complete_build(planet, job)
			else:
				job["progress"] = float(job["progress"]) + budget
				budget = 0.0
		if jobs.is_empty():
			build_queue.erase(planet)

## Finish a construction job: the building now exists, so register it and refresh anything
## that depends on the planet's roster (production cache, panels, star-map weapons).
func _complete_build(planet_name: String, job: Dictionary) -> void:
	var building_name: String = str(job.get("building", ""))
	if building_name == "":
		return
	if not planet_buildings.has(planet_name):
		planet_buildings[planet_name] = []
	# A retrofit consumes the structure it grew out of.  Done here rather than at queue time so
	# the old building keeps producing for the whole span of the upgrade.  If it vanished in the
	# meantime (demolished, or wiped with the colony) the new tier still stands — the materials
	# were already paid, so swallowing them would be the worse outcome.
	var from_name: String = str(job.get("upgrade_from", ""))
	if from_name != "":
		var built: Array = planet_buildings[planet_name]
		var idx: int = built.rfind(from_name)
		if idx != -1:
			built.remove_at(idx)
	planet_buildings[planet_name].append(building_name)
	_mark_prod_dirty(planet_name)

	# Panels refresh on the throttled tick in _process — many completions in one frame
	# (fast-forward) collapse into a single rebuild instead of one per building.
	_build_ui_dirty = true
	if building_name == "Orbital Laser" and sidebar and sidebar.star_map and sidebar.star_map.visible:
		_star_map_changed()   # the laser is now available as a star-map weapon

## How many of `building_name` are queued (under construction) on `planet_name`.
func _queued_count(planet_name: String, building_name: String) -> int:
	var c: int = 0
	for job: Dictionary in build_queue.get(planet_name, []):
		if str(job.get("building", "")) == building_name:
			c += 1
	return c

## Number of `building_name` currently standing on `planet_name`.
## The build panel is pointing at `building_name` on `planet_name`, or at nothing (""): draw that
## structure's lane highlighted if it is orbital there, and take the highlight off whatever had it.
func _on_build_focus(planet_name: String, building_name: String) -> void:
	if is_instance_valid(_infra_focus_body):
		_infra_focus_body.highlight_infra("")
	_infra_focus_body = null
	if building_name == "":
		return
	var body: Node = _body_node(planet_name)
	if body != null and body.has_method("highlight_infra") and body.highlight_infra(building_name):
		_infra_focus_body = body

func _count_building(planet_name: String, building_name: String) -> int:
	# Read the tally the roster pass already built rather than rescanning thousands of entries —
	# batch actions call this repeatedly, and at 10 000 buildings the scan dominated them.
	if _prod_dirty:
		_recompute_production_cache()
	return int((_cached_planet_counts.get(planet_name, {}) as Dictionary).get(building_name, 0))

func _on_build_requested(planet_name: String, building_name: String, count: int = 1) -> void:
	# A manual click gets instant feedback (works while paused, when the throttled tick is
	# not running).  Automation calls try_build directly and stays coalesced/throttled.
	# A batch stops at the first failure, so "+100" with materials for 40 queues 40.
	var placed: int = 0
	for _i in range(maxi(1, count)):
		if not try_build(planet_name, building_name):
			break
		placed += 1
	if placed > 0:
		planet_info_page.set_planet_info(get_planet_data(planet_name))
		if build_panel.visible:
			build_panel.apply_counts(_get_catalog_for_display())   # patch counts in place, no rebuild
		_build_ui_dirty = false

## Player moved a building's active-count slider: switch that many on and refresh the readouts
## (the roster cache is already marked dirty by set_active_count).
func _on_active_changed(planet_name: String, building_name: String, count: int) -> void:
	set_active_count(planet_name, building_name, count)
	planet_info_page.set_planet_info(get_planet_data(planet_name))
	_update_hud()

## Player pressed Upgrade on a building's dropdown: queue the retrofit and refresh the panel
## the same coalesced way a manual build does.
func _on_upgrade_requested(planet_name: String, building_name: String, count: int = 1) -> void:
	var done: int = 0
	for _i in range(maxi(1, count)):
		if not try_upgrade(planet_name, building_name):
			break
		done += 1
	if done > 0:
		planet_info_page.set_planet_info(get_planet_data(planet_name))
		if build_panel.visible:
			build_panel.apply_counts(_get_catalog_for_display())
		_build_ui_dirty = false

func _on_demolish_requested(planet_name: String, building_name: String, count: int = 1) -> void:
	var built: Array = planet_buildings.get(planet_name, [])
	# Enforce per-building minimums (e.g. always keep ≥1 Biomass Burner so energy
	# production can't collapse and soft-lock the economy).
	var standing: int = 0
	for bn in built:
		if bn == building_name:
			standing += 1
	var min_count: int = int((_bdef_cache.get(building_name, {}) as Dictionary).get("min_count", 0))
	# Take down as many as asked, stopping at the floor — a batch never over-demolishes.
	var removable: int = mini(maxi(1, count), standing - min_count)
	if removable <= 0:
		return
	for _i in range(removable):
		var idx: int = built.rfind(building_name)   # remove the last-placed copy
		if idx == -1:
			break
		built.remove_at(idx)
	_mark_prod_dirty(planet_name)
	planet_info_page.set_planet_info(get_planet_data(planet_name))
	if build_panel.visible:
		build_panel.apply_counts(_get_catalog_for_display())   # in place; self-heals if a row vanished
	if launch_panel.visible:
		launch_panel.set_launch_mods(_build_launch_mods_map())

func _on_research_completed(node: ResearchNode) -> void:
	_mark_prod_dirty()
	print("[Game] Unlocked: %s" % node.display_name)
	if current_planet != "" and build_panel.visible:
		build_panel.set_planet(current_planet, _get_catalog_for_display())
	production_panel.refresh_recipes(_completed_research_map())
	if node.id == LAUNCH_UNLOCK_RESEARCH:
		_refresh_launch_access()   # reveal Launches the moment Early Rocketry lands
	if node.id == AUTOMATION_UNLOCK_RESEARCH:
		_refresh_automation_access()   # reveal Automation the moment Industrial AI lands
	_check_population_splits()

# ── Date helpers ─────────────────────────────────────────────────────────────

func _days_in_month(m: int, y) -> int:
	var base: Array[int] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if m == 1 and is_leap(y):
		return 29
	return base[m]

## A date as a save gave it, put back on the calendar: month 0..11, day 0 to its month's last.
## Only a damaged or hand-edited file is ever off it, but _days_in_month indexes a twelve-entry
## table with the month and _to_abs_day does that for every month up to it, so one month of
## 700 002 was seven hundred thousand script errors on a single load.
func _calendar_date(y, m: int, d: int) -> Array:
	var cm: int = clampi(m, 0, 11)
	return [y, cm, clampi(d, 0, _days_in_month(cm, y) - 1)]

## Absolute day index relative to 2026-01-01.  Computed in closed form so it
## stays O(1) even at the billions-of-years timescales the late game reaches —
## a per-year loop here would hang the game once `year` grows large.
func _to_abs_day(y: int, m: int, d: int) -> int:
	var total := d
	for i in range(m):
		total += _days_in_month(i, y)
	return total + _year_start_abs_day(y)

## Days from 2026-01-01 to the first day of year `y` (negative before 2026).
func _year_start_abs_day(y: int) -> int:
	return _days_since_year_one(y) - _days_since_year_one(2026)

## Days elapsed from 0001-01-01 to the first day of year `y`, using the
## proleptic Gregorian leap rule (matches is_leap()).  Closed-form, no loops.
func _days_since_year_one(y: int) -> int:
	var n := y - 1                                   # completed years before y
	return n * 365 + _leap_years_through(n)

## Count of leap years in the inclusive range [year 1 .. year `y`].
func _leap_years_through(y: int) -> int:
	if y <= 0:
		return 0
	@warning_ignore("integer_division")
	var count := y / 4 - y / 100 + y / 400
	return count

func _date_add_days(sy, sm: int, sd: int, n: int) -> Array:
	var ry = sy
	var rm := sm
	var rd := sd + n
	while rd >= _days_in_month(rm, ry):
		rd -= _days_in_month(rm, ry)
		rm += 1
		if rm >= 12:
			rm = 0
			ry = Years.add(ry, 1)
	return [ry, rm, rd]

## Days from one date to another (negative if the second is earlier).  The calendar's own exact
## count while both years are ints a day count can hold; past that, an estimate in floats — a year
## near 1e20 cannot tell its days apart, and an absolute day count there overflows an int.
const _DAY_COUNT_EXACT_YEARS: int = 1_000_000_000_000
func _days_from(y1, m1: int, d1: int, y2, m2: int, d2: int) -> float:
	y1 = Years.held(y1)      # a launch record's year comes back from JSON a float, whole or not
	y2 = Years.held(y2)
	if y1 is int and y2 is int and absi(y1) < _DAY_COUNT_EXACT_YEARS \
			and absi(y2) < _DAY_COUNT_EXACT_YEARS:
		return float(_to_abs_day(y2, m2, d2) - _to_abs_day(y1, m1, d1))
	return (float(y2) - float(y1)) * 365.2425 + float(_day_of_year(m2, d2) - _day_of_year(m1, d1))

## Days into a common year of month `m` (0-11) and day `d` (0-based).
func _day_of_year(m: int, d: int) -> int:
	var total: int = d
	for i in range(clampi(m, 0, 12)):
		total += _days_in_month(i, 2001)
	return total

# ── Launch logic ──────────────────────────────────────────────────────────────

func _compute_launch_display_data() -> Array:
	var result: Array = []
	for launch in active_launches:
		var entry: Dictionary = (launch as Dictionary).duplicate()
		if launch["status"] == "active":
			entry["days_remaining"] = maxi(0, int(_days_from(year, month, day,
				launch["end_year"], int(launch["end_month"]), int(launch["end_day"]))))
			entry["days_to_departure"] = maxi(0, int(_days_from(year, month, day,
				launch.get("start_year", year), int(launch.get("start_month", month)),
				int(launch.get("start_day", day)))))
		result.append(entry)
	return result

## Targets a Colony Ship is on its way to now: { target id → true }.
func _colony_ships_in_flight() -> Dictionary:
	var out: Dictionary = {}
	for l in active_launches:
		if str(l.get("status", "")) == "active" and str(l.get("mission", "")) == "Colony Ship":
			out[str(l.get("target", ""))] = true
	return out

## Why `mission_def` cannot fly to `target` now for a reason neither its bill nor the two bodies'
## kinds show, or "" when nothing of the kind is in the way.  A short phrase, for the panels.
##
## The request path refuses on this and launch_closures() hands the same answers to both panels,
## so what the board greys is what Game refuses.  Each of these used to go through unannounced: a
## carrier whose structure was not researched yet showed its bill covered and did nothing when
## pressed, and a Colony Ship to a settled world was charged, flew, and founded nothing.
##
## `settling` is _colony_ships_in_flight(), passed in so a caller asking about every target walks
## the flights once.  Left empty, a ship in the air closes nothing — which is what a standing
## rule is told, since its own ship in flight is that rule at strength.
func _launch_closed(mission_def: Dictionary, target: String, settling: Dictionary = {}) -> String:
	var structure: String = str(mission_def.get("structure", ""))
	if structure != "":
		var req: String = _unmet_requirement(_find_building_def(structure))
		if req != "":
			return "needs %s" % _research_title(req)
		# A carrier puts its structure on the target's roster, which is building there, and solar
		# orbit opens to building with SOLAR_ORBIT_RESEARCH.  Flown before that, a vault stood at
		# the Sun where nothing else could yet be built.
		if not _is_body_buildable(target):
			return "building in solar orbit needs %s" % _research_title(SOLAR_ORBIT_RESEARCH) \
				if target == "sun" else "%s cannot be built on" % _body_display_name(target)
	if str(mission_def.get("name", "")) == "Colony Ship":
		# The arrival founds nothing at home or on a world already settled (see
		# _process_launch_arrivals), so a ship sent there was every vehicle spent for nothing.
		# Home in particular: the panel offers origin == target as a local orbit insertion, and
		# a Colony Ship flown that way once put HOME_WORLD into colonized_planets as well.
		if target == HOME_WORLD:
			return "%s is the home world" % _body_display_name(target)
		if colonized_planets.has(target):
			return "%s is already settled" % _body_display_name(target)
		if settling.has(target):
			return "a Colony Ship is already on its way to %s" % _body_display_name(target)
	return ""

## A research node's name as the tree shows it.
func _research_title(id: String) -> String:
	var node: ResearchNode = ResearchTree.get_research_node(id)
	return node.display_name if node != null else id.replace("_", " ").capitalize()

## { "world|building" → why it is closed for now } for every standing build rule that try_build
## would refuse today for a reason the game can lift — a world not yet settled, research not yet
## done — so the automation panel can say why the rule is not firing (its own _rule_refusal
## covers what can never fire).  A handful of rules; nothing walks a roster.
func build_closures() -> Dictionary:
	var out: Dictionary = {}
	for r: Variant in _automation_rules:
		if not (r is Dictionary) or str((r as Dictionary).get("type", "")) != "build":
			continue
		var rule: Dictionary = r
		var planet: String = str(rule.get("planet", ""))
		var bname: String = str(rule.get("building", ""))
		var why: String = ""
		if not _is_body_buildable(planet):
			why = "nothing can be built on %s until it is settled" % _body_display_name(planet) \
				if not _world_gone(planet) else "%s is gone" % _body_display_name(planet)
		else:
			var req: String = _unmet_requirement(_find_building_def(bname))
			if req != "":
				why = "needs %s" % _research_title(req)
		if why != "":
			out[planet + "|" + bname] = why
	return out

## { mission name → { target id → why it is closed } } for every target each mission's kind rules
## allow, listing only the closed ones (see _launch_closed).  `count_flights` false leaves out a
## Colony Ship already on its way, for the automation panel's rules.
func launch_closures(count_flights: bool = true) -> Dictionary:
	var settling: Dictionary = _colony_ships_in_flight() if count_flights else {}
	var kinds: Dictionary = body_kinds()
	var out: Dictionary = {}
	for m: Dictionary in MissionData.MISSION_TYPES:
		var closed: Dictionary = {}
		for id: String in kinds:
			if not MissionData.allows_target(m, str(kinds[id])):
				continue
			var why: String = _launch_closed(m, id, settling)
			if why != "":
				closed[id] = why
		if not closed.is_empty():
			out[str(m["name"])] = closed
	return out

func _on_launch_requested(params: Dictionary) -> void:
	var m_name: String = params.get("mission", "")
	var mission_def: Dictionary = {}
	for m in MissionData.MISSION_TYPES:
		if m["name"] == m_name:
			mission_def = m
			break
	if mission_def.is_empty():
		return

	var origin_name: String = params.get("origin", "earth")
	var target_name: String = params.get("target", "")
	var arrival: String = params.get("arrival", "orbit")

	# Nothing flies to or from a world that has stopped existing.  The panels stop offering one
	# when it goes, but a standing rule written before then still names it.
	if _world_gone(target_name) or _world_gone(origin_name):
		return

	# The panels only offer combinations that pass this, but automation rules and the console
	# call straight in here, so the rule is enforced where the launch actually happens.
	if not MissionData.allows_arrival(mission_def, body_kind(target_name), arrival):
		return

	# What neither the bill nor the bodies' kinds decide: the research a carrier's structure
	# needs, a build site not yet open, a world already settled or already being settled.
	var settling: Dictionary = _colony_ships_in_flight() if m_name == "Colony Ship" else {}
	if _launch_closed(mission_def, target_name, settling) != "":
		return

	# Solar Deployment ferries a batch of manufactured Solar Satellites to the Sun.
	# Validate (and size) the payload before spending anything on the launch vehicle.
	var sat_payload: int = 0
	# A structure mission carries one finished building instead of manufactured units: its whole
	# bill of materials is paid at the origin now, and it is simply standing at the Sun when the
	# carrier arrives.
	var structure: String = str(mission_def.get("structure", ""))
	if structure != "":
		if target_name != "sun":
			return                                    # these carriers only fly to the Sun
		if not _can_afford_structure(structure, origin_name):
			return
		# CHECKED here, CHARGED below with everything else.  It used to be paid for on this
		# line, which is three `return`s above the point of no return: a carrier that could
		# afford its structure but not its rockets destroyed the whole bill of materials and
		# flew nothing.  Through a standing automation rule that repeated every tick, because
		# the launch never happened and the fleet was therefore never at strength.
	elif mission_def.get("sun_only", false):
		if target_name != "sun":
			return                                    # this carrier only flies to the Sun
		var room: int = swarm_room()
		if room <= 0:
			return                                    # swarm already full
		# A deployable unit costs real tonnage, not one gram — see MissionData.PAYLOAD_MASS_PER_UNIT.
		var unit_mass: float = MissionData.PAYLOAD_MASS_PER_UNIT
		var avail: int = int(_get_stockpile(mission_def.get("payload", ""), origin_name) / unit_mass)
		sat_payload = mini(int(mission_def.get("payload_per_launch", 0)), mini(avail, room))
		if sat_payload <= 0:
			return                                    # no satellites stockpiled to loft

	# A launch spends two things, both from the origin world's inventory: the PROPELLANT, whose
	# quantity comes from the trajectory's energy requirement (LaunchPlanner.propellant_mass), and
	# the VEHICLES themselves, which are expended — nothing is recovered from orbit.  A harder
	# transfer or a worse window costs more fuel; a heavier mission costs more airframes.
	var fuel_id: String = str(params.get("fuel_id", ""))
	var fuel_amount: float = maxf(0.0, float(params.get("fuel_amount", 0.0)))
	if fuel_id == "":
		return
	# Cargo: a Supply Run carries whatever the player put in the manifest.  The goods are taken
	# from the origin now and delivered on arrival, and the hold costs extra rockets in
	# proportion to its mass — otherwise a supply run would move a world for the price of four.
	#
	# Only a mission with a hold (MissionData "cargo") takes one.  The launch panel keeps its
	# manifest across a change of mission, so a Survey could arrive here carrying the Supply
	# Run's hold, and it was charged and flown.
	#
	# Filtered rather than trusted, because a manifest can arrive from a STANDING ORDER written
	# before this rule existed and saved to disk.  A civilisation-wide pool in the hold is a
	# round trip to nowhere — deducted from the pool here, added back to the same pool on
	# arrival — and its grams-of-joules mass would price the rockets for it.  Dropping the entry
	# flies the rest of the hold; refusing the launch outright would strand a rule the player
	# cannot see the manifest of.
	var manifest: Dictionary = _hold_manifest(mission_def, params.get("cargo", {}) as Dictionary)
	var rocket_mass: float = _launch_rocket_mass(int(params.get("rockets", 0)), manifest)
	# Everything the launch takes from the origin, summed per key and checked as totals.  Checked
	# one part at a time, a hold full of the propellant (or of Rocket) passed against the whole
	# stockpile and so did the fuel; the deductions then clamped at zero while the whole hold was
	# still delivered, and the difference was made out of nothing — every tick, under a rule.
	var bill: Dictionary = {}
	if structure != "":
		var scost: Dictionary = _find_building_def(structure).get("cost", {})
		for res: String in scost:
			bill[res] = float(bill.get(res, 0.0)) + float(scost[res])
	bill[fuel_id] = float(bill.get(fuel_id, 0.0)) + fuel_amount
	bill["Rocket"] = float(bill.get("Rocket", 0.0)) + rocket_mass
	for res: String in manifest:
		bill[res] = float(bill.get(res, 0.0)) + float(manifest[res])
	if sat_payload > 0:
		var pkey: String = str(mission_def.get("payload", ""))
		bill[pkey] = float(bill.get(pkey, 0.0)) + float(sat_payload) * MissionData.PAYLOAD_MASS_PER_UNIT
	for res: String in bill:
		if _get_stockpile(res, origin_name) < float(bill[res]):
			return                      # the origin cannot cover it all; nothing is spent
	# ── Past here nothing can refuse the launch, so this is where everything is paid for ──
	if structure != "":
		_charge_structure(structure, origin_name)
	if fuel_amount > 0.0:
		_deduct_stockpile(fuel_id, fuel_amount, origin_name)
	if rocket_mass > 0.0:
		_deduct_stockpile("Rocket", rocket_mass, origin_name)
	for res: String in manifest:
		_deduct_stockpile(res, float(manifest[res]), origin_name)   # loaded aboard
	if sat_payload > 0:
		_deduct_stockpile(mission_def.get("payload", ""),
			float(sat_payload) * MissionData.PAYLOAD_MASS_PER_UNIT, origin_name)

	var start_offset: int = int(params.get("start_offset", 0))
	# The panel books a DATE (1-indexed, as it shows it).  An offset counted from the date it was
	# last pushed was up to a UI pass behind, which at the fast day-mode rungs is a hundred
	# game-days, and added to today it put the departure that far past the window the fuel and
	# the flight time were priced for.  A date already gone by is flown now.
	var booked: Variant = params.get("start_date", null)
	if booked is Array and (booked as Array).size() == 3:
		# Against the date the panel was given (Years.cal), which past an int's reach is a stand-in.
		start_offset = maxi(0, int(_days_from(Years.cal(year), month, day,
			int(booked[0]), int(booked[1]) - 1, int(booked[2]) - 1)))
	# The panel already folded the origin's duration discount into params.duration,
	# so use it directly — re-applying here would shorten the trip twice and make
	# the actual arrival disagree with the time shown at launch.
	var duration: int    = int(params.get("duration", 30))
	var start_date := _date_add_days(year, month, day, start_offset)
	var end_date   := _date_add_days(start_date[0], start_date[1], start_date[2], duration)

	var launch := {
		"id":          _next_launch_id,
		"mission":     m_name,
		"origin":      origin_name,
		"target":      target_name,
		"arrival":     arrival,
		"payload":     sat_payload,
		"structure":   structure,
		"start_year":  start_date[0],
		"start_month": start_date[1],
		"start_day":   start_date[2],
		"end_year":    end_date[0],
		"end_month":   end_date[1],
		"end_day":     end_date[2],
		"cargo":       manifest,          # delivered to the target on arrival
		"status":      "active",
	}
	# The founders board now, so the group that lands is the order standing at launch — the one
	# the vehicles above were priced for.  Read again on arrival, an order changed while the ship
	# was in the air landed a group up to a hundred times the size of the one paid for.
	if m_name == "Colony Ship":
		var order: Dictionary = StockData.normalise(colony_stock)
		launch["colony_stock"] = {"founders": str(order["founders"]),
			"traits": (order["traits"] as Array).duplicate()}
	_next_launch_id += 1
	active_launches.append(launch)
	launch_panel.refresh_launches(_compute_launch_display_data())
	# The panel keeps its hold until it hears the launch went up: a refused one leaves the
	# manifest as the player wrote it.
	launch_panel.launch_accepted(int(launch["id"]))

	# The swarm slot is committed with the launch, not with its craft, so swarm_room() counts
	# it whether or not there is a body node to draw a flight from.  Arrival gives it back.
	var reserved: int = swarm_panels() + _pending_swarm
	if sat_payload > 0:
		_pending_swarm += sat_payload

	# The UI pass that keeps the board current does not run while the game is paused, so a launch
	# made then left the panel showing the stock, swarm room and closures from before it, and the
	# next press was priced against goods already spent and refused without a word.
	if launch_panel.visible:
		launch_panel.set_launch_closures(launch_closures())
		launch_panel.set_swarm_state(_build_satellite_stock(), swarm_panels(), _swarm_max(),
			swarm_room())
		launch_panel.set_launch_stock(_build_launch_stock())

	# Spawn a craft for every launch, including local orbit insertions where the
	# target is the origin planet itself (it just settles straight into orbit).
	#
	# A launch booked for a later date is spawned NOW but waits on its pad: its flown days start
	# at minus the offset (see Satellite.begin_transfer).  It used to depart the moment the button
	# was pressed and fly its duration from today, arriving the whole offset early — so planning
	# a launch for a better window did nothing but bill for the window.
	if target_name != "":
		var origin_planet: Planet = _craft_planet(origin_name)
		var target_planet: Planet = _craft_planet(target_name)
		if origin_planet and target_planet:
			if sat_payload > 0:
				# Solar Deployment: the rocket flies to its reserved swarm slot and, on
				# arrival, becomes the deployed collector there.
				# The spawner leads the slot by the flight time itself; this is only the
				# fallback for a swarm renderer that is not up yet.
				_spawn_swarm_satellite(origin_planet, origin_planet.global_position,
					launch["id"], float(duration), reserved, -float(start_offset))
			elif structure != "":
				# The berth is reserved counting what is already there and what is still in
				# flight, so two carriers in the air do not aim at the same spot.  This launch is
				# already in active_launches, hence the -1.
				_spawn_structure_carrier(origin_planet, target_planet, structure, launch["id"],
					float(duration), maxi(0, _reserved_structure_slot(target_name, structure) - 1),
					-float(start_offset))
			else:
				_spawn_satellite(origin_planet, target_planet, arrival, launch["id"], float(duration),
					-float(start_offset))

## Best (lowest) launch cost & duration multipliers a planet's infrastructure
## grants (e.g. a Space Elevator).  Returns {"cost": float, "duration": float};
## {1.0, 1.0} when the planet has no launch-modifying building.
##
## Only a switched-on one counts.  Every standing copy did, so an elevator idled to save its
## upkeep went on cutting every launch's bill.  Per kind off the tally, not per structure.
func _planet_launch_mods(planet_name: String) -> Dictionary:
	var cost_mult: float = 1.0
	var dur_mult:  float = 1.0
	for b_name: String in _planet_tally(planet_name):
		var bdef: Dictionary = _bdef_cache.get(b_name, {})
		if not (bdef.has("launch_cost_mult") or bdef.has("launch_duration_mult")):
			continue
		if active_count(planet_name, b_name) <= 0:
			continue
		if bdef.has("launch_cost_mult"):
			cost_mult = minf(cost_mult, float(bdef["launch_cost_mult"]))
		if bdef.has("launch_duration_mult"):
			dur_mult = minf(dur_mult, float(bdef["launch_duration_mult"]))
	return {"cost": cost_mult, "duration": dur_mult}

## Per-planet Solar Satellite stock in GRAMS, so the LaunchPanel can size/gate a Solar
## Deployment's payload by the chosen origin.  Left as a float: a swarm-scale stockpile runs
## past 2^53 grams, where an int cast would start quietly rounding.
func _build_satellite_stock() -> Dictionary:
	var out: Dictionary = {}
	for p: String in _launch_origin_ids():
		out[p] = float((compound_inventory.get(_inv_key(p), {}) as Dictionary) \
			.get("SolarSatellite", 0.0))
	return out

## Every body the launch panel can pick as an origin, with the home worlds first, each once.
##
## The panels look a stock up by the origin's own id, and the launch itself spends from that
## body's stores through _planet_inv, so every pickable origin needs an entry read the same way.
## Keyed by the home worlds alone, a moon had none: Luna read zero rockets, settled or not, and
## the panel would never fly from it although Earth's stores, which are Luna's, were full.
func _launch_origin_ids() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for w: String in _home_worlds():
		seen[w] = true
		out.append(w)
	for e: Array in launch_endpoints():
		var id: String = str(e[1])
		if not seen.has(id):
			seen[id] = true
			out.append(id)
	return out

## What each of this civilisation's worlds is holding, so the launch panels can price a mission,
## refuse one the origin cannot cover, and offer a Supply Run's hold.
##
## EVERYTHING the world holds, not a whitelist.  This used to report only the launch COST keys —
## Rocket, the propellants, and the bill of materials of the structures a carrier mission flies —
## because pricing was all it was for.  Then the manifest pickers were pointed at the same map,
## and so a Supply Run could only ship the handful of goods that happen to appear in a launch
## bill: not steel, not food, not water, not a single thing a colony actually wants sent.  The
## executor was never the limit — it ships any compound by key and always could — so the fix is
## here, at the source both pickers read.
##
## The cost keys are still written explicitly, at zero when the world has none. A gate wants a
## definite number rather than a missing one, and `inv` only has a key once something has put
## some there.
##
## FLOATS, for the reason _build_satellite_stock gives: these are gram and joule figures, and
## int() saturates to INT64_MIN above 2^63.  Cast, a developed civilisation's energy reserve
## (past 9.2e18 J long before anything else) and a swarm-scale rocket stockpile both arrived at
## the panel as a huge NEGATIVE number, and the launch button refused missions the origin could
## pay for several times over.
func _build_launch_stock() -> Dictionary:
	var keys: Array = ["Rocket"]
	for f: Dictionary in MissionData.FUELS:
		keys.append(str(f["id"]))
	# The carriers that fly a finished structure to the Sun are paid for in that structure's own
	# bill of materials, so the panel needs those materials too in order to price and gate them.
	for m: Dictionary in MissionData.MISSION_TYPES:
		var sname: String = str(m.get("structure", ""))
		if sname == "":
			continue
		for res: String in (_find_building_def(sname).get("cost", {}) as Dictionary):
			if not keys.has(res):
				keys.append(res)
	var out: Dictionary = {}
	for p: String in _launch_origin_ids():
		# A moon's stores are its planet's (see _launch_origin_ids).
		var inv: Dictionary = compound_inventory.get(_inv_key(p), {})
		# Copied, not aliased: this goes to the UI, and handing a panel the live inventory makes
		# every picker a way to write to it.  The origins are the in-system bodies — a couple of
		# dozen, not the fifteen thousand worlds in compound_inventory — so the copy is small
		# enough to make on a UI refresh.
		var stock: Dictionary = {}
		for k: String in inv:
			stock[k] = float(inv[k])
		for k: String in keys:
			if not stock.has(k):
				stock[k] = 0.0
		# Energy is one civilisation-wide reserve rather than a thing each world holds, so every
		# origin reports the same figure — the same rule _get_stockpile() follows.  It is not
		# freight: see MissionData.HOLD_EXCLUDED, which is what keeps it out of the hold.
		stock["energy"] = float(ResearchTree.resources.get("energy", 0.0))
		out[p] = stock
	return out

## Map of { planet_name → {cost, duration} } for every planet whose buildings
## discount launches, so the LaunchPanel can adjust cost/time by chosen origin.
func _build_launch_mods_map() -> Dictionary:
	var out: Dictionary = {}
	for planet_name: String in planet_buildings:
		var mods: Dictionary = _planet_launch_mods(planet_name)
		if mods["cost"] < 1.0 or mods["duration"] < 1.0:
			out[planet_name] = mods
	return out

## Called by the sidebar when the Launches view is opened, so the panel reflects
## the current date, defaults its origin to the planet being viewed, and shows any
## launch-infrastructure discounts (e.g. a Space Elevator).
func refresh_launch_panel() -> void:
	launch_panel.set_game_date(Years.cal(year), month + 1, day + 1)
	launch_panel.set_current_planet(current_planet)
	launch_panel.set_launch_mods(_build_launch_mods_map())
	_push_colony_stock()
	launch_panel.refresh_fuels()
	launch_panel.set_orbital_state(_build_orbital_state())
	launch_panel.set_swarm_state(_build_satellite_stock(), swarm_panels(), _swarm_max(),
		swarm_room())
	launch_panel.set_launch_closures(launch_closures())
	launch_panel.set_launch_stock(_build_launch_stock())
	launch_panel.refresh_launches(_compute_launch_display_data())

## Called by the sidebar when the Automation view is opened, and on the UI pass while it stays
## open.  The one push in _ready comes before a new run or a save has filled any inventory, so
## without this the Supply Run hold picker there offered nothing.
func refresh_automation_panel() -> void:
	if sidebar == null or sidebar.automation_panel == null:
		return
	sidebar.automation_panel.set_body_kinds(body_kinds())
	sidebar.automation_panel.set_launch_stock(_build_launch_stock())
	sidebar.automation_panel.set_launch_closures(launch_closures(false))
	sidebar.automation_panel.set_build_closures(build_closures())

# ── Interstellar colonisation ─────────────────────────────────────────────────

## Distance (ly) to a named star, from the star-map catalogue.
## _star_pos / _star_distance_ly used to LINEAR-SCAN the whole catalogue on every call, and they
## are called from inside loops over alien systems and candidate targets — at ten thousand stars
## that made the yearly alien pass quadratic and cost whole frames.  They go through a name index.
##
## The index is two halves that change at different rates.  The STARS are StarMapPanel's own
## name index, which it rebuilds with the catalogue: Game used to keep a copy of its own, stars and
## clusters together, and rebuild all of it whenever either changed — and in fast mode a star forms
## every frame, so every frame paid for re-indexing six thousand stars and sixteen thousand
## clusters, ten milliseconds of it, to learn about the one newborn.  The CLUSTERS are indexed here
## and only when the streamed patch changes, which is when Sol crosses a tile border.
var _cluster_index: Dictionary = {}
## The cluster patch _cluster_index was built over.  Set to -1 to force a rebuild (a new seed, a
## load): the patch is regenerated lazily, so its version has not moved yet when the seed has.
var _cluster_index_patch: int = -1
## StarMapPanel's name → catalogue index and the catalogue it indexes, as of the last
## _ensure_star_index.  The dictionary is StarMapPanel's own, refilled in place; the list is
## replaced on every rebuild, which is why it is re-read each time.
var _star_names: Dictionary = {}
var _star_list: Array = []

## Bring the name index _star_lookup reads up to date with the catalogue and the cluster patch.
func _ensure_star_index() -> void:
	# The catalogue first: all_stars() is what rebuilds it, and its name index with it, when a star
	# has formed or Sol has moved.
	_star_list = StarMapPanel.all_stars()
	_star_names = StarMapPanel.name_index()
	# And the cluster patch: it streams as Sol moves, so a cluster in a newly loaded tile would
	# otherwise be missing from the index — and one in an evicted tile still in it.
	var pv: int = StarMapPanel.patch_version()
	if pv != _cluster_index_patch:
		_cluster_index.clear()
		# Clusters are colonisation targets too, and the mission machinery addresses everything
		# by name — so they are looked up beside the stars and _star_pos/_star_distance_ly just work.
		for c: Dictionary in StarMapPanel.star_clusters():
			_cluster_index[str(c["name"])] = c
		_cluster_index_patch = pv


## The record the index holds for a name, or null.  A cluster wins a name it shares with a star,
## as it did when both were in one dictionary and the clusters went in second.
func _indexed_record(star_name: String) -> Variant:
	var c: Variant = _cluster_index.get(star_name)
	if c != null:
		return c
	var i: int = int(_star_names.get(star_name, -1))
	if i >= 0 and i < _star_list.size():
		return _star_list[i]
	return null


func _star_lookup(star_name: String) -> Dictionary:
	_ensure_star_index()
	var rec: Variant = _indexed_record(star_name)
	if rec != null:
		return rec
	# The home field and its newborns, wherever Sol has got to.  all_stars() keeps only the part
	# of the field within range of where Sol is NOW, so once a Shkadov drift had carried Sol away
	# a colony at one of those stars dropped out of the index above and read as sitting at the
	# origin: no distance, trades answered at once, no allegiance drift, and the swarm
	# replicating from the Sun's old place.  The full list holds every one of them for good.
	var full: Array = StarMapPanel.all_stars_full()
	if not is_same(full, _full_index_of):
		_full_index_of = full
		_full_index.clear()
		for s: Dictionary in full:
			_full_index[str(s["name"])] = s
	if _full_index.has(star_name):
		return _full_index[star_name]
	# A star the chunk generator made is not in the index — it is derived on demand from its own
	# name, so a colony or a message can name one wherever it is.
	var chunk: Dictionary = StarChunks.star_by_name(star_name, galaxy_seed, float(year))
	if not chunk.is_empty():
		return chunk
	return _evicted_cluster(star_name)


## Name index over StarMapPanel.all_stars_full(), and the list it was built from.  That list is
## replaced, never edited, whenever a star forms or the run changes, so the identity test is
## the whole staleness check.
var _full_index: Dictionary = {}
var _full_index_of: Array = []
## Clusters from tiles the streamed patch has since dropped, by tile, for the galaxy seed below.
var _far_cluster_tiles: Dictionary = {}
var _far_cluster_seed: int = 0
var _far_cluster_count: int = 0

## A cluster in a tile the patch no longer holds, found by its name.
##
## The patch follows Sol, so a long drift evicts the tiles behind it — with the probes still
## flying to their clusters and the footholds already in them.  Unresolved, such a cluster read
## as nothing at the origin, and a probe landing in it was founded as a star colony there.  The
## name carries its tile, and a tile regenerates identically, so it is generated once and kept.
func _evicted_cluster(star_name: String) -> Dictionary:
	if not star_name.begins_with("Cluster "):
		return {}
	var colon: int = star_name.find(":")
	var dash: int = star_name.rfind("-")
	if colon < 0 or dash <= colon + 1:
		return {}
	var t := Vector2i(star_name.substr(8, colon - 8).to_int(),
		star_name.substr(colon + 1, dash - colon - 1).to_int())
	# Keyed on the density as well as the seed: a load can change either, and a tile generated at
	# the other density is a different list of clusters under the same names.
	if _far_cluster_seed != galaxy_seed or _far_cluster_count != StarMapPanel.cluster_count():
		_far_cluster_tiles.clear()
		_far_cluster_seed = galaxy_seed
		_far_cluster_count = StarMapPanel.cluster_count()
	if not _far_cluster_tiles.has(t):
		_far_cluster_tiles[t] = StarMapPanel.tile_clusters(t)
	for c: Dictionary in (_far_cluster_tiles[t] as Array):
		if str(c["name"]) == star_name:
			return c
	return {}

## Distance from Sol to a star, in light-years — measured from where Sol IS, not where it began.
## Every flight, message and trade round-trip is priced through here, so a solar system under
## thrust really does close on what it is aimed at.
func _star_distance_ly(star_name: String) -> float:
	var entry: Dictionary = _star_lookup(star_name)
	if entry.has("pos"):
		return ((entry["pos"] as Vector3) - SolarSystem.sol_position()).length()
	return float(entry.get("dist", 0.0))

## Launch an interstellar colony ship from Sol to a star with a chosen max speed β and
## max acceleration.  The real relativistic energy (accel + coast + decel for the ship's
## mass over the distance) is computed by StarMapPanel.plan_flight and gated on reserves.
func _on_colonize_requested(star_name: String, gamma_max: float, accel: float) -> void:
	if star_name == "" or _col_star_set.has(star_name):
		return
	if _star_known_occupied(star_name):
		_announce("Target already inhabited",
			"%s holds a civilisation. Colony launch not authorised: target system is inhabited." % star_name,
			"occupied_colonize_%s" % star_name)
		return
	if not ResearchTree.is_unlocked("relativistic_navigation"):
		return   # interstellar flight is gated on Relativistic Navigation research
	for m in interstellar_missions:
		if str(m.get("target", "")) == star_name:
			return   # already en route
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var plan: Dictionary = StarMapPanel.plan_flight(dist, gamma_max, accel)
	# The founders are the payload: ten million people weigh more than a hundred thousand, as
	# the in-system colony ship already charges (StockData.mass_mult_of).
	var cost: float = float(plan["energy"]) * StockData.mass_mult_of(colony_stock)
	if ResearchTree.resources.get("energy", 0.0) < cost:
		return
	ResearchTree.resources["energy"] = maxf(0.0,
		float(ResearchTree.resources.get("energy", 0.0)) - cost)
	var years: float = float(plan["years"])
	var peak_beta: float = float(plan["peak_beta"])
	var peak_gamma: float = float(plan["peak_gamma"])
	interstellar_missions.append({
		"target":     star_name,
		"start_year": float(year),
		"end_year":   float(year) + years,
		"speed_c":    peak_beta,
		"gamma":      peak_gamma,
		# Decided here and carried, not decided on arrival: see _flight_survives.
		"lost":       not _flight_survives(dist, peak_gamma, star_name, year, "colony"),
		"accel_time_frac": float(plan.get("accel_time_frac", 0.5)),
		"accel_dist_frac": float(plan.get("accel_dist_frac", 0.5)),
		# Who is aboard is settled at launch, like the fate above; see the arrival.
		"stock":      StockData.normalise(colony_stock),
	})
	# Describe the cruise speed as %c while meaningful, otherwise as a Lorentz factor.
	var speed_desc: String = ("%d%% c" % int(round(peak_beta * 100.0))) if peak_gamma < 100.0 \
		else ("γ %s" % Units.format_si(peak_gamma, ""))
	_announce("Interstellar Launch",
		"A colony ship departs Sol for %s, cruising at %s. Estimated arrival: year %s (%s transit)." % [
			star_name, speed_desc, year_text(Years.held(round(float(year) + years))),
			Units.format_si(years, "yr")],
		"interstellar_launch_%s_%s" % [star_name, year])
	refresh_star_map()

## Complete any colony ships whose arrival year has passed → the star is colonised.
func _check_interstellar_arrivals() -> void:
	if interstellar_missions.is_empty():
		# An empty sky is precisely when a stalled lineage most needs its next chance, so the
		# queue and the resume pass both happen before this returns rather than after it.
		# Working the queue only on the way out of the arrival loop meant that a swarm with
		# nothing currently in flight never sent anything again — it had no arrival to trigger
		# the launch, and no launch to produce the next arrival.  Dead stop, permanently.
		_vn_wake_near_freed()
		_vn_work_queue()
		_vn_resume()
		return
	var still: Array = []
	var newly_vn: Array = []   # von Neumann probes that just colonised — they replicate onward
	for m in interstellar_missions:
		if float(year) >= float(m.get("end_year", INF)):
			var target: String = str(m.get("target", ""))
			# Lost in transit. Nothing arrives, nothing is founded, and the lineage does not go
			# on — a probe that never landed builds nothing.
			#
			# The report is only for a craft the PLAYER sent. An autonomous swarm launches
			# thousands of these and losing a third of them is its ordinary condition; a line
			# per loss would bury the timeline, for the same reason the swarm's own arrivals are
			# already silent. What the player sees of the frontier is where it got to.
			if bool(m.get("lost", false)):
				if not bool(m.get("vn", false)) or str(m.get("origin", "")) == "":
					_announce_flight_lost(target, bool(m.get("vn", false)))
				continue
			if target != "" and not _col_star_set.has(target):
				# A civilisation the chunk generator put here is registered before anything asks
				# whether the system is lived in — see _settle_generated_civ.
				_settle_generated_civ(_star_lookup(target))
				_reveal_alignment(target)   # first contact: the system's alignment is now known
				var tpos: Vector3 = _star_pos(target)
				var vn: bool = bool(m.get("vn", false))
				var vmission: String = str(m.get("mission", "colonize"))
				var vdoctrine: String = str(m.get("doctrine", contact_doctrine))
				if vn:
					_vn_orders[target] = {"mission": vmission, "doctrine": vdoctrine}

				# A probe sent to LOOK or to LISTEN does its work whether or not anyone lives
				# there — in fact that is precisely when it is worth having sent.
				if vn and vmission == "recon":
					_infra_probed[target] = true
					if _star_occupied(target):
						_note_detected(target, "Survey probe arrived at %s (%.1f ly)." % [
							target, _star_distance_ly(target)])
						_reveal_alignment(target)
					_announce("Survey complete — %s" % target,
						"The probe resolves %s and passes the report home, then builds copies that leave for the next unsurveyed stars." % target,
						"vn_recon_%s_%s" % [target, year])
					newly_vn.append(target)
					continue
				if vn and vmission == "comms":
					comm_relays[target] = true
					_infra_probed[target] = true
					_announce("Relay online — %s" % target,
						"A communication relay begins operating at %s. The network now listens from somewhere that is not here." % target,
						"vn_relay_%s_%s" % [target, year])
					newly_vn.append(target)
					continue

				# A cluster is not a system, and it is not taken in one go either.  One probe
				# landing is the whole requirement: it puts a foothold on a single star and the
				# cluster settles itself from there, at CLUSTER_SATURATE_RATE, over the next
				# quarter of a million years.  Sending more probes to the same cluster achieves
				# nothing — it is already doing the only thing it needs to.
				if _is_cluster(target):
					var seeded: bool = cluster_colonized.has(target)
					if not seeded:
						cluster_colonized[target] = 0.0
					_region_colonize(tpos)     # its stars also feed the statistical galaxy
					var craft: String = "probe" if vn else "colony ship"
					if seeded:
						_announce("Arrival — %s" % target,
							"Another %s reaches %s, which is already settling itself. Nothing here needed a second landing." % [craft, target],
							"cluster_extra_%s_%s" % [target, year])
					else:
						_announce("Foothold in %s" % target,
							"A %s has landed in %s. The cluster is settled from that one foothold from here on, spreading star to star on its own." % [craft, target],
							"cluster_%s" % target)
					# Only a probe builds the next generation.  A crewed ship settles; it does not
					# start a self-replicating lineage in the cluster it lands in.
					if vn:
						newly_vn.append(target)
					continue

				# A COLONISING expedition arrives and finds the system already lived in.  Nothing
				# is settled: what it achieves is first contact, which is why sending recon ahead
				# of a colony fleet is worth the wait.
				if _star_occupied(target):
					# Not every first contact is this one: the achievement is for meeting somebody
					# who is not already hostile to us, and the attitude is read from the catalogue
					# rather than from a local — _reveal_alignment below is what makes it KNOWN,
					# but the fact itself is already there.
					if not _hostile_to_us(target):
						grant_achievement("mostly_harmless")
					_announce("First contact at %s" % target,
						"The expedition arrives to find %s already inhabited. No colony is founded; the system's civilisation is now known to us." % target,
						"occupied_arrival_%s" % target)
					continue
				# Only distance decides whether an arrival becomes a world of its own.  Inside the
				# detailed radius it does, every time; beyond it the galaxy is modelled in
				# aggregate and the arrival folds into its region.  The radius is about where Sol
				# IS, not where it began.
				if tpos.distance_to(SolarSystem.sol_position()) > DETAILED_RADIUS_LY:
					# Far colony — folded into the statistical region; no individual world, and no
					# individual replication (the region spreads statistically from here on).
					# Silent for the swarm — its per-region events would flood the timeline, and
					# progress is summarised by _vn_check_milestone instead.  A crewed ship the
					# player sent is one landing, and is told like any other.
					_region_colonize(tpos)
					if not vn:
						_announce("Interstellar Colony",
							"A self-sustaining human colony is established around %s, far enough out that it is counted with its region of the galaxy." % target,
							"interstellar_arrival_%s_%s" % [target, year])
				else:
					_colonize_star(target)
					_colony_year[target] = year   # start its infrastructure clock
					# A von Neumann probe carries the stock of the lineage that launched it —
					# that is what makes it von Neumann, and it is why the swarm's genetic
					# geography follows the shape of the expansion instead of a menu.  The
					# origin of a probe launched from Sol is "", which reads as Earth's stock.
					var vn_origin: String = str(m.get("origin", ""))
					var from_world: String = vn_origin if vn_origin != "" else HOME_WORLD
					var st: Dictionary
					# A crewed ship's founders were chosen when it left, and are what it carries;
					# a standing order changed during the flight is for the next ship.  A probe,
					# and a ship from a save written before launches recorded them, take the
					# order as it stands.
					var order: Variant = m.get("stock")
					if order is Dictionary:
						var o: Dictionary = StockData.normalise(order)
						st = StockData.found(str(o["founders"]), o["traits"] as Array,
							stock_of(from_world))
						_world_stock[target] = st
					elif vn:
						st = _vn_founding_stock(from_world)
						_world_stock[target] = st
					else:
						st = _settle_stock(target, from_world)
					world_pop[target] = maxf(float(world_pop.get(target, 0.0)),
						StockData.pop_of(st))
					if not vn:
						_announce("Interstellar Colony",
							"A self-sustaining human colony is established around %s. Inhabited star systems: %d." % [
								target, colonized_stars.size() + 1],
							"interstellar_arrival_%s_%s" % [target, year])
					else:
						newly_vn.append(target)
		else:
			still.append(m)
	interstellar_missions = still
	for t in newly_vn:
		# Orders are copied along with the machine — that is what makes it von Neumann.
		_vn_seeds[str(t)] = true
		_vn_pending.append(str(t))
	# Everything already out there tries again, whether or not anything arrived this year.
	_vn_wake_near_freed()
	_vn_work_queue()
	_vn_resume()
	_vn_check_milestone()
	_star_map_changed()

## Existing lineages keep trying.  An arrival used to be a probe's ONE chance to send the next
## generation: if the in-flight cap happened to be full at that instant, or the energy pool was
## short, or every reachable star was already taken, that branch of the swarm was finished for
## good — and a frontier could stall permanently on a moment's bad luck.  The whole point of a
## von Neumann machine is that it does not stop, so every lineage is revisited and launches again
## as soon as there is room: the expansion resumes on its own after a lull instead of needing a
## fresh probe from home.
##
## Round-robin over a handful of lineages a year, because _nearest_uncolonised walks the
## catalogue.  Hundreds of colonies all searching every tick would cost more than the rest of the
## simulation put together, and the frontier is not in a hurry — it has until heat death.
## Send the next generation from every lineage waiting to, up to this year's work budget.
##
## The en-route set is built ONCE here and threaded through the launches, rather than each launch
## rescanning the mission list for itself.  With the population cap gone there can be tens of
## thousands of probes in flight, and a per-launch scan of them made the whole thing quadratic.
func _vn_work_queue() -> void:
	if _vn_head >= _vn_pending.size() or not _vn_unlocked():
		return
	var enroute: Dictionary = _enroute_targets()
	var done: int = 0
	var deadline: int = Time.get_ticks_usec() + int(VN_LAUNCH_MS * 1000.0)
	# Walked with a cursor, not pop_front(): an Array's pop_front shifts every element behind it,
	# and this queue is meant to reach tens of thousands of lineages.  The consumed head is
	# dropped in one slice when it has grown worth dropping.
	while _vn_head < _vn_pending.size() \
			and (done < VN_LAUNCH_MIN or Time.get_ticks_usec() < deadline):
		var from_star: String = _vn_pending[_vn_head]
		_vn_head += 1
		# Queued while it was a lineage, and no longer is: destroyed or seceded since (see
		# _end_vn_lineage), or retired by an earlier entry of its own in this same queue.
		if not _vn_seeds.has(from_star):
			continue
		if _vn_replicate(from_star, _vn_orders_for(from_star), enroute) == 0:
			# No STAR within reach that is not already ours: the lineage sleeps, so the interior
			# of a settled bubble is not re-searched forever.  It may well have just sent a
			# probe to a cluster on its way out — see _vn_replicate for why that does not keep
			# it awake.
			#
			# It used to be justified as permanent, on the grounds that colonisation never
			# reverses.  OCCUPATION does: a system cleared by our own missiles or berserkers
			# becomes colonisable again, and by then every colony near it had long since been
			# retired — so the only lineages still awake to take it were on the far frontier,
			# which is exactly what it looked like.  _vn_wake_near_freed puts the nearest one
			# back to work instead.
			_vn_seeds.erase(from_star)
		done += 1
	if _vn_head > 4096 or _vn_head >= _vn_pending.size():
		_vn_pending = _vn_pending.slice(_vn_head)
		_vn_head = 0


## A star's probe works stop being ours: the colony hosting them was destroyed or declared for
## itself.  Without this the lineage stayed in the swarm and went on building probes for us from
## a star that no longer answers to us, or no longer exists.  Anything of it still in _vn_pending
## is skipped by _vn_work_queue, which runs only what is still a seed.
func _end_vn_lineage(star: String) -> void:
	_vn_seeds.erase(star)
	_vn_orders.erase(star)


## Match a freed system to the colony best placed to take it, and wake that colony.
##
## Star-driven rather than colony-driven, which is affordable precisely because it is rare: a
## handful of systems are cleared in a century, against thousands of colonies that would each
## have to be asked otherwise.
func _vn_wake_near_freed() -> void:
	if _vn_freed.is_empty() or not _vn_unlocked():
		return
	var enroute: Variant = null
	for _i in range(VN_WAKE_PER_TICK):
		if _vn_freed.is_empty():
			return
		var star: String = _vn_freed.pop_back()
		if _col_star_set.has(star) or _star_occupied(star):
			continue                      # taken or re-occupied while it waited
		var pos: Vector3 = _star_pos(star)
		var best: String = ""
		var best_d: float = INF
		for cs in colonized_stars:
			var d: float = _star_pos(str(cs)).distance_squared_to(pos)
			if d < best_d:
				best_d = d
				best = str(cs)
		if best == "":
			continue
		# Sent straight there, not merely queued.  Queueing it only put the right colony at the
		# back of a line thousands long, and a frontier lineage reached the system first anyway —
		# in testing the nearest colony sat 10.9 ly away, awake, while one 189 ly out took it.
		# A freed system already knows which colony should have it, so this is the one place the
		# swarm matches star to colony rather than the other way round.
		if enroute == null:
			enroute = _enroute_targets()
		_vn_launch(star, _star_pos(best), _vn_orders_for(best), best, enroute)
		# And it is awake again, so it keeps expanding on its own from here.
		_vn_seeds[best] = true
		_vn_pending.append(best)


## Targets already being flown to, as a set.  O(missions) once, instead of per launch.
func _enroute_targets() -> Dictionary:
	var out: Dictionary = {}
	for m in interstellar_missions:
		out[str(m.get("target", ""))] = true
	return out


func _vn_resume() -> void:
	if _vn_seeds.is_empty() or not _vn_unlocked():
		return
	# Every few decades is often enough: a lineage whose neighbourhood was full last time is not
	# helped by being asked again immediately, and the queue is what actually paces the swarm now.
	if float(year) - _vn_resume_year < VN_RESUME_INTERVAL:
		return
	_vn_resume_year = float(year)
	# Put a few established lineages back in the queue.  This is the anti-stall net, not the
	# growth mechanism: growth comes from arrivals, which queue themselves.
	var seeds: Array = _vn_seeds.keys()
	for _i in range(mini(VN_RESUME_PER_YEAR, seeds.size())):
		_vn_resume_idx = (_vn_resume_idx + 1) % seeds.size()
		_vn_pending.append(str(seeds[_vn_resume_idx]))

## Announce only when the grand total of settled systems + colonised regions crosses a milestone —
## keeps the autonomous swarm's progress on the timeline without an entry per colony.
func _vn_check_milestone() -> void:
	var settled: int = colonized_stars.size() + _regions.size()
	while _vn_milestone_idx < VN_MILESTONES.size() and settled >= int(VN_MILESTONES[_vn_milestone_idx]):
		var m: int = int(VN_MILESTONES[_vn_milestone_idx])
		_vn_milestone_idx += 1
		_announce("Colonisation milestone",
			"Human colonisation now spans %d star systems and galactic regions." % settled,
			"vn_milestone_%d" % m)

## Number of von Neumann probes currently in flight.  A READOUT — nothing gates on it any more.
func _vn_inflight() -> int:
	var n: int = 0
	for m in interstellar_missions:
		if bool((m as Dictionary).get("vn", false)):
			n += 1
	return n

## Whether autonomous colonisation is possible at all (both techs researched).
func _vn_unlocked() -> bool:
	return ResearchTree.is_unlocked("relativistic_navigation") \
		and ResearchTree.is_unlocked("self_replicating_industry")

## Launch a von Neumann probe from `from_pos` (ly, Sol-relative) to `target_star`, if it isn't
## already colonised/en-route, the in-flight cap allows it, and the energy is affordable.
## Returns true on launch.  The energy cost is a light fraction of a colony ship's — expansion is
## still throttled by the shared energy pool, so a broke civilisation stops spreading.
## `enroute` is the set of targets already being flown to; the caller owns it and this adds to
## it, so a batch of launches never sends two probes to the same star and never has to rescan
## the mission list to find that out.
func _vn_launch(target_star: String, from_pos: Vector3, orders: Dictionary = {},
		from_star: String = "", enroute: Dictionary = {}) -> bool:
	if not _vn_unlocked() or target_star == "" or _col_star_set.has(target_star):
		return false
	if enroute.has(target_star):
		return false   # already en route
	var dist: float = maxf(from_pos.distance_to(_star_pos(target_star)), 0.01)
	var plan: Dictionary = StarMapPanel.plan_flight(dist, VN_GAMMA, VN_ACCEL)
	var mission: String = str(orders.get("mission", "colonize"))
	var cost: float = float(plan["energy"]) * DoctrineData.mission_mass_frac(mission)
	# ── Who pays ──────────────────────────────────────────────────────────────
	#
	# A probe built at a colony is built with that colony's star, not with the home grid. This
	# charged ResearchTree.resources["energy"] whoever launched — so a probe assembled four
	# hundred light-years out, by a colony that may already have declared for itself, was paid
	# for out of Sol's reserve in the same instant it left. The code one line down already knew
	# better: it records `from_star` precisely because "a replicated probe leaves the colony
	# that built it, which is halfway across the map from Sol".
	#
	# Nothing is charged to a colony in its place, and that is deliberate rather than unfinished.
	# A colony's economy is already an abstraction over its age (_colony_infra_at), its stores
	# are what the trade system draws on, and inventing an energy ledger per colony would be
	# fifteen thousand new entries to model something no mechanic reads.
	#
	# MEASURED, because the honest size of this matters: a probe costs 16.2 MJ against a
	# starting STORAGE CAP of 301 TJ — eighteen million probes — and von Neumann probes need
	# deep research before any of this is reachable. The charge was never a brake on the swarm;
	# what paces replication is _vn_work_queue's round-robin and time budget. So this is a
	# correctness fix, not a rebalance, and the swarm will expand exactly as it did.
	if from_star == "":
		if float(ResearchTree.resources.get("energy", 0.0)) < cost:
			return false
		ResearchTree.resources["energy"] = maxf(0.0,
			float(ResearchTree.resources.get("energy", 0.0)) - cost)
	grant_achievement("we_are_bob")
	enroute[target_star] = true
	interstellar_missions.append({
		"target": target_star, "vn": true,
		"lost": not _flight_survives(dist, VN_GAMMA, target_star, year, "vn"),
		# Where it actually departed from.  A replicated probe leaves the colony that built it,
		# which is halfway across the map from Sol — without this the star map drew every
		# generation of the swarm as if it had come from home.
		"origin": from_star,
		# And WHERE that is.  The map can place only the stars it resolves around Sol and the
		# clusters in its patch; a frontier colony is neither, so it fell back to drawing the
		# probe out of the Sun.  Three numbers rather than a Vector3, which a save keeps as text.
		"origin_pos": [from_pos.x, from_pos.y, from_pos.z] if from_star != "" else [],
		"mission": mission, "doctrine": str(orders.get("doctrine", contact_doctrine)),
		"start_year": float(year), "end_year": float(year) + float(plan["years"]),
		"speed_c": float(plan["peak_beta"]), "gamma": float(plan["peak_gamma"]),
		"accel_time_frac": float(plan.get("accel_time_frac", 0.5)),
		"accel_dist_frac": float(plan.get("accel_dist_frac", 0.5)),
	})
	return true

## A colony founded by a probe sends the next generation to the nearest uncolonised stars it can
## resolve (no tight distance cap — the galaxy is sparse, so a probe hops as far as it must).
##
## Returns how many probes went TO A STAR; zero is what retires the lineage.  Cluster probes are
## deliberately not counted, and they are the reason this is a star count rather than a probe
## count: the streamed patch always has an uncolonised cluster somewhere, so a lineage that
## counted them could never be enclosed and the inside of a settled bubble would be searched
## again for the rest of the run.
##
## A lineage with nothing but a cluster left still SENDS to it, and then sleeps.  Both halves of
## that are right — there is nothing else out there for it to do, and the probe that lands
## founds a lineage of its own, out where the frontier now is.
func _vn_replicate(from_star: String, orders: Dictionary = {}, enroute: Dictionary = {}) -> int:
	var mission: String = str(orders.get("mission", "colonize"))
	var origin: Vector3 = _star_pos(from_star)
	# A surveyor or a relay may target an inhabited system; only a coloniser may not.
	var claims: bool = DoctrineData.mission_claims(mission)
	var set_: Dictionary = enroute if not enroute.is_empty() else _enroute_targets()
	# A mission that claims nothing has nothing to do where its work is already done: a surveyor
	# at a surveyed star, a relay where one stands.  Without this both kinds bounced between the
	# stars they had already covered for ever, posting a card on every arrival, and never ran
	# out of targets to retire on.
	var done_at: Dictionary = {}
	if mission == "recon":
		done_at = _infra_probed
	elif mission == "comms":
		done_at = comm_relays
	var to_stars: int = 0
	for tgt in _nearest_uncolonised(origin, VN_REPLICATE_COUNT, vn_hop_limit_ly, not claims, set_,
			done_at):
		var nm: String = str(tgt)
		if _vn_launch(nm, origin, orders, from_star, set_) and not is_cluster(nm):
			to_stars += 1
	return to_stars

## The orders a lineage at `star` is operating under, defaulting to colonisation for probes
## launched before orders existed (older saves).
func _vn_orders_for(star: String) -> Dictionary:
	return _vn_orders.get(star, {"mission": "colonize", "doctrine": contact_doctrine})

## The nearest uncolonised, not-en-route stars within `max_ly` of `origin` (up to `max_n`), with
## any slots they leave empty filled by the nearest unclaimed clusters — which are not subject to
## `max_ly`.  Stars come first in the result; a caller that needs to know whether there was a
## star at all can ask `is_cluster()` of what comes back.  Anything in `done_at` is skipped too
## (see _vn_replicate).
func _nearest_uncolonised(origin: Vector3, max_n: int, max_ly: float,
		allow_inhabited: bool = false, enroute_in: Dictionary = {},
		done_at: Dictionary = {}) -> Array:
	# Only a couple of names are ever wanted, so candidates are kept in a short sorted buffer
	# rather than collected and sorted wholesale — a sort of six thousand entries to read the
	# front two off it was most of the cost of this function, and it runs on every probe arrival
	# and every resume pass.  `taken` is the same idea one level down: colonized_stars is an
	# Array, and probing it per star was two hundred comparisons apiece.
	var cand: Array = []   # [dist, name], nearest first, at most max_n long
	# The caller's set when it has one — with thousands of probes aloft, rebuilding this per
	# call was most of the cost of picking a target.
	var enroute: Dictionary = enroute_in if not enroute_in.is_empty() else _enroute_targets()
	# _col_star_set is the same thing, already maintained by _colonize_star / _uncolonize_star.
	# Rebuilding it here cost one dictionary insert per colonised star PER CALL, which at
	# sixteen thousand colonies and sixteen searches a year was a quarter of a million inserts
	# a tick — most of the swarm's whole running cost.
	var taken: Dictionary = _col_star_set
	# What the swarm can see from WHERE IT IS, not only what the player can resolve from home.
	#
	# This used to search StarMapPanel.all_stars() alone, which is the sky as resolved from Sol —
	# bounded by the telescopes and trimmed to the nearest MAX_RESOLVED to Sol.  A colony four
	# hundred light-years out could therefore only send probes to stars visible from Earth, so
	# the swarm filled in the bubble around home and stopped at its edge instead of propagating
	# outward: in testing the frontier sat at 434 ly (against a 467 ly observation range) for
	# fourteen thousand years while it ground through all six thousand resolved stars.
	#
	# The catalogue and the home field still come from all_stars(); the neighbourhood around the
	# colony is generated on demand, skipping the home cell, which the field already owns — the
	# two must never both populate the same volume.
	# The colony's OWN neighbourhood first, generated around where it actually is.  Their names
	# are remembered so the Sol-resolved pass below does not weigh the same star twice — a short
	# dict of the few hundred stars within VN_SURVEY_LY, not a copy of the whole sky.
	# Squared distances throughout the reject, so the common case costs no square root.  `worst`
	# is the buffer's last entry once it is full: max_n is two, so after the first two stars
	# almost everything considered stops on this one comparison.  Keeping that test INLINE
	# matters — routing thousands of stars a call through a helper costs more in GDScript call
	# overhead than the test it is wrapping.
	var max_ly2: float = max_ly * max_ly if max_ly < INF else INF
	var worst: float = INF
	var local: Dictionary = {}
	# Inside the home cell there is nothing for the generator to add: that volume belongs to the
	# procedural field, which all_stars() already carries, so every star the survey produced was
	# tested against in_sol_cell and thrown away — a thousand rejections to learn what one test
	# on the colony's own position says.
	var survey: Array = [] if StarMapPanel.in_sol_cell(origin, origin.length()) \
		else StarChunks.stars_near(origin, VN_SURVEY_LY, galaxy_seed, float(year))
	for s: Dictionary in survey:
		var lp: Vector3 = s["pos"]
		# Near the boundary the survey still reaches into the home cell; those stars are the
		# field's, and the two must never both fill one volume.
		if StarMapPanel.in_sol_cell(lp, lp.length()):
			continue
		local[str(s["name"])] = true
		var d2: float = origin.distance_squared_to(lp)
		if d2 > max_ly2 or d2 <= 0.0001 or d2 >= worst:
			continue
		if _consider_target(cand, s, lp, sqrt(d2), max_n, taken, enroute, allow_inhabited,
				done_at) and cand.size() >= max_n:
			worst = float((cand[max_n - 1] as Array)[0]) * float((cand[max_n - 1] as Array)[0])
	# The real catalogue's stars beyond the home cluster.  They load into the sky resolved from
	# Sol only once Sol resolves stars around them (StarMapPanel.all_stars), but they are among
	# the stars a probe resolves where IT is: one surveying beside Deneb finds Deneb.  Weighed
	# within the survey's own reach, like everything the survey generated, and marked in `local`
	# so the pass below does not weigh one twice once Sol has resolved it too.
	var survey2: float = VN_SURVEY_LY * VN_SURVEY_LY
	for s: Dictionary in StarMapPanel.catalogue_beyond_home():
		var cp: Vector3 = s["pos"]
		var cd2: float = origin.distance_squared_to(cp)
		if cd2 > survey2:
			continue
		local[str(s["name"])] = true
		if cd2 > max_ly2 or cd2 <= 0.0001 or cd2 >= worst:
			continue
		if _consider_target(cand, s, cp, sqrt(cd2), max_n, taken, enroute, allow_inhabited,
				done_at) and cand.size() >= max_n:
			worst = float((cand[max_n - 1] as Array)[0]) * float((cand[max_n - 1] as Array)[0])
	# Then the sky as resolved from Sol: the real catalogue and the home field.
	#
	# All but a few of the stars in that list lie within _star_grid_reach of the point the index
	# was built about, so the closest any of them could possibly be to this colony is (its
	# distance to that point - that reach).  Once the local survey above has found something
	# nearer than that, the whole list is out of contention and six thousand distance tests can
	# be skipped outright — which is most of a frontier colony's life, since it spends it far
	# from home.
	#
	# The few are real catalogue stars past the telescopes' reach — the home cluster's are never
	# range-filtered — and are weighed one by one here instead.  A bound that took every star to
	# be within the telescopes' range of Sol never weighed a far one from a colony beside it; one
	# stretched to cover the furthest sent most of the swarm through the grid for nothing.
	# Marked in `local` so the grid does not weigh them twice.
	var all_: Array = StarMapPanel.all_stars()
	_rebuild_star_grid(all_)
	for fi: int in _star_grid_far:
		var fs: Dictionary = all_[fi]
		var fnm: String = str(fs["name"])
		if local.has(fnm):
			continue
		local[fnm] = true
		var fp: Vector3 = fs["pos"]
		var fd2: float = origin.distance_squared_to(fp)
		if fd2 > max_ly2 or fd2 <= 0.0001 or fd2 >= worst:
			continue
		if _consider_target(cand, fs, fp, sqrt(fd2), max_n, taken, enroute, allow_inhabited,
				done_at) and cand.size() >= max_n:
			worst = float((cand[max_n - 1] as Array)[0]) * float((cand[max_n - 1] as Array)[0])
	var nearest_possible: float = maxf(0.0,
		origin.distance_to(_star_grid_ref) - _star_grid_reach)
	if worst == INF or nearest_possible * nearest_possible < worst:
		# Walked through a spatial index rather than end to end.  A colony NEAR Sol cannot use
		# the cheap distance rejection above — the whole resolved list is plausibly close to it —
		# so every replication was scanning all six thousand entries, which at tens of
		# replications a year is a third of a second per tick.  The grid visits only the cells
		# that could hold something nearer than what is already held.
		var home: Vector3i = _grid_cell(origin)
		for ring in range(STAR_GRID_MAX_RING):
			# Once the buffer is full, a ring whose nearest possible point is further than the
			# worst candidate cannot improve on it, and nor can any ring beyond it.
			if cand.size() >= max_n:
				var ring_min: float = float(ring - 1) * STAR_GRID_LY
				if ring_min > 0.0 and ring_min * ring_min >= worst:
					break
			var found_any: bool = false
			for cell: Vector3i in _grid_shell(home, ring):
				for idx: int in (_star_grid.get(cell, []) as Array):
					found_any = true
					var s: Dictionary = all_[idx]
					var sp: Vector3 = s["pos"]
					var sd2: float = origin.distance_squared_to(sp)
					if sd2 > max_ly2 or sd2 <= 0.0001 or sd2 >= worst:
						continue
					if local.has(str(s["name"])):
						continue
					if _consider_target(cand, s, sp, sqrt(sd2), max_n, taken,
							enroute, allow_inhabited, done_at) and cand.size() >= max_n:
						worst = float((cand[max_n - 1] as Array)[0]) \
							* float((cand[max_n - 1] as Array)[0])
			# Nothing anywhere in this shell and nothing held yet: the list is sparse here, so
			# keep widening rather than giving up at the first empty ring.
			if not found_any and cand.size() >= max_n:
				break
	# Clusters are colonisation targets too — a whole cluster is what a probe reaches once it is
	# past the range where individual stars can be resolved.  One that has already had a probe is
	# NOT a candidate, however little of it is settled so far: it is filling itself, and a second
	# landing would add nothing (see cluster_colonized).
	#
	# They fill the slots the STARS LEFT OVER; they do not compete for them.  Mixed in by
	# distance, a cluster three hundred light-years off displaced a star four hundred — and
	# since the shell became a streamed patch there are eight thousand of them where there were
	# six hundred, so every lineage anywhere always had one within reach.  No lineage could ever
	# be enclosed, and the retirement that stops the interior of a settled bubble being
	# re-searched for the rest of the run had quietly become unreachable code.
	#
	# Filling the remainder is also what the paragraph above always claimed was happening: a
	# cluster is where a swarm goes when there is no resolvable star left to take.  And it makes
	# "no star within reach" answerable from what this returns, which is what decides whether a
	# lineage retires — see _vn_replicate.
	# The guard is worth having for its own sake as well: an interior lineage fills its buffer
	# from the stars around it and never touches this loop, which is eight thousand distances it
	# used to pay on every replication.
	var room: int = max_n - cand.size()
	if room > 0:
		# Their own buffer, so a near cluster cannot evict a star already held.
		var cl_cand: Array = []
		for c: Dictionary in StarMapPanel.star_clusters():
			var cnm: String = str(c["name"])
			# The home cluster is a Voronoi seed on Sol, not a destination — it is where the
			# probes are launched FROM.
			if bool(c.get("is_home", false)):
				continue
			if enroute.has(cnm) or cluster_colonized.has(cnm) or done_at.has(cnm):
				continue
			# And a cluster inside the front's territory is as closed as a star in it.  Clusters
			# are where the swarm goes once no star is resolvable, so without this the front
			# would deny the near volume and the swarm would hop straight over it.
			if front_denies_pos(c["pos"] as Vector3):
				continue
			# Deliberately NOT subject to max_ly.  A cluster is the destination a swarm reaches
			# when there are no individual stars left within a sensible hop; refusing it for
			# being far would leave a lineage on the edge of the resolved sky with nowhere to go
			# at all.
			var cd: float = origin.distance_to(c["pos"] as Vector3)
			if cd > 0.01:
				_keep_nearest(cl_cand, cd, cnm, room)
		cand.append_array(cl_cand)
	# Stars first and clusters behind them, rather than one distance order over both.  Every
	# caller launches to all of it, so the order within the result decides nothing.
	var out: Array = []
	for e: Array in cand:
		out.append(str(e[1]))
	return out

# ── Who should take a star ─────────────────────────────────────────────────────
#
# Greedy: each colony takes its own nearest unclaimed star, first-come-first-served by queue
# position.  Two attempts at something better were measured and both were worse.
#
#   1. Defer to a nearer colony.           2808 -> 1307 colonies.
#   2. Defer only to a nearer colony you   At MATCHED colony counts, routing got WORSE, not
#      can SEE, light-delay and all.       better: excess over the nearest colony p50 16.5 ->
#                                          21.1 at 1100 colonies, 35.2 -> 38.5 at 2400.
#
# The second is the interesting failure.  Deferring pushes a colony onto its second or third
# choice, which is further away; and the colony it deferred to often does not act soon, so the
# star is eventually taken by somebody further still.  Politeness lengthens flights.
#
# The measure that made both look attractive — "flight distance minus distance from the nearest
# colony" — is itself misleading, because it scales with how dense the swarm is: at 1100
# colonies the median is 16 ly and at 2400 it is 35, for the same algorithm.  In a settled
# volume there is nearly always SOME colony nearer than the one that launched, and closing that
# gap needs global assignment, not local courtesy.
#
# What DID fix the reported symptom — systems cleared of aliens being reseeded from across the
# map — was _vn_wake_near_freed: a freed system is matched directly to the colony nearest it,
# which is affordable precisely because freed systems are rare.

## Side of one cell of the star index, in light-years.  Near enough to VN_SURVEY_LY that a
## colony's own neighbourhood is a handful of cells.
const STAR_GRID_LY: float = 100.0
## How far out the ring search goes before giving up, in cells.  Eight is eight hundred
## light-years — far further than a probe would sensibly hop, and the point of the limit is the
## SATURATED case: once everything nearby is settled the search finds nothing however far it
## looks, and walking twenty-four shells to learn that cost eighty milliseconds a lineage.
const STAR_GRID_MAX_RING: int = 8

## Buckets of indices into StarMapPanel.all_stars(), keyed by cell.  Rebuilt only when that list
## changes, which is the same trigger _star_lookup's name index uses.
var _star_grid: Dictionary = {}
var _star_grid_size: int = -1
## The catalogue revision the index above was built over; -1 means "never built".
var _star_grid_version: int = -1
## Where Sol was when the index was built; how far from there its furthest star lies, the few
## beyond the telescopes' range aside; and those few, as indices.
var _star_grid_ref: Vector3 = Vector3.ZERO
var _star_grid_reach: float = 0.0
var _star_grid_far: Array[int] = []


func _grid_cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / STAR_GRID_LY), floori(p.y / STAR_GRID_LY),
		floori(p.z / STAR_GRID_LY))


## The cells exactly `ring` steps from `home` — the surface of the cube, not its volume.
##
## Enumerated directly.  Walking the whole (2r+1)^3 block and skipping the interior is cubic in
## the ring for a quadratic amount of work, which at ring ten is nine thousand iterations to
## visit five hundred cells, and it was the cost of searching from anywhere the nearest stars
## were not immediately to hand.
func _grid_shell(home: Vector3i, ring: int) -> Array:
	var out: Array = []
	if ring == 0:
		out.append(home)
		return out
	for dx in range(-ring, ring + 1):
		var face_x: bool = absi(dx) == ring
		for dy in range(-ring, ring + 1):
			var face_y: bool = absi(dy) == ring
			if face_x or face_y:
				# A whole row of the shell.
				for dz in range(-ring, ring + 1):
					out.append(Vector3i(home.x + dx, home.y + dy, home.z + dz))
			else:
				# Interior of this column: only the two caps are on the surface.
				out.append(Vector3i(home.x + dx, home.y + dy, home.z - ring))
				out.append(Vector3i(home.x + dx, home.y + dy, home.z + ring))
	return out


## Rebuild the spatial index over the catalogue, if the catalogue has changed under it.
##
## Keyed on StarMapPanel.catalogue_version() rather than on the list's LENGTH, which is what it
## used to compare.  The catalogue is trimmed to MAX_RESOLVED and ordered by live distance from
## Sol, so once it is at the cap any rebuild — a star forming, Sol drifting far enough to swap
## one star in range for another — reorders the whole list without changing the count.  The size
## test called that "unchanged" and kept an index whose every entry then pointed at a different
## star, so the swarm would have been surveying the wrong neighbourhood.
func _rebuild_star_grid(all_: Array) -> void:
	var ver: int = StarMapPanel.catalogue_version()
	if ver == _star_grid_version and all_.size() == _star_grid_size:
		return
	_star_grid.clear()
	_star_grid_ref = SolarSystem.sol_position()
	_star_grid_reach = 0.0
	_star_grid_far.clear()
	# The field is cut about where the sky was last rebuilt, which trails Sol by up to a sky step.
	var cut: float = StarMapPanel.observation_range() + StarMapPanel.SKY_STEP_LY
	for i in range(all_.size()):
		var p: Vector3 = (all_[i] as Dictionary)["pos"]
		var c: Vector3i = _grid_cell(p)
		if not _star_grid.has(c):
			_star_grid[c] = []
		(_star_grid[c] as Array).append(i)
		var r: float = p.distance_to(_star_grid_ref)
		if r > cut:
			_star_grid_far.append(i)
		else:
			_star_grid_reach = maxf(_star_grid_reach, r)
	_star_grid_size = all_.size()
	_star_grid_version = ver


## Weigh one star as a target and keep it if it is among the nearest so far.
##
## `d` is the already-computed distance, and the caller has already rejected anything too far to
## be in contention — so what is left here is the expensive part, _star_occupied and _region_taken,
## running only for the handful of stars that could actually be chosen.  Returns whether the star
## was kept, which tells the caller its cutoff may have tightened.
func _consider_target(cand: Array, s: Dictionary, spos: Vector3, d: float, max_n: int,
		taken: Dictionary, enroute: Dictionary, allow_inhabited: bool,
		done_at: Dictionary = {}) -> bool:
	var nm: String = str(s["name"])
	if taken.has(nm) or enroute.has(nm):
		return false
	# Already surveyed, or already relaying, for a lineage whose whole job is that.
	if done_at.has(nm):
		return false
	# A replicating swarm surveys before it commits, so a COLONISING lineage never wastes a probe
	# on a system that is already someone's home — and never starts a war on its own initiative.
	# A surveyor or relay lineage is welcome to look.  A civilisation the chunk generator put
	# here counts, whether or not Sol has come near enough to register it yet.
	_settle_generated_civ(s)
	if _star_occupied(nm) and not allow_inhabited:
		return false
	# Whoever got there first.  The rival front holds this volume, so a probe sent into it is a
	# probe sent at somebody else's system — and unlike a region, this applies at ANY distance:
	# if the front reaches the neighbourhood, the neighbourhood is gone.  See vn_front.gd; this
	# is the denial the whole feature exists for, and the reason the swarm's greedy
	# nearest-star rule stops being the right answer.
	if front_denies_pos(spos):
		return false
	# A far star folds into a region, and a region only needs seeding ONCE — after that it
	# spreads on its own, and sending more probes at its neighbours would be sending them
	# nowhere.  Stars inside the detailed radius (of Sol now) are always worth a probe: each is
	# a world.
	if spos.distance_to(SolarSystem.sol_position()) > DETAILED_RADIUS_LY and _region_taken(spos):
		return false
	_keep_nearest(cand, d, nm, max_n)
	return true


## Insert [d, name] into `buf` — kept sorted nearest-first and never longer than `max_n`.
static func _keep_nearest(buf: Array, d: float, nm: String, max_n: int) -> void:
	var pos: int = buf.size()
	if pos >= max_n and d >= float((buf[pos - 1] as Array)[0]):
		return
	while pos > 0 and float((buf[pos - 1] as Array)[0]) > d:
		pos -= 1
	buf.insert(pos, [d, nm])
	if buf.size() > max_n:
		buf.remove_at(buf.size() - 1)


# ── Statistical galaxy regions (frontier aggregation) ────────────────────────────
## Tile id ("q,r") of the hexagonal prism containing a Sol-relative position: a flat-top hex
## axial coordinate in the galactic plane.  The prism is a single tall column (no vertical
## stacking), so height plays no part in the id.
## Origin of the region lattice, in Sol-relative coordinates: the GALACTIC CENTRE.  Anchoring
## there rather than on Sol puts the centre of the galaxy exactly at the centre of tile "0,0",
## and lets the grid cover the whole disk from one radius instead of reaching 86 000 ly to catch
## the far rim from an off-centre origin.
func _region_origin() -> Vector3:
	return (_gal_axes()[0] as Vector3) * StarMapPanel.SOL_GC_LY

func _region_id(pos: Vector3) -> String:
	var ax: Array = _gal_axes()
	var rel: Vector3 = pos - _region_origin()    # measured from the galactic centre
	var gpx: float = rel.dot(ax[0] as Vector3)   # galactic in-plane x (toward centre)
	var gpy: float = rel.dot(ax[1] as Vector3)   # galactic in-plane y (toward l=90)
	var qf: float = (2.0 / 3.0 * gpx) / HEX_SIZE
	var rf: float = (-1.0 / 3.0 * gpx + HEX_SQRT3 / 3.0 * gpy) / HEX_SIZE
	var hex: Vector2i = _hex_round(qf, rf)
	return "%d,%d" % [hex.x, hex.y]

## Round fractional axial hex coords to the nearest hex (via cube rounding).
func _hex_round(q: float, r: float) -> Vector2i:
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

## Sol-relative centre of a hex-prism tile from its id.
func _region_center(id: String) -> Vector3:
	var p: PackedStringArray = id.split(",")
	var q: float = float(p[0])
	var r: float = float(p[1])
	var lx: float = HEX_SIZE * (1.5 * q)                              # galactic in-plane x
	var ly: float = HEX_SIZE * (HEX_SQRT3 / 2.0 * q + HEX_SQRT3 * r)  # galactic in-plane y
	var ax: Array = _gal_axes()
	# Lattice origin is the galactic centre; the result is still Sol-relative.
	return _region_origin() + (ax[0] as Vector3) * lx + (ax[1] as Vector3) * ly

## How many stars a tile actually contains: the galactic stellar density at its centre times the
## prism's volume.  Deterministic from position, so it needn't be stored (survives save/load free).
func _region_star_count(center: Vector3) -> float:
	return StarMapPanel.stars_in_volume(center, HEX_AREA_LY2 * HEX_HEIGHT_LY)

## Region record for a cell, created on first use with a colonisable capacity weighted by the
## galactic density at the cell centre (so voids stay empty and the disk/arms fill densely).
func _get_region(id: String) -> Dictionary:
	if not _regions.has(id):
		var dens: float = StarMapPanel.galactic_density(_region_center(id))
		var colonizable: float = REGION_STARS_PER_CELL * dens
		_regions[id] = {"colonized": 0.0, "pop": 0.0, "colonizable": colonizable}
	return _regions[id]

## Fold a far colonisation into its region (aggregate — no individual world is tracked).
func _region_colonize(pos: Vector3) -> void:
	var r: Dictionary = _get_region(_region_id(pos))
	r["colonized"] = minf(float(r["colonized"]) + 1.0, maxf(float(r["colonizable"]), 1.0))
	r["pop"] = maxf(float(r["pop"]), COLONY_SEED_POP)

## Colonised regions for the galaxy map: [{center: Vector3 (ly, Sol-relative), frac: 0..1}].
func galaxy_regions_data() -> Array:
	var out: Array = []
	for id: String in _regions:
		var reg: Dictionary = _regions[id]
		var colonizable: float = maxf(float(reg["colonizable"]), 1.0)
		var frac: float = clampf(float(reg["colonized"]) / colonizable, 0.0, 1.0)
		if frac > 0.0:
			var center: Vector3 = _region_center(id)
			out.append({"center": center, "frac": frac, "stars": _region_star_count(center)})
	return out

## Hex circumradius (ly), so the map can draw each region as a hexagon at its true footprint.
func galaxy_region_cell_ly() -> float:
	return HEX_SIZE

## The galactic in-plane axes [gx, gy], so the map can lay each hexagon flat in the disk plane.
func galaxy_region_plane_axes() -> Array:
	var ax: Array = _gal_axes()
	return [ax[0], ax[1], ax[2]]

## Prism height of a region tile (ly) — the galaxy's full vertical thickness.
func galaxy_region_height_ly() -> float:
	return HEX_HEIGHT_LY

## The region grid surrounding the player (Sol): every non-void cell within REGION_GRID_RADIUS,
## with its stellar density and current colonised fraction.  The cell list + densities are cached
## once (Sol-fixed and deterministic); only the colonised fraction is refreshed per call.
func galaxy_region_grid() -> Array:
	if _region_grid_cache.is_empty():
		var n: int = REGION_GRID_RADIUS
		for q in range(-n, n + 1):
			for r in range(maxi(-n, -q - n), mini(n, -q + n) + 1):   # hex disc centred on the galaxy
				var id: String = "%d,%d" % [q, r]
				var center: Vector3 = _region_center(id)
				var dens: float = StarMapPanel.galactic_density(center)
				if dens < 1.0e-3:
					continue   # void tile — never drawn
				# Star count is deterministic from position, so it belongs in the one-time build
				# rather than being recomputed on every call.
				_region_grid_cache.append({
					"id": id, "center": center, "density": dens,
					"stars": _region_star_count(center), "frac": 0.0,
				})
	# Only the colonised fraction changes, so it is patched IN PLACE and the cache itself is
	# returned.  This is called from the galaxy maps' _draw AND from their hover picking, i.e.
	# every frame and every mouse move — rebuilding ~900 dictionaries each time was pure garbage,
	# and the collector pauses it caused were the periodic stutter.
	# Callers treat the result as read-only.
	_refresh_tile_presence()
	# The rival front, by the star map's rule: nothing until its signature has reached Sol.
	var front_shown: bool = front_active() and front_seen
	for c: Dictionary in _region_grid_cache:
		var id: String = str(c["id"])
		c["front"] = front_share(id) if front_shown else 0.0
		var reg: Dictionary = _regions.get(id, {})
		var f: float = 0.0 if reg.is_empty() else clampf(
			float(reg["colonized"]) / maxf(float(reg["colonizable"]), 1.0), 0.0, 1.0)
		# A tile holding individually-simulated colonies or a part-taken cluster is settled too,
		# whatever the statistical aggregate says.  Without this the tile containing Sol — and
		# every colony in it — drew as untouched, because none of that is part of the region
		# model.  Taken as the stronger of the two rather than summed: they measure the same
		# thing (how much of this tile is ours) by two different routes.
		c["frac"] = maxf(f, float(_tile_presence.get(id, 0.0)))
	return _region_grid_cache

## Settled fraction contributed by things the region model does not aggregate: worlds simulated
## individually, and clusters taken a share at a time.  Rebuilt on the same throttle the maps
## refresh on, so the per-frame draw and hover-pick paths only ever read it.
func _refresh_tile_presence() -> void:
	if _tile_presence_year == year and not _tile_presence.is_empty():
		return
	_tile_presence_year = year
	_tile_presence.clear()
	# Everything that is not a colony star is in this system — Earth, the colony worlds and
	# moons, the habitats in solar orbit — and is wherever Sol has been carried, not where the
	# run began.
	var sol_id: String = _region_id(SolarSystem.sol_position())
	for w: String in _inhabited_worlds():
		var wid: String = _star_region_id(w) if _col_star_set.has(w) else sol_id
		# One settled system barely dents a region of billions, so a detailed colony registers
		# as a visible floor rather than a true fraction — the point is that it is INHABITED.
		_tile_presence[wid] = maxf(float(_tile_presence.get(wid, 0.0)), 0.35)
	# Sol's own cluster is settled by definition; the rest report their colonised share.  Only
	# the clusters with a share are visited, not the sixteen thousand in the patch.
	_ensure_cluster_regions()
	for cid: String in _home_cluster_regions:
		_tile_presence[cid] = 1.0
	for nm: Variant in cluster_colonized:
		var cid: String = str(_cluster_region.get(str(nm), ""))
		var cf: float = clampf(float(cluster_colonized[nm]), 0.0, 1.0)
		if cid == "" or cf <= 0.0:
			continue   # Sol's own (counted above), or a cluster outside the loaded patch
		_tile_presence[cid] = maxf(float(_tile_presence.get(cid, 0.0)), cf)

## The region tile a star stands in.  Stars do not move — the year only adds them — so each is
## worked out once: _refresh_tile_presence asks after every colony each game year, and at five
## thousand colonies doing the catalogue lookup and the hex rounding afresh was 20 ms a time.
var _star_region: Dictionary = {}
func _star_region_id(star: String) -> String:
	var id: Variant = _star_region.get(star)
	if id != null:
		return id
	var rec: Dictionary = _star_lookup(star)
	if not rec.has("pos"):
		return _region_id(_star_pos(star))   # not resolved yet: answered as _star_pos would, unkept
	id = _region_id(rec["pos"] as Vector3)
	_star_region[star] = id
	return id

## Region tile of each cluster in the loaded patch, and of Sol's own.  A cluster's position and
## whether it is home are fixed when its tile is generated, so this is redone only when the patch
## is (StarMapPanel.patch_version).
var _cluster_region: Dictionary = {}       # cluster name → region id (not Sol's own)
var _home_cluster_regions: Array[String] = []
var _cluster_region_patch: int = -1
func _ensure_cluster_regions() -> void:
	var cl: Array = StarMapPanel.star_clusters()   # first: it may rebuild the patch
	if _cluster_region_patch == StarMapPanel.patch_version():
		return
	_cluster_region_patch = StarMapPanel.patch_version()
	_cluster_region.clear()
	_home_cluster_regions.clear()
	for c: Dictionary in cl:
		var cid: String = _region_id(c["pos"] as Vector3)
		if bool(c.get("is_home", false)):
			_home_cluster_regions.append(cid)
		else:
			_cluster_region[str(c["name"])] = cid

## Full detail for one region tile (by id), for the galaxy map's selection sidebar.
func galaxy_region_info(id: String) -> Dictionary:
	var center: Vector3 = _region_center(id)
	var dens: float = StarMapPanel.galactic_density(center)
	var colonizable: float = REGION_STARS_PER_CELL * dens
	var colonized: float = 0.0
	var pop: float = 0.0
	if _regions.has(id):
		var reg: Dictionary = _regions[id]
		colonized = float(reg["colonized"])
		pop = float(reg["pop"])
	var gc: Vector3 = (_gal_axes()[0] as Vector3) * StarMapPanel.SOL_GC_LY   # galactic centre, Sol-relative

	# Everything the statistical region model does NOT cover, gathered for this tile: the worlds
	# simulated individually, the clusters being taken a share at a time, and what is on its way.
	# Without these the map showed a tile containing Sol, every colony and every probe in flight
	# as untouched, because none of that is part of the region's own aggregate.
	var detailed: int = 0          # individually-simulated colonies inside this tile
	var det_pop: float = 0.0
	for w: String in _inhabited_worlds():
		# In-system worlds are where Sol is; see _refresh_tile_presence.
		var wp: Vector3 = _star_pos(w) if _col_star_set.has(w) else SolarSystem.sol_position()
		if _region_id(wp) == id:
			detailed += 1
			det_pop += float(world_pop.get(w, 0.0))
	var cl_total: int = 0          # clusters whose position falls in this tile
	var cl_frac: float = 0.0
	# Each cluster owns a Voronoi cell of the tile it sits in — its territory.  Summed here so the
	# sidebar can say how much of the tile is actually spoken for, and broken out for the home
	# cell, which is the piece the player is standing on.
	var cl_vol: float = 0.0
	var home_vol: float = 0.0
	for c: Dictionary in StarMapPanel.star_clusters():
		if _region_id(c["pos"] as Vector3) != id:
			continue
		cl_total += 1
		cl_vol += float(c.get("volume", 0.0))
		if bool(c.get("is_home", false)):
			cl_frac += 1.0                 # the home cluster is settled by definition
			home_vol = float(c.get("volume", 0.0))
		else:
			cl_frac += clampf(float(cluster_colonized.get(str(c["name"]), 0.0)), 0.0, 1.0)
	var inbound: int = 0           # probes and colony ships already on their way here
	for m in interstellar_missions:
		if _region_id(_star_pos(str(m.get("target", "")))) == id:
			inbound += 1

	return {
		"detailed_colonies": detailed,
		"detailed_population": det_pop,
		"clusters": cl_total,
		"cluster_frac": (cl_frac / float(cl_total)) if cl_total > 0 else 0.0,
		"cluster_volume": cl_vol,
		"tile_volume": HEX_AREA_LY2 * HEX_HEIGHT_LY,
		"home_volume": home_vol,
		"home_stars": StarMapPanel.stars_in_volume(Vector3.ZERO, home_vol),
		"inbound": inbound,
		"id": id,
		"center": center,
		# From where Sol IS: region centres are measured from where it began.
		"dist_sol_ly": (center - SolarSystem.sol_position()).length(),
		"dist_gc_ly": (center - gc).length(),
		"density": dens,
		"stars": _region_star_count(center),
		"colonizable": colonizable,
		"colonized": colonized,
		"frac": clampf(colonized / maxf(colonizable, 1.0), 0.0, 1.0),
		"population": pop,
		"capacity": colonizable * COLONY_HABITAT_K,
		# What the rival front holds of the tile, once the player knows there is one.
		"front_known": front_active() and front_seen,
		"front": front_share(id) if front_active() and front_seen else 0.0,
	}

## How many places humanity holds other than Earth: colony worlds in this system, colony worlds
## around other stars, star clusters it has a foothold in, and statistical galaxy regions it has
## settled.  Anything above zero means losing Earth is a catastrophe rather than an ending.
##
## Counted as PLACES rather than as a headcount on purpose.  The regions and clusters are modelled
## in aggregate and their population is a statistical figure that can round to nothing while the
## holding itself is real; an extinction test that consulted the number instead of the fact would
## end runs that had genuinely spread across the galaxy.
##
## In this system a place is a colony world or anywhere else with people living in it: habitats
## in solar orbit hold people and are on no colony list.  Counting colonized_planets alone ended
## the run on a strike at Earth with half a billion people alive at the Sun.
func _holdings_beyond_earth() -> int:
	var places: Dictionary = {}
	for cp in colonized_planets:
		places[str(cp)] = true
	for w: String in world_pop:
		# Colony stars are left to _holdings_beyond_sol, which counts them already.
		if w != HOME_WORLD and not _col_star_set.has(w) and float(world_pop[w]) > 0.0:
			places[w] = true
	return places.size() + _holdings_beyond_sol()

## The same count without the in-system colony worlds: what survives the death of Sol itself.
func _holdings_beyond_sol() -> int:
	var n: int = colonized_stars.size()
	# Presence, not fraction: a cluster with a probe in it is somewhere the species is, even on
	# the day it lands with none of the cluster settled yet.
	n += cluster_colonized.size()
	for id: String in _regions:
		var r: Dictionary = _regions[id]
		if float(r.get("colonized", 0.0)) > 0.0 or float(r.get("pop", 0.0)) > 0.0:
			n += 1
	return n

## Add / remove an interstellar colony, keeping the list and its membership mirror together.
## Whether the civilisation has ever held a star outside the home cell.
##
## The Sol cluster is the Voronoi cell around the Sun — the ground the player starts standing on,
## and the one piece of the tile they see star by star rather than as a statistical blur.  Until
## they have settled something beyond it, it is not a place they can meaningfully be told about:
## it is simply where they are, and offering it as a selectable object on the map invites a click
## on the Sun that answers with a readout about the Sun's own neighbourhood.
##
## A latch rather than a live test.  Having been outside is what unlocks it, so losing the last
## distant colony does not take a map object away again — a control that appears and disappears
## with the fortunes of a colony four hundred light-years off is worse than one that stays.
var left_sol_cell: bool = false

## Whether this star holds a colony of ours, as opposed to somebody else's civilisation.
##
## The distinction runs through the whole trade path: a colony of our own always accepts, has no
## alignment to reveal and no standing to improve, and supplies out of a store this civilisation
## can actually see. What it does NOT get is a shorter wait — it is still light-years away, and
## that is the only thing a trade with it really costs.
func is_own_colony(star: String) -> bool:
	return _col_star_set.has(star) or colonized_stars.has(star)


## Whether a star lies outside the home cell.  Positions are Sol-relative light-years, which is
## the frame StarMapPanel.in_sol_cell works in.
func _outside_sol_cell(pos: Vector3) -> bool:
	return not StarMapPanel.in_sol_cell(pos, pos.length())

## Re-derive the latch from the colonies actually held.  Only for the two paths that replace the
## colony list wholesale (a load, a migration); ordinary colonisation latches as it happens.
func _recheck_sol_cell() -> void:
	if left_sol_cell:
		return
	for s: String in colonized_stars:
		if _outside_sol_cell(_star_pos(str(s))):
			left_sol_cell = true
			return

func _colonize_star(star_name: String) -> void:
	if _col_star_set.has(star_name):
		return
	grant_achievement("foothold")
	colonized_stars.append(star_name)
	_col_star_set[star_name] = true
	# A star settled again is a new colony.  The loyalty the lost one had drifted to, its
	# secession and the news of it belonged to that colony: kept, a resettled seceder began "in
	# open secession" and could never go again, because _secede_colony acts once per star.
	colony_loyalty.erase(star_name)
	_seceded.erase(star_name)
	_colony_news.erase(star_name)
	_unheard_secessions.erase(star_name)
	# Checked here, once per colony, rather than by scanning the holdings: at sixteen thousand
	# colonies a rescan per refresh would be sixteen thousand chunk lookups for a bool that
	# stops changing the first time it is true.
	if not left_sol_cell and _outside_sol_cell(_star_pos(star_name)):
		left_sol_cell = true

func _uncolonize_star(star_name: String) -> void:
	colonized_stars.erase(star_name)
	_col_star_set.erase(star_name)

## A colony of ours destroyed outright: struck, not seceded.  Everything that was its goes, and
## the star is free again.
##
## The strike path only took it off the roster and ended its probe works, so the dead colony's
## stores, genome, loyalty and news stayed keyed to the star — a colony founded there later
## began with them — and the star was never offered back to the swarm, which settles a cleared
## system only when told it is clear (_vn_freed, as _wipe_system does for anyone else's).
func _lose_colony_star(star: String) -> void:
	_uncolonize_star(star)
	world_pop.erase(star)
	_end_vn_lineage(star)
	_forget_colony_records(star)
	if not _vn_freed.has(star):
		_vn_freed.append(star)
	_invalidate_pop_parts()


## The per-colony records that belong to the colony and not to the star: what it held, who
## its people were, how loyal they were and the last that was heard of them.
func _forget_colony_records(star: String) -> void:
	compound_inventory.erase(star)
	_world_stock.erase(star)
	_split_thresholds.erase(star)
	colony_loyalty.erase(star)
	_colony_news.erase(star)
	_colony_year.erase(star)

## Rebuild the mirror from the list — for the two places that replace the list wholesale.
func _resync_colonized_stars() -> void:
	_col_star_set = {}
	for s: String in colonized_stars:
		_col_star_set[str(s)] = true

## Total population living in the statistical regions (the far galaxy).
func _region_population() -> float:
	var t: float = 0.0
	for id: String in _regions:
		t += float((_regions[id] as Dictionary)["pop"])
	return t

## Whether `pos` is a far target whose region is already colonised (so individual probes don't
## keep re-seeding it — statistical diffusion handles the interior).
func _region_taken(pos: Vector3) -> bool:
	var id: String = _region_id(pos)
	return _regions.has(id) and float((_regions[id] as Dictionary)["colonized"]) > 0.0

## Cheap closed-form evolution of the statistical galaxy: each colonised region colonises more of
## its own stars, grows its population logistically toward the colonised capacity, and diffuses to
## a neighbour.  O(regions) per tick — independent of how many stars the galaxy actually holds.
## Settle the clusters a probe has reached.  One landing is the whole requirement: the cluster
## starts at nothing and fills itself at CLUSTER_SATURATE_RATE thereafter.
##
## Kept apart from _update_regions() and given its own clock because a cluster settles whether or
## not the statistical galaxy holds anything — the region model returns early when it is empty,
## and a foothold in a cluster must not stop spreading just because nothing else has been
## claimed yet.
func _settle_clusters() -> void:
	# The clock moves while there is nothing to grow, too.  It returned first, and the first
	# foothold then grew by every year since the run began: one landing two hundred thousand
	# years in was settled outright the year after.
	var dyears: float = float(year) - _cluster_last_year
	_cluster_last_year = maxf(_cluster_last_year, float(year))
	if cluster_colonized.is_empty() or dyears <= 0.0:
		return
	for cname: String in cluster_colonized:
		var frac: float = float(cluster_colonized[cname])
		if frac >= 1.0:
			continue
		var grown: float = minf(1.0, frac + CLUSTER_SATURATE_RATE * dyears)
		cluster_colonized[cname] = grown
		if grown >= 1.0:
			_announce("%s settled" % cname,
				"%s is fully settled. It took one probe and the time to spread from it." % cname,
				"cluster_done_%s" % cname)


func _update_regions() -> void:
	_settle_clusters()
	# As for the clusters: the clock runs while no region is held, or the first one inherits the
	# whole run's growth on its first tick.
	var dyears: float = float(year) - _region_last_year
	_region_last_year = maxf(_region_last_year, float(year))
	if _regions.is_empty() or dyears <= 0.0:
		return
	var r_growth: float = POP_GROWTH_PER_YEAR * PoliticsData.pop_growth_mult(policies)
	var decay: float = exp(-r_growth * dyears)
	var to_seed: Array = []   # defer neighbour seeding so we don't mutate _regions mid-iteration
	for id: String in _regions:
		var reg: Dictionary = _regions[id]
		var colonized: float = float(reg["colonized"])
		var colonizable: float = float(reg["colonizable"])
		if colonized <= 0.0 or colonizable < 1.0:
			continue   # empty or a void cell (no stars to colonise) — no growth, no spread
		# Colonise more of the region's own stars over time (saturating growth) — up to what the
		# rival front has not already taken.  Whoever reaches a volume first holds it, both ways:
		# FrontData.claimed_after stops the front at our share, and this stops us at its.
		var cap: float = colonizable * (1.0 - front_share(id))
		if colonized < cap:
			reg["colonized"] = minf(cap, colonized + colonizable * REGION_SATURATE_RATE * dyears)
		# Population grows logistically toward the capacity the colonised stars support.
		var frac: float = clampf(float(reg["colonized"]) / colonizable, 0.0, 1.0)
		var k: float = colonizable * COLONY_HABITAT_K * frac
		var pop: float = float(reg["pop"])
		if k > 1.0 and pop > 0.0:
			reg["pop"] = k / (1.0 + (k / pop - 1.0) * decay)
		# Diffuse to neighbours, more often as the region fills, and as many times as the span
		# has earned (FrontData.push_count).  One roll capped at a half per call meant the
		# faster the clock ran, the slower the galaxy filled.
		var n_push: int = FrontData.push_count(REGION_SPREAD_RATE * frac * dyears,
			_roll("region_spread", year, id.hash()))
		for step in range(n_push):
			to_seed.append([id, step])
	for push: Array in to_seed:
		var nbid: String = _region_neighbour_id(str(push[0]), int(push[1]))
		# Don't spread into the void — only seed a neighbour that actually holds stars.
		if StarMapPanel.galactic_density(_region_center(nbid)) < 1.0e-3:
			continue
		# Nor into a cell the front has taken: it is closed to the regions as it is to probes.
		if FrontData.denies(front_share(nbid)):
			continue
		var nb: Dictionary = _get_region(nbid)
		if float(nb["colonized"]) < 1.0:
			nb["colonized"] = 1.0
			nb["pop"] = maxf(float(nb["pop"]), COLONY_SEED_POP)

# ── Somebody else's probes ────────────────────────────────────────────────────
#
# A rival replicator spreading over the same hex grid the statistical regions use, from a seed
# at the galactic centre.  See vn_front.gd for why it is a rival REPLICATOR and not another war:
# the swarm is exponential, so nothing of fixed size stays relevant to it.

## hex id → share of that cell the front holds, 0..1.
var front_cells: Dictionary = {}
## The year it started replicating, which is what its signature is light-delayed from.
##
## Freely NEGATIVE: a head start of two million years against a 1945 epoch puts the front's
## origin a long way BC, which is correct and is why front_on exists separately — a sign test
## on this would have read every head start as "there is no front".
var front_year: float = 0.0
## Whether this run has a front at all.  Its own flag, not derived from front_year.
var front_on: bool = false
## Whether its signature has reached Sol yet.  Until it has, the player has no idea.
var front_seen: bool = false


## Is there a front in this run at all?  The setup screen can turn it off.
func front_active() -> bool:
	return front_on


## Share of one hex cell the rival front holds.
func front_share(id: String) -> float:
	return float(front_cells.get(id, 0.0))


## Share of a cell the PLAYER holds, as a fraction of its colonisable stars.
##
## Read off the same statistical region the galaxy already keeps, so the two sides of the race
## are measured against one number rather than each counting in its own units.
func _player_share(id: String) -> float:
	var reg: Dictionary = _regions.get(id, {})
	var able: float = maxf(float(reg.get("colonizable", 0.0)), 1.0)
	return clampf(float(reg.get("colonized", 0.0)) / able, 0.0, 1.0)


## Whether the front has taken enough of the cell holding `pos` that probes should go elsewhere.
##
## The denial rule, and the reason the front is worth having.  Probe targeting used to ask only
## whether WE had taken a star, so a volume could be entirely somebody else's and the swarm
## would still fly into it.
func front_denies_pos(pos: Vector3) -> bool:
	if not front_active() or front_cells.is_empty():
		return false
	# CHEAP REJECTION FIRST, and it is not an optimisation so much as a correction.
	#
	# _region_id rotates into the galactic basis and rounds onto the hex lattice, and this is
	# called for every candidate star inside _consider_target — thousands of times per
	# replication, tens of replications a year.  Put there unguarded it took verify_vn from
	# seconds to over three minutes.  The surrounding code defers its transforms for exactly
	# this reason; see the note on _rel in the cluster loop.
	#
	# Nothing nearer to Sol than the front's own nearest cell, less a cell's reach, can be
	# inside it — which is almost every candidate for almost all of a run.  Both distances are
	# from where Sol is now (see _front_distance_ly), or the bound would not hold.
	if pos.distance_to(SolarSystem.sol_position()) < _front_distance_ly() - HEX_SIZE:
		return false
	return FrontData.denies(front_share(_region_id(pos)))


## Start the front, if this run has one.  Seeded at the galactic centre and dated now, so its
## signature has the whole distance to Sol to cross before anybody knows.
func _seed_front() -> void:
	front_cells = {}
	front_seen = false
	front_on = false
	front_year = float(year)
	_front_dist = -1.0
	var opt: Dictionary = GameSession.choice("front")
	if not bool(opt.get("front", false)):
		return                       # "Empty" — this run has the galaxy to itself
	front_on = true
	var seed_id: String = _region_id(_region_origin())
	front_cells[seed_id] = 1.0
	# Head start: the setup choice says how long it has already been running before 1945, which
	# is the difference between a race and a rout.
	var head: float = float(opt.get("head_years", 0.0))
	if head <= 0.0:
		return
	front_year -= head
	# FILLED, not simulated.  Running _advance_front for the head start would roll at a single
	# unchanging year, so every cell would share one roll and the result would be a line rather
	# than a blob — and simulating two million years of diffusion at startup is work nobody
	# sees.  A radius and a share is the same answer stated directly.
	var rings: int = mini(int(head * FrontData.SPREAD_RATE), REGION_GRID_RADIUS)
	var parts: PackedStringArray = seed_id.split(",")
	var sq: int = int(parts[0])
	var sr: int = int(parts[1])
	for q in range(-rings, rings + 1):
		for r in range(-rings, rings + 1):
			# Hex ring distance in axial coordinates.
			var ring: int = maxi(maxi(absi(q), absi(r)), absi(-q - r))
			if ring > rings:
				continue
			var id: String = "%d,%d" % [sq + q, sr + r]
			if StarMapPanel.galactic_density(_region_center(id)) < 1.0e-3:
				continue
			# A GRADIENT, not one share everywhere.  A cell `ring` out was only reached
			# `head - ring × YEARS_PER_CELL` years ago, so it has had that long to fill — which
			# makes the interior solid, the frontier barely touched, and the contested band the
			# couple of cells in between.  One flat share made the whole radius a wall.
			var held_for: float = head - float(ring) * FrontData.YEARS_PER_CELL
			if held_for <= 0.0:
				continue
			front_cells[id] = FrontData.claimed_after(0.0, 1.0, held_for)
	front_cells[seed_id] = maxf(float(front_cells.get(seed_id, 0.0)),
		FrontData.claimed_after(0.0, 1.0, head))


## Give the front another span.  Saturating growth inside each held cell, diffusion to
## neighbours, and the player's share of a cell is a ceiling it cannot pass.
## Round-robin cursor over the front's cells, like _econ_cursor and _allegiance_cursor.
var _front_cursor: int = 0
## Cells advanced per tick.  Measured at 883 cells, a full pass was 2.5 ms — a quarter of the
## whole per-frame simulation budget, for a process that moves on a clock of millennia.
const FRONT_PER_TICK: int = 64
## Years the front has been advanced through, and where on that clock each cell was last
## visited — kept against the front_cells dictionary they describe, since a new run's front and a
## loaded one are new dictionaries and another front's record would credit the wrong time.  A
## clock of its own rather than the calendar, so _advance_front(dt) means dt whoever calls it.
var _front_clock: float = 0.0
var _front_visited: Dictionary = {}
var _front_visited_of: Dictionary = {}

func _advance_front(dt_years: float) -> void:
	if not front_active() or dt_years <= 0.0 or front_cells.is_empty():
		return
	if not is_same(_front_visited_of, front_cells):
		_front_visited = {}
		_front_visited_of = front_cells
	_front_clock += dt_years
	var ids: Array = front_cells.keys()
	var n: int = ids.size()
	var visited: int = mini(FRONT_PER_TICK, n)
	var now: float = _front_clock
	# Each cell is credited the span between ITS OWN visits, the same way the lineage, economy
	# and allegiance passes do it — against the number VISITED, not the cap, or a front of three
	# cells would advance twenty times too slowly.
	var span: float = dt_years * float(n) / float(maxi(visited, 1))
	var to_seed: Array = []
	for _i in range(visited):
		_front_cursor = (_front_cursor + 1) % n
		var id: String = str(ids[_front_cursor])
		# The time this cell has actually had, where that is known.  A cell seeded a tick ago
		# was otherwise credited a whole sweep on its first visit — a fast-mode sweep is
		# hundreds of thousands of years — and pushed on at once, which outran the front's own
		# pace once the pushes were counted rather than capped.  The averaged span stands in
		# for cells with no record yet: the head start's, and a loaded front's first sweep.
		var cell_span: float = now - float(_front_visited[id]) if _front_visited.has(id) else span
		_front_visited[id] = now
		# First come, first served: whatever the player already holds here is not available.
		var room: float = 1.0 - _player_share(id)
		var share: float = FrontData.claimed_after(front_share(id), room, cell_span)
		front_cells[id] = share
		# Salted on the YEAR, not on front_year.  front_year never changes, so the roll was the
		# same on every call for a given cell: a cell either spread on its very first tick or
		# was frozen out of ever spreading at all.  As many pushes as the span has earned — see
		# FrontData.pushes — each in its own direction.
		var n_push: int = FrontData.pushes(share, cell_span, _roll("front_spread", year, id.hash()))
		for step in range(n_push):
			to_seed.append([id, step])
	for push: Array in to_seed:
		var nb: String = _region_neighbour_id(str(push[0]), int(push[1]))
		if front_cells.has(nb):
			continue
		# Not into the void: a cell with no stars has nothing to replicate from, the same rule
		# the statistical regions spread by.
		if StarMapPanel.galactic_density(_region_center(nb)) < 1.0e-3:
			continue
		front_cells[nb] = 0.0
		_front_visited[nb] = now      # it has had no time yet
		_front_dist = -1.0            # the nearest cell may have changed
	_check_front_detected()


## Has its signature arrived?  Announced once, with the gap between what is seen and what is
## true spelled out, because that gap is the point.
func _check_front_detected() -> void:
	if front_seen or not front_active():
		return
	var dist: float = _front_distance_ly()
	if not FrontData.detected(dist, front_year, float(year)):
		return
	front_seen = true
	grant_achievement("something_replicating")
	_announce("Something else is replicating",
		"Probes not ours are spreading from the galactic centre, %s away. The light saying so left %s ago, so the front is already nearer than it looks — and it is taking every system it reaches." % [
			Units.format_si(dist, "ly"), Units.format_si(float(year) - front_year, "yr")],
		"front_seen_%s" % year)


## Distance from Sol to the nearest cell the front holds — from where Sol IS, so a Shkadov
## thruster carrying the star towards the front brings its signature in sooner.
## Cached: the walk is ~900 _region_center calls, each with vector maths, and the answer only
## moves when the front gains a cell or Sol moves — both rare against how often this is asked.
var _front_dist: float = -1.0
var _front_dist_n: int = -1
var _front_dist_sol: Vector3 = Vector3.ZERO
## How far Sol may move before the cached distance is redone.  The distance can only be out by
## that much, against cells thousands of light-years across and a signature that is years late
## for every light-year of error.
const FRONT_DIST_SOL_TOL_LY: float = 1.0

func _front_distance_ly() -> float:
	var sol: Vector3 = SolarSystem.sol_position()
	if _front_dist >= 0.0 and _front_dist_n == front_cells.size() \
			and sol.distance_squared_to(_front_dist_sol) <= FRONT_DIST_SOL_TOL_LY * FRONT_DIST_SOL_TOL_LY:
		return _front_dist
	# _region_center is measured from where Sol began, and already in light-years: HEX_SIZE is
	# 2166.67 and the cells are 3 753 ly centre to centre, which is sqrt(3) times it.
	var best: float = INF
	for id: String in front_cells:
		best = minf(best, _region_center(id).distance_to(sol))
	_front_dist = 0.0 if best == INF else best
	_front_dist_n = front_cells.size()
	_front_dist_sol = sol
	return _front_dist


## The front as the star map wants it: [[Sol-relative position, share], …].
##
## POSITIONS rather than hex ids — the panel owns no part of the region grid and should not have
## to. Empty until the signature has arrived, so an undetected front draws nothing: the first
## the player sees of it is the announcement, and then the stain.
func front_map_cells() -> Array:
	var out: Array = []
	if not front_active() or not front_seen:
		return out
	for id: String in front_cells:
		var share: float = front_share(id)
		if share > 0.0:
			out.append([_region_center(id), share])
	return out


## Our own galaxy regions as the star map wants them, in the front's shape: [[Sol-relative
## position, share], …] for every tile we hold any of.
##
## The share is the galaxy map's own ("frac" in galaxy_region_grid): the statistical region and
## whatever colonies and clusters stand in the tile besides, so the two maps paint the same tiles.
func held_region_map_cells() -> Array:
	var out: Array = []
	for rg: Dictionary in galaxy_region_grid():
		var f: float = float(rg["frac"])
		if f > 0.0:
			out.append([rg["center"], f])
	return out


## What the player knows about the front, for the star map and the readout.
func front_state() -> Dictionary:
	if not front_active() or not front_seen:
		return {}
	var held: int = 0
	for id: String in front_cells:
		if front_share(id) > 0.0:
			held += 1
	return {"cells": front_cells.duplicate(), "held": held,
		"distance_ly": _front_distance_ly(), "since": front_year}


## A random adjacent cell id (one step in a random axis direction).
##
## `step` numbers the pushes one cell makes in one call, so each draws its own direction; the
## first is salted exactly as a lone push always was.
func _region_neighbour_id(id: String, step: int = 0) -> String:
	var p: PackedStringArray = id.split(",")
	var salt2: int = id.hash() if step == 0 else id.hash() ^ (step * 0x632BE5AB)
	var d: Vector2i = HEX_DIRS[_roll_pick("region_dir", HEX_DIRS.size(), year, salt2)]
	return "%d,%d" % [int(p[0]) + d.x, int(p[1]) + d.y]

## Cosmic scale factor relative to the present (≥1): how much space has stretched since
## the game epoch.  Dark-energy-dominated expansion is exponential — a(t) ∝ e^(t/τ) with
## an e-folding time of one Hubble time (~14.4 Gyr) — so over deep time unbound galaxies
## recede without bound and eventually leave the observable universe.  The exponent is
## clamped so the late game can't overflow the float.
const EXPANSION_EPOCH_YEAR: int = 2026
const HUBBLE_TIME_YR: float = 1.44e10
func _cosmic_scale() -> float:
	return exp(minf(float(year - EXPANSION_EPOCH_YEAR) / HUBBLE_TIME_YR, 80.0))

## Something the star map draws has moved on in the simulation — an arrival, a strike, a laser
## finished.  Marked rather than pushed: while the clock runs the map is rebuilt four times a
## second anyway (the UI_REFRESH_SEC pass in _process), which picks this up, and the events it
## stands for fire every tick — the arrival checks on every tick whether anything arrived or not.
## At ten thousand times speed that was one and a half full rebuilds a frame, each of them about
## a hundred milliseconds at five thousand colonies.  An event that stops the clock is shown by
## the paused pass in _process instead.  The player's own orders still call refresh_star_map().
var _star_map_stale: bool = false
func _star_map_changed() -> void:
	_star_map_stale = true

## Push interstellar state (colonised stars, in-flight missions, energy) to the star map.
func refresh_star_map() -> void:
	if sidebar == null or sidebar.star_map == null:
		return
	_star_map_stale = false
	# Skip the full rebuild while the map is closed — attack/arrival resolutions call this
	# every tick, and in the late game (many in-flight strikes) that was the frame-rate drag.
	# It's repopulated the moment the panel is opened (sidebar._on_starmap_pressed).
	if not sidebar.star_map.visible:
		return
	sidebar.star_map.set_cosmic_scale(_cosmic_scale())
	# believed_colonies(), not colonized_stars: a colony that declared independence two hundred
	# years ago and four hundred light-years out is still drawn as ours, because that is still
	# the last thing we heard.  The simulation has already stopped counting it.
	var colo: Dictionary = {}
	for s in believed_colonies():
		colo[str(s)] = true
	var disp: Array = []
	for m in interstellar_missions:
		var sy: float = float(m.get("start_year", year))
		var ey: float = float(m.get("end_year", year))
		var tf: float = 0.0 if ey <= sy else clampf((float(year) - sy) / (ey - sy), 0.0, 1.0)
		# Position along the path follows the accel→coast→decel profile, so the ship
		# visibly slows as it nears the target rather than crawling at a constant rate.
		var p: float = StarMapPanel.flight_progress(
			tf, float(m.get("accel_time_frac", 0.5)), float(m.get("accel_dist_frac", 0.5)))
		# Tell the map what it is looking at: a colony ship is a one-way voyage, a von Neumann
		# probe is a front that keeps going, and the mission decides its colour.
		var entry: Dictionary = {"target": str(m.get("target", "")), "progress": p,
			"origin": str(m.get("origin", "")),
			"origin_pos": _mission_origin_pos(m),
			"kind": "vn" if bool(m.get("vn", false)) else "colony",
			"mission": str(m.get("mission", "colonize"))}
		# Every flight carries its own window so the map can place it per frame off its own
		# clock, instead of holding the last pushed position until the next refresh.  The accel
		# fractions come along because a crewed ship and a probe both fly a powered profile.
		entry["start_year"] = sy
		entry["end_year"] = ey
		entry["accel_time_frac"] = float(m.get("accel_time_frac", 0.5))
		entry["accel_dist_frac"] = float(m.get("accel_dist_frac", 0.5))
		disp.append(entry)
	# Recon probes ride the same accel→coast→decel dashed line as colony ships.
	for m in probe_missions:
		var psy: float = float(m.get("start_year", year))
		var pey: float = float(m.get("end_year", year))
		var ptf: float = 0.0 if pey <= psy else clampf((float(year) - psy) / (pey - psy), 0.0, 1.0)
		var pp: float = StarMapPanel.flight_progress(
			ptf, float(m.get("accel_time_frac", 0.5)), float(m.get("accel_dist_frac", 0.5)))
		disp.append({"target": str(m.get("target", "")), "progress": pp,
			"start_year": psy, "end_year": pey,
			"accel_time_frac": float(m.get("accel_time_frac", 0.5)),
			"accel_dist_frac": float(m.get("accel_dist_frac", 0.5))})
	sidebar.star_map.set_interstellar_state(colo, disp, ResearchTree.resources.get("energy", 0.0),
		year_continuous())
	sidebar.star_map.set_cluster_progress(cluster_colonized)
	# Refreshed with everything else, so a transfer landing or a lineage finishing its selection
	# shows on the open info box rather than on the next click.
	sidebar.star_map.set_lineage_state(
		lineage_ui_state(str(sidebar.star_map.selected_star())))
	_push_action_refusals()
	# Who else lives in each cluster, so the readout can say before the player aims at it.
	#
	# Only the ones the player can actually be told about: Sol's own neighbourhood, whatever is
	# selected, and anything already settled or already known to hold somebody.  The patch holds
	# sixteen thousand clusters and this used to ask about every one of them on every refresh —
	# and cluster_alien_share CACHES its answer into cluster_aliens, which is SAVED, so a single
	# refresh wrote a sixteen-thousand-entry dictionary into the save file.
	var calien: Dictionary = {}
	var all_cl: Array = StarMapPanel.star_clusters()
	var want: Dictionary = {}
	for fi: int in StarMapPanel.focus_cluster_indices():
		if fi >= 0 and fi < all_cl.size():
			want[str((all_cl[fi] as Dictionary)["name"])] = true
	for nm_v: Variant in cluster_colonized:
		want[str(nm_v)] = true
	for nm_v: Variant in cluster_aliens:
		want[str(nm_v)] = true
	var sel: String = str(sidebar.star_map.selected_star())
	if sel != "":
		want[sel] = true
	# Only the wanted ones, each looked up in the patch (_ensure_cluster_regions keeps every cluster
	# in it but Sol's own), rather than all sixteen thousand searched for them: 5 ms a refresh.
	_ensure_cluster_regions()
	for nm_v: Variant in want:
		var nm: String = str(nm_v)
		if _cluster_region.has(nm):
			calien[nm] = cluster_alien_share(nm)
	sidebar.star_map.set_cluster_aliens(calien)
	sidebar.star_map.set_home_cluster_selectable(left_sol_cell)
	sidebar.star_map.set_star_factions(_displayed_factions())
	var species: Dictionary = _displayed_species()
	sidebar.star_map.set_star_species(species, _species_names(species))
	# In-flight weapon strikes (laser pulses + berserker swarms) with their progress.
	#
	# A salvo is ONE track.  Every round in it left the same year for the same star on the same
	# flight plan, so each drew at exactly the same place — ten missiles were ten identical
	# strokes on the same pixels, visible only as overdraw, and ten times the work to produce
	# one line.  They are grouped here by what defines a salvo (where, what, launched when,
	# arriving when) and the map draws the group once with its count.
	var atk: Array = []
	var salvo: Dictionary = {}          # salvo key → index into atk
	for a in interstellar_attacks:
		var sy: float = float(a.get("start_year", year))
		var ey: float = float(a.get("end_year", year))
		var tgt: String = str(a.get("target", ""))
		var kind: String = str(a.get("kind", "laser"))
		var key: String = "%s|%s|%.6f|%.6f" % [tgt, kind, sy, ey]
		if salvo.has(key):
			var e: Dictionary = atk[int(salvo[key])]
			e["count"] = int(e["count"]) + 1
			continue
		var p: float = 0.0 if ey <= sy else clampf((float(year) - sy) / (ey - sy), 0.0, 1.0)
		salvo[key] = atk.size()
		atk.append({"target": tgt, "progress": p, "kind": kind,
			"power": float(a.get("power", 1.0)), "count": 1,
			"start_year": sy, "end_year": ey})
	# The alliance's strikes, from the ally that fired each, grouped the same way.
	for a in allied_strikes:
		var asy: float = float(a.get("start_year", year))
		var aey: float = float(a.get("end_year", year))
		var aby: String = str(a.get("by", ""))
		var atg: String = str(a.get("target", ""))
		var akey: String = "allied|%s|%s|%.6f|%.6f" % [aby, atg, asy, aey]
		if salvo.has(akey):
			var ae: Dictionary = atk[int(salvo[akey])]
			ae["count"] = int(ae["count"]) + 1
			continue
		salvo[akey] = atk.size()
		atk.append({"target": atg, "source": aby, "kind": "allied", "count": 1,
			"progress": 0.0 if aey <= asy else clampf((float(year) - asy) / (aey - asy), 0.0, 1.0),
			"start_year": asy, "end_year": aey})
	sidebar.star_map.set_attacks(atk)
	# Incoming relativistic missiles: a red streak from the hostile source toward the target.
	# Grouped the same way: a hostile volley on the same track is one track with a count.
	var inc: Array = []
	var volley: Dictionary = {}
	for a in incoming_attacks:
		var sy: float = float(a.get("start_year", year))
		var ey: float = float(a.get("end_year", year))
		# In-system worlds (Earth, colonies) all render toward Sol at the map centre; only
		# interstellar-colony targets point at their own star.
		var atgt: String = str(a.get("target", "earth"))
		var render_tgt: String = "sol" if PLANET_TYPES.has(atgt) else atgt
		var src: String = str(a.get("source", ""))
		var ikind: String = str(a.get("kind", "missile"))
		var ikey: String = "%s|%s|%s|%.6f|%.6f" % [src, render_tgt, ikind, sy, ey]
		if volley.has(ikey):
			var ie: Dictionary = inc[int(volley[ikey])]
			ie["count"] = int(ie["count"]) + 1
			continue
		var p: float = 0.0 if ey <= sy else clampf((float(year) - sy) / (ey - sy), 0.0, 1.0)
		volley[ikey] = inc.size()
		inc.append({"source": src, "target": render_tgt,
			"progress": p, "kind": ikind, "count": 1,
			"start_year": sy, "end_year": ey})
	sidebar.star_map.set_incoming(inc)
	sidebar.star_map.set_alien_intel(_alien_intel())
	sidebar.star_map.set_weapon_caps(_has_orbital_laser(), _has_berserkers(), _has_player_missiles(),
		_has_attack_fleets())
	sidebar.star_map.set_arsenal(_item_stock("Missile"), _item_stock("Berserker"), _item_stock("Warship"))
	sidebar.star_map.set_weapon_defaults(weapon_defaults)
	sidebar.star_map.set_vn_stock(_item_stock("VNProbe"))
	sidebar.star_map.set_colony_mass_mult(StockData.mass_mult_of(colony_stock))
	sidebar.star_map.set_year(float(year))
	_push_observation_range()
	sidebar.star_map.set_front(front_map_cells())
	sidebar.star_map.set_held_regions(held_region_map_cells())
	sidebar.star_map.set_colony_intel(_selected_colony_intel(str(sidebar.star_map.selected_star())))
	sidebar.star_map.set_interstellar_unlocked(ResearchTree.is_unlocked("relativistic_navigation"))

## Reveal procedural stars only within the player's observation reach: a naked-eye baseline,
## extended by telescope power (once Radio Astronomy is researched) and by the colony frontier
## (you can resolve stars around your colonies).  The range is monotonic — never un-sees a star.
##
## Pushed every game year (on the fast clock, every frame that crosses one, four times a second
## at most), on a load, before a save, and with each refresh of the open map.  It used to be
## pushed only by the map, so a run that never opened it went on seeing what it saw at the start.
##
## Scaled to the HOME CELL, which is about a thousand light-years across and now holds every
## individually-placed star there is.  The old 4 000 ly baseline was set against a catalogue
## spread over the whole disk; against this one it would hand the player the entire
## neighbourhood before the first telescope was built.
var _obs_colony_reach: float = 0.0       # the farthest any counted colony sees
var _obs_counted: Dictionary = {}         # colonies already in _obs_colony_reach
var _obs_sol: Vector3 = Vector3(INF, INF, INF)   # where Sol was when they were counted
var _obs_next_year: float = -INF          # when the soonest of them fields another telescope
var _obs_pushed_ms: int = -1_000_000      # real time of the fast clock's last push
func _push_observation_range() -> void:
	var obs_range: float = 200.0
	obs_range = maxf(obs_range, _telescope_power() * 250.0)
	# Each colony resolves stars around it — its own orbital telescopes push the frontier out.
	#
	# Kept between calls rather than worked out over every colony each time: this runs with each
	# star map refresh, and at five thousand colonies the pass was 21 ms of it.  A colony's reach
	# moves only when it is founded, when Sol moves, and once every COLONY_TELESCOPE_YEARS of its
	# age, so the whole roster is gone over again only when Sol has moved or the soonest of those
	# telescopes is due; otherwise only colonies founded since are added.  One lost is left in,
	# as it may be: the range never shrinks (StarMapPanel.set_observation_range).
	var sol: Vector3 = SolarSystem.sol_position()
	var now: float = float(year)
	if sol.distance_squared_to(_obs_sol) > 1.0 or now >= _obs_next_year:
		_obs_sol = sol
		_obs_next_year = INF
		_obs_colony_reach = 0.0
		_obs_counted.clear()
	_ensure_star_index()
	for cs: Variant in colonized_stars:
		var star: String = str(cs)
		if _obs_counted.has(star):
			continue
		_obs_counted[star] = true
		# What _star_distance_ly and _colony_infra_at would say, worked out here: through the
		# star index set up above rather than three catalogue calls a colony.
		var rec: Variant = _indexed_record(star)
		var cd: float
		if rec == null:
			cd = _star_distance_ly(star)
		elif (rec as Dictionary).has("pos"):
			cd = (((rec as Dictionary)["pos"] as Vector3) - sol).length()
		else:
			cd = float((rec as Dictionary).get("dist", 0.0))
		var founded: float = float(_colony_year.get(star, now))
		var scopes: int = int((now - founded) / COLONY_TELESCOPE_YEARS) if now > founded else 0
		_obs_colony_reach = maxf(_obs_colony_reach,
			maxf(cd * 2.0, cd + float(scopes) * COLONY_TELESCOPE_REACH_LY))
		_obs_next_year = minf(_obs_next_year,
			founded + float(scopes + 1) * COLONY_TELESCOPE_YEARS)
	obs_range = maxf(obs_range, _obs_colony_reach)
	StarMapPanel.set_observation_range(obs_range)

## What the star map should show: only DETECTED alien systems, by how each regards US.  A
## detected system whose attitude the player hasn't confirmed by contact shows "unknown" (yellow);
## confirmed ones show their attitude — "hostile", "unfriendly", "neutral" or "friendly"
## (Polities.ATTITUDES).  Undetected civilisations are omitted entirely (hidden).  What a government
## is — its temperament — is not what this paints: an aggressive one that is friendly to us shows
## friendly.
##
## Where the two disagree, DIPLOMATIC STANDING outranks attitude, at any distance.  Standing is
## something the player knows rather than something their telescopes have to resolve, so it is
## the one fact about a far-off neighbour that does not decay with range — an ally four hundred
## light-years away is an ally on the map, and a civilisation we are at war with is drawn as
## hostile (red) whatever it thought of us before we shot at it.  That last case is not
## hypothetical: a first strike ordered by doctrine sets "war" without ever revealing attitude,
## so such a system used to sit on the map as a friendly blue or an unknown yellow while its
## missiles were already on their way.
##
## "allied" is the one value here that is not an attitude: it is the standing, shown as a state of
## its own.  A trading partner shows its attitude — a neutral or an unfriendly civilisation trades
## too, and reads as what it is.  Its reply revealed that attitude; a partner from before replies
## did so is assumed friendly, as it always was.
func _displayed_factions() -> Dictionary:
	var out: Dictionary = {}
	for star: String in star_factions:
		if not _detected_aliens.has(star):
			continue
		match str(_diplo_status.get(star, "")):
			"allied":
				out[star] = "allied"
			"war":
				out[star] = "hostile"
			"trading":
				out[star] = _attitude_of(star) if _known_alignments.has(star) else "friendly"
			_:
				out[star] = _attitude_of(star) if _known_alignments.has(star) else "unknown"
	return out

## How the government at `star` regards us: its polity's attitude (Polities.ATTITUDES), or for a
## star with no polity recorded, what its temperament meant before the two were apart
## (Polities.legacy_attitude).  Standing is not folded in: war and alliance are _diplo_status's.
func _attitude_of(star: String) -> String:
	var f: Variant = _factions.get(star_polity.get(star, ""))
	if f is Dictionary:
		return Polities.attitude_of(f)
	return Polities.legacy_attitude(str(star_factions.get(star, "")))

## The government at `star` means us harm, whatever has passed between us.
func _hostile_to_us(star: String) -> bool:
	return _attitude_of(star) == "hostile"

## The species at each detected alien system, for the star map's species view: star → race id.
## A species is known the moment a system is detected — its government's name says whose it is —
## so unlike the temperament there is no "unknown" here.  A human state that broke away is
## humanity's, whatever its government: StarMapPanel.SPECIES_HUMAN.
func _displayed_species() -> Dictionary:
	var out: Dictionary = {}
	for star: String in star_factions:
		if not _detected_aliens.has(star):
			continue
		var f: Dictionary = _factions.get(str(star_polity.get(star, "")), {})
		var rid: String = str(f.get("race_id", ""))
		if str(f.get("race_name", "")) == AllegianceData.HUMAN_RACE:
			rid = StarMapPanel.SPECIES_HUMAN
		if rid != "":
			out[star] = rid
	return out

## What each species in _displayed_species is called: race id → name.
func _species_names(species: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for star: String in species:
		var rid: String = str(species[star])
		if out.has(rid):
			continue
		if rid == StarMapPanel.SPECIES_HUMAN:
			out[rid] = AllegianceData.HUMAN_RACE
		else:
			out[rid] = str((_races.get(rid, {}) as Dictionary).get("name", "?"))
	return out

## Reveal a system's true alignment (called on first contact — a colony ship arriving).
## Contact also counts as a detection, so a system you reach is always shown.
## True when `star_name` is one of the outer-shell open clusters rather than a single star.
func _is_cluster(star_name: String) -> bool:
	return bool(_star_lookup(star_name).get("is_cluster", false))

## Somebody already lives there.  A system with a civilisation in it is not a site to settle —
## it is a neighbour — so no colony ship or probe may claim it.
func _star_occupied(star_name: String) -> bool:
	return star_factions.has(star_name)

## Occupied AND the player knows it.  Only this blocks a launch: you cannot decline to settle a
## system whose inhabitants you have never seen, which is exactly why recon exists.
func _star_known_occupied(star_name: String) -> bool:
	return _star_occupied(star_name) and _detected_aliens.has(star_name)

func _reveal_alignment(star_name: String) -> void:
	if star_factions.has(star_name):
		_note_detected(star_name, "Contact at %s (%.1f ly)." % [star_name, _star_distance_ly(star_name)])
		_confirm_alignment(star_name)

## Whether a system is held by a human government: a colony of ours that declared for itself, or
## a system such a state has settled since.
func _human_settlement(star_name: String) -> bool:
	var pid: String = str(star_polity.get(star_name, ""))
	return pid != "" and str((_factions.get(pid, {}) as Dictionary).get("race_name", "")) \
		== AllegianceData.HUMAN_RACE

## The system's temperament and attitude are known from now on, and its government's with them.
## Contact tells both: what a government is and what it thinks of us are in the same reply.
func _confirm_alignment(star_name: String) -> void:
	if not star_factions.has(star_name):
		return
	_known_alignments[star_name] = true
	var pid: String = str(star_polity.get(star_name, ""))
	var rec: Variant = _faction_known.get(pid)
	if rec is Dictionary and not bool((rec as Dictionary).get("aligned", false)):
		(rec as Dictionary)["aligned"] = true
		_chronicle(pid, "Confirmed at %s: %s." % [star_name, _traits_text(star_name)])

## A government's two traits in words: "aggressive, and friendly toward us".
func _traits_text(star: String) -> String:
	return "%s, and %s toward us" % [str(star_factions.get(star, "?")), _attitude_of(star)]

## The report that a colony has declared for itself has reached Sol.  Until now the map showed it
## as ours, because that was the last word; from now on it shows what it has become, a human state
## — friendly when it parts (_secede_colony), and whatever has passed between us since.  Nothing
## is shown if the state is gone by the time the word lands.
func _secession_heard(star_name: String) -> void:
	if star_factions.has(star_name):
		_note_detected(star_name, "Word from %s (%.1f ly): it has declared independence. Its government is %s." % [
			star_name, _star_distance_ly(star_name), _traits_text(star_name)])

## Bring an older save's human states into line: a secession already heard, and a human system
## already detected, both have a known alignment.
func _sync_human_intel() -> void:
	for star: String in _seceded:
		if _news_knows_gone(star) and star_factions.has(star) and not _detected_aliens.has(star):
			_secession_heard(star)
	for star: String in _detected_aliens:
		if not _known_alignments.has(star) and _human_settlement(star):
			_confirm_alignment(star)

## Seed alien presence at a handful of stars.  Temperament and attitude are hidden until contact and the
## systems themselves are hidden until detected — _detected_aliens starts empty.  Signature
## epochs are set in the past so their light is already en route (detection depends on optics).
func _seed_star_factions() -> void:
	star_factions = {}
	star_polity = {}
	_factions = {}
	_faction_known = {}
	_faction_log = {}
	_polity_serial = 0
	_races = {}
	_known_alignments = {}
	_alien_since = {}
	_detected_aliens = {}
	_alien_fired = {}
	_alien_last_year = float(year)
	_kin_next = -INF
	# Drawn from the FULL catalogue, not the resolved one: a civilisation is out there whether or
	# not the player's telescopes have picked its star out yet, and _detected_aliens already gates
	# what the map shows.  Seeding from the visible list would have crowded every neighbour into
	# the couple of hundred light-years the naked eye starts with.
	#
	# Only the home cluster's stars, though.  The real catalogue's stars beyond it (Rigel, Deneb…)
	# load with their own clusters' stars, which the map does not resolve at the start of a run,
	# so a civilisation seeded at one would be a neighbour met at contact and never shown.
	var beyond: Dictionary = {}
	for s: Dictionary in StarMapPanel.catalogue_beyond_home():
		beyond[str(s["name"])] = true
	var names: Array = []
	for s in StarMapPanel.all_stars_full():
		if not beyond.has(str(s["name"])):
			names.append(str(s["name"]))
	names.shuffle()
	# How crowded the sky is, and how much of it is armed — chosen on the setup screen.
	var total: int = setup_neighbours_total
	var hostile: int = setup_neighbours_hostile
	# The setup screen's figures count CIVILISATIONS, and a civilisation is a polity rather than
	# a star: one government may hold several systems.  So polities are counted here, not stars,
	# and each starts from ONE home system — a drawn star whose polity is already seeded is
	# passed over, not settled.  Settling it made a crowded sky mostly alien: polity cells are
	# 800 ly, the home cell spans only about ten, and finding the tenth took thousands of draws,
	# every one of which became an inhabited system.  A government grows from its home by
	# _spread_aliens like any other.  The list is walked once, so a cell holding fewer polities
	# than the setup asked for ends with all of them rather than looping.
	var seeded_polities: Dictionary = {}
	var hostiles: int = 0
	for nm: String in names:
		if seeded_polities.size() >= total:
			break
		var pos: Vector3 = _star_pos(nm)
		var pid: String = str(Polities.faction_at(pos, galaxy_seed, _hostile_share())["id"])
		if seeded_polities.has(pid):
			continue
		# A new neighbour is hostile to us while the setup's quota of hostiles is unfilled.  Its
		# temperament is its own: the quota is of governments that mean us harm, which is what
		# the setup screen asks about.
		var faction: Dictionary = _settle_alien_star(nm, pos, 1 if hostiles < hostile else 0)
		seeded_polities[pid] = true
		if Polities.attitude_of(faction) == "hostile":
			hostiles += 1
		# Founded in the past, so its signal is already crossing to us — some may be
		# detectable early with good optics, others still en route.
		_alien_since[nm] = float(year) - _star_distance_ly(nm) - _roll_range("alien_epoch", 0.0, 800.0, nm.hash())

## The share of polities that are hostile to us, as the setup screen set it.
func _hostile_share() -> float:
	var total: float = maxf(float(setup_neighbours_total), 1.0)
	return clampf(float(setup_neighbours_hostile) / total, 0.0, 1.0)


## Put inhabitants at a star: the polity that holds that volume of space, and the race behind it.
## Idempotent — a star already occupied keeps who it has.  Returns the faction.
## `force_hostile` (-1 derive, 0 not hostile, 1 hostile to us) is used for the starting
## neighbours, whose count of hostiles the setup screen fixes.
func _settle_alien_star(star_name: String, pos: Vector3, force_hostile: int = -1) -> Dictionary:
	if star_polity.has(star_name):
		return _factions.get(str(star_polity[star_name]), {})
	# Which polity holds this space.  If it is one already met, the star JOINS it and takes its
	# temperament and attitude: a government holds whatever it holds with one policy, and
	# regenerating it per star was what let a "Compact" turn out to be aggressive at one of its
	# own systems.
	var fid: String = str(Polities.faction_at(pos, galaxy_seed, _hostile_share())["id"])
	var faction: Dictionary = _factions.get(fid, {})
	if faction.is_empty():
		faction = Polities.faction_at(pos, galaxy_seed, _hostile_share(), force_hostile)
		_factions[fid] = faction
		_races[str(faction["race_id"])] = {"id": faction["race_id"], "name": faction["race_name"]}
	star_polity[star_name] = fid
	star_factions[star_name] = str(faction["alignment"])
	return faction


## Hand a star to an existing polity — a colony it founded, or a system it absorbed.  The star
## takes that government's temperament, and its attitude to us with it, because it is that
## government.
func _attach_star_to_polity(star_name: String, faction_id: String) -> void:
	var faction: Dictionary = _factions.get(faction_id, {})
	if faction.is_empty():
		return
	star_polity[star_name] = faction_id
	star_factions[star_name] = str(faction["alignment"])


# ── What we know of other governments ─────────────────────────────────────────
## What the player's own government is called, as the Factions tab shows it and the player may
## rename it there.  Saved.
var player_faction_name: String = FactionIntel.DEFAULT_PLAYER_NAME

## Rename the player's own government.  Blank, or all spaces, keeps the name it had.  Returns the
## name it now has.
func set_player_faction_name(new_name: String) -> String:
	var nm: String = new_name.strip_edges().left(FactionIntel.PLAYER_NAME_MAX)
	if nm != "":
		player_faction_name = nm
	return player_faction_name

## Governments the player has seen any system of: id → {"since": the year the first was seen,
## "aligned": whether its temperament and attitude have been confirmed}.  Kept after its systems
## are gone — a government our weapons removed is still one we knew — and saved.  That is held here as
## well as per star, because a destroyed system's star record is erased (see
## _check_interstellar_attacks) and the confirmation would otherwise go with it.
var _faction_known: Dictionary = {}
## What has passed with each government, as the instruments recorded it: id → [{year, text}],
## oldest first, at most FactionIntel.LOG_CAP.  Saved.  Recorded for a government once it is
## known, with one exception: a weapon launched at us is recorded whoever fired it, because the
## projectile is tracked inbound from the system it left — the record is there to read when the
## government behind that system is identified.
var _faction_log: Dictionary = {}

## Add a line to a government's record.
func _chronicle(pid: String, text: String) -> void:
	if pid == "" or not _factions.has(pid):
		return
	var entries: Array = _faction_log.get(pid, [])
	entries.append({"year": float(year), "text": text})
	if entries.size() > FactionIntel.LOG_CAP:
		entries = entries.slice(entries.size() - FactionIntel.LOG_CAP)
	_faction_log[pid] = entries

## The same, for whichever government holds `star` — if one is known to.
func _chronicle_known_at(star: String, text: String) -> void:
	var pid: String = str(star_polity.get(star, ""))
	if _faction_known.has(pid):
		_chronicle(pid, text)

## A government is seen for the first time: listed from now on, and `how` is the first line of
## its record.  Nothing for one already known.
func _note_known(pid: String, how: String) -> void:
	if pid == "" or _faction_known.has(pid) or not _factions.has(pid):
		return
	_faction_known[pid] = {"since": float(year), "aligned": false}
	_chronicle(pid, how)

## A government is seen doing something: known from now on if it was not, and this is recorded.
func _witness(pid: String, text: String) -> void:
	if _faction_known.has(pid):
		_chronicle(pid, text)
	else:
		_note_known(pid, text)

## An alien system becomes detected — and the government holding it known, if this is the first
## of its systems seen.  Every detection goes through here.
func _note_detected(star_name: String, how: String) -> void:
	_detected_aliens[star_name] = true
	_note_known(str(star_polity.get(star_name, "")), how)
	# A human settlement's temperament and attitude arrive with the first word from it.  It
	# speaks our languages and argues its politics in them, so whatever carried the news — a
	# secession report, a signature, a probe — also says what it is and whether it is friendly or
	# hostile, where an alien one stays unknown until contact.
	if _human_settlement(star_name):
		_confirm_alignment(star_name)

## Hand the politics page's Factions tab the current report, with the detail of whichever
## government it has selected — and the list as well unless `with_list` is false.
func _push_faction_report(with_list: bool = true) -> void:
	if politics_page:
		if with_list:
			_faction_list_age = 0.0
		politics_page.set_factions(faction_report(politics_page.selected_faction(), with_list))

## What the player knows of the other governments, as the politics page's Factions tab shows it:
## {"list": every known government (FactionIntel.summaries), "detail": everything about
## `selected` (FactionIntel.detail) — or about the nearest, when nothing listed is selected}.
## Without `with_list` there is no "list" key, and the detail is of `selected` or nobody.
##
## The list reads one distance and two flags per detected system, through the star index's fast
## path; full intel is worked out only for the one government being read.
func faction_report(selected: String = "", with_list: bool = true) -> Dictionary:
	_ensure_star_index()   # for _indexed_record: nothing below changes the catalogue
	var sol: Vector3 = SolarSystem.sol_position()
	var out: Dictionary = {}
	var pid: String = selected if _factions.has(selected) else ""
	out["player"] = player_faction_report()
	if with_list:
		var groups: Dictionary = {}   # government → its detected systems, summarised
		for star: String in _detected_aliens:
			if not star_factions.has(star):
				continue
			var pid_s: String = str(star_polity.get(star, ""))
			if pid_s == "":
				continue
			var gr: Variant = groups.get(pid_s)
			if gr == null:
				gr = FactionIntel.new_group()
				groups[pid_s] = gr
			FactionIntel.add_to_group(gr, _indexed_distance_ly(star, sol),
				str(_diplo_status.get(star, "")), _known_alignments.has(star))
		var list: Array = FactionIntel.summaries(_faction_known, _factions, groups)
		out["list"] = list
		if pid != "" and not (groups.has(pid) or _faction_known.has(pid)):
			pid = ""
		if pid == "" and selected != FactionIntel.PLAYER_ID and not list.is_empty():
			pid = str(list[0]["id"])
	var intel: Dictionary = {}
	if pid != "":
		var tel: float = _telescope_power()
		for star: String in _detected_aliens:
			if star_factions.has(star) and str(star_polity.get(star, "")) == pid:
				intel[star] = _alien_intel_for(star, tel, _indexed_distance_ly(star, sol))
	out["detail"] = FactionIntel.detail(pid, _faction_known, _factions, star_polity, intel,
		_faction_log, _grudges, incoming_attacks) if pid != "" else {}
	return out

## The player's own government as the Factions tab shows it: its name, its people, its holdings,
## and how many of the known governments stand with it each way.  A government is counted once
## per standing it holds with any of its systems, as its own entry in the list colours it.
func player_faction_report() -> Dictionary:
	var by_standing: Dictionary = {}   # standing → {government id: true}
	for star: String in _diplo_status:
		var s: String = str(_diplo_status[star])
		var p: String = str(star_polity.get(star, ""))
		if s == "" or p == "" or not _factions.has(p):
			continue
		if not by_standing.has(s):
			by_standing[s] = {}
		(by_standing[s] as Dictionary)[p] = true
	var standing: Dictionary = {}
	for s: String in by_standing:
		standing[s] = (by_standing[s] as Dictionary).size()
	var known: Dictionary = {}
	for p: String in _faction_known:
		if _factions.has(p):
			known[p] = true
	for star: String in _detected_aliens:
		var p: String = str(star_polity.get(star, ""))
		if p != "" and _factions.has(p):
			known[p] = true
	return {
		"id": FactionIntel.PLAYER_ID,
		"name": player_faction_name,
		"race": AllegianceData.HUMAN_RACE,
		"seat": "Earth, Sol",
		"colonies": colonized_stars.size(),
		"worlds": _inhabited_worlds().size(),
		"population": _total_population(),
		"known": known.size(),
		"standing": standing,
	}

## _star_distance_ly through the index's fast path: the caller has run _ensure_star_index() and
## passes Sol's position, which it may ask after once for many stars.
func _indexed_distance_ly(star_name: String, sol: Vector3) -> float:
	var rec: Variant = _indexed_record(star_name)
	var entry: Dictionary = rec if rec != null else _star_lookup(star_name)
	if entry.has("pos"):
		return ((entry["pos"] as Vector3) - sol).length()
	return float(entry.get("dist", 0.0))

## A save from before who-struck-first was kept has no record of it, and the doctrine's first
## answer to a system still owed one recorded us as the aggressor: every government that had
## attacked us was excused the alliance's punishment for good.  What the save does know is who
## has struck us and not been answered yet, and whatever we fire at them now is the answer.
func _migrate_first_hostile(data: Dictionary) -> void:
	if data.has("first_hostile"):
		return
	for src: String in _grudges:
		_first_hostile[_hostility_key(src)] = "them"

## A save from before governments were recorded knows its detected systems but not when they were
## found or what passed with them.  Their governments are listed as known from the loaded year,
## with an empty record.
func _migrate_faction_known() -> void:
	if not _faction_known.is_empty():
		return
	for star: String in _detected_aliens:
		var pid: String = str(star_polity.get(star, ""))
		if pid == "" or not _factions.has(pid):
			continue
		var rec: Dictionary = _faction_known.get(pid, {"since": float(year), "aligned": false})
		if _known_alignments.has(star):
			rec["aligned"] = true
		_faction_known[pid] = rec


## A save from before a government's attitude to us was its own trait: each government is given
## the one its temperament meant then, a colony of ours that declared for itself parts friendly as
## it does now, and "unfriendly" as a temperament is "guarded" (Polities.migrate).  The per-star
## temperaments follow their governments.
func _migrate_attitudes() -> void:
	_kin_next = -INF          # the loaded governments' fade dates are worked out on the next pass
	for pid: String in _factions:
		if _factions[pid] is Dictionary:
			Polities.migrate(_factions[pid])
	for star: String in star_factions:
		if str(star_factions[star]) == "unfriendly":
			star_factions[star] = "guarded"


## Who lives at a star: the full polity dict, or {} if nobody does.
func faction_of(star_name: String) -> Dictionary:
	return _factions.get(str(star_polity.get(star_name, "")), {})


## Give the stars the chunk generator marked as inhabited their polities, once they are close
## enough to be part of the resolved sky.  A generated civilisation is out there whether or not
## it has been seen — this only registers it; _detected_aliens still decides what is shown.
func _seed_generated_factions() -> void:
	# Over the stars the generator put a civilisation at, not the whole catalogue: every other star
	# returns from _settle_generated_civ on its first line, and this runs every year — six thousand
	# calls a frame in fast mode to find the few hundred that could answer.  Filtered again
	# whenever the catalogue is rebuilt, which is always into a new list, and kept in its order.
	var all: Array = StarMapPanel.all_stars()
	if not is_same(all, _civ_stars_of):
		_civ_stars_of = all
		_civ_stars = all.filter(func(s: Dictionary) -> bool: return bool(s.get("civ", false)))
	for s: Dictionary in _civ_stars:
		_settle_generated_civ(s)

## The catalogue's civilisation stars, and the all_stars() list they were filtered from.
var _civ_stars: Array = []
var _civ_stars_of: Array = []


## Register the civilisation the chunk generator put at `s`, if there is one and it is not yet.
##
## Not only when Sol comes near enough to resolve it: the swarm reaches such stars long before
## that, and a civilisation it had not been told about was settled over — the star then became
## ours AND theirs once Sol drew near, and if they were hostile it fired on us from our own colony.
## So targeting and arrival register it too.  A star that is ours already is passed over, and so
## is one star_polity remembers: a civilisation our weapons destroyed does not come back.
func _settle_generated_civ(s: Dictionary) -> void:
	if not bool(s.get("civ", false)):
		return
	var nm: String = str(s["name"])
	if star_factions.has(nm) or star_polity.has(nm) or _col_star_set.has(nm):
		return
	var pos: Vector3 = s["pos"]
	_settle_alien_star(nm, pos)
	# Founded long enough ago that its light is already on the way, as the original six are.
	_alien_since[nm] = float(year) - pos.distance_to(SolarSystem.sol_position()) \
		- _roll_range("alien_epoch", 0.0, 800.0, nm.hash())


## The next serial for a breakaway polity's id.  One counter for every way a state splits off —
## an alien government outgrowing its light-lag, a colony of ours declaring — because two
## counters derived from _factions.size() handed out the same id in the same cell, and the
## second state overwrote the first.  Saved; a save from before it starts past every serial its
## ids already carry.
var _polity_serial: int = -1

func _next_polity_serial() -> int:
	if _polity_serial < 0:
		var top: int = _factions.size()
		for fid: String in _factions:
			var at: int = fid.rfind("_s")
			if at >= 0:
				top = maxi(top, fid.substr(at + 2).to_int())
		_polity_serial = top + 1
	_polity_serial += 1
	return _polity_serial - 1


## 3-D map position of a star (game units), or ZERO if unknown.
func _star_pos(star_name: String) -> Vector3:
	var s: Dictionary = _star_lookup(star_name)
	return s["pos"] if s.has("pos") else Vector3.ZERO

## _star_pos for a loop that asks after thousands of stars in one tick.  _star_pos makes sure the
## index is current on every call — three calls into the catalogue, which was most of what an
## alien war or a wave of alien colonisation cost.  Here the caller does that once, with
## _ensure_star_index() before the loop, and nothing inside the loop may change the catalogue.
## The answer is _star_pos's: the index is the first place it looks, and anything not in it
## falls through to _star_pos itself.
func _indexed_pos(star_name: String) -> Vector3:
	var s: Variant = _indexed_record(star_name)
	if s == null:
		return _star_pos(star_name)
	var d: Dictionary = s
	return d["pos"] if d.has("pos") else Vector3.ZERO

## Combined signature-detection power: base astronomy + every telescope building's
## "detection" contribution, scaled by detection research.  ZERO until Radio Astronomy is
## researched — SETI is a gated capability, so no alien signature can be resolved before it.
func _telescope_power() -> float:
	if not ResearchTree.is_unlocked("radio_astronomy"):
		return 0.0
	if _prod_dirty:
		_recompute_production_cache()
	# Each relay is an aperture somewhere that is not here.  A network of them resolves faint
	# signatures no telescope at home would, which is the whole reason to build one.
	var relay_gain: float = 1.0 + RELAY_DETECT_GAIN * float(comm_relays.size())
	return (TELESCOPE_BASE_POWER + _cached_detection) * (1.0 + ResearchTree.get_boost("detection")) * relay_gain

## Deterministic alien infrastructure at a given OBSERVATION year: pass (year − distance) to
## get the light-delayed state the player can actually see.  {dyson: 0..1, telescopes, lasers}.
func _alien_infra_at(star: String, obs_year: float) -> Dictionary:
	var age: float = obs_year - float(_alien_since.get(star, obs_year))
	if age <= 0.0:
		return {"dyson": 0.0, "telescopes": 0, "lasers": 0, "missiles": 0, "berserkers": 0}
	var lasers: int = 0
	var missiles: int = 0
	var berserkers: int = 0
	var temper: String = str(star_factions.get(star, "peaceful"))
	var attitude: String = _attitude_of(star)
	# The aggressive and the guarded ring their worlds with lasers, and so does any government
	# hostile to us; they grow steadily with the civilisation's age (its "crafting" over deep
	# time).  A guarded system builds nothing else: the lasers are to be left alone with.
	if Polities.fields_lasers(temper, attitude):
		lasers = int(age / ALIEN_LASER_YEARS)
	if Polities.fields_arsenal(temper, attitude):
		# An offensive arsenal is built to be used: by an aggressive government on its
		# neighbours, by one hostile to us on us.
		missiles = int(age / ALIEN_MISSILE_YEARS)
		berserkers = int(age / ALIEN_BERSERKER_YEARS)
		# Subtract the consumable munitions this system has already spent — lasers are reusable
		# emplacements, but missiles and berserker seeds are expended when fired.
		var fired: Dictionary = _alien_fired.get(star, {})
		missiles = maxi(0, missiles - int(fired.get("missiles", 0)))
		berserkers = maxi(0, berserkers - int(fired.get("berserkers", 0)))
	return {
		"dyson":      clampf(age / ALIEN_DYSON_YEARS, 0.0, 1.0),
		"telescopes": int(age / ALIEN_TELESCOPE_YEARS),
		"lasers":     lasers,
		"missiles":   missiles,
		"berserkers": berserkers,
	}

## Intel to show for every DETECTED alien system: the light-delayed infrastructure, resolved
## only as far as the player's telescopes reach (a returned probe overrides both the delay and
## the limit with full current intel).  star → {temperament, attitude, dyson, telescopes, lasers, detail,
## diplo, probed}.  Everything here is speed-of-light limited.
func _alien_intel() -> Dictionary:
	var out: Dictionary = {}
	var tel: float = _telescope_power()
	for star: String in star_factions:
		if not _detected_aliens.has(star):
			continue
		out[star] = _alien_intel_for(star, tel, _star_distance_ly(star))
	return out

## One detected system's intel, as _alien_intel gives it: `tel` is _telescope_power() and `dist`
## the system's distance from Sol, both worked out once by a caller asking about many systems.
func _alien_intel_for(star: String, tel: float, dist: float) -> Dictionary:
	var probed: bool = _infra_probed.has(star)
	var obs_year: float = float(year) if probed else float(year) - dist
	var infra: Dictionary = _alien_infra_at(star, obs_year)
	var detail: float = 1.0 if probed \
		else clampf(tel / maxf(dist * INFRA_DETAIL_REACH, 1.0), 0.0, 1.0)
	var who: Dictionary = faction_of(star)
	return {
		# What it is, and what it thinks of us: both told by contact, and "unknown" until then.
		"temperament": str(star_factions[star]) if _known_alignments.has(star) else "unknown",
		"attitude":   _attitude_of(star) if _known_alignments.has(star) else "unknown",
		# Identity is not attitude: a neighbour's name and species read the moment its star
		# is detected, while whether it means harm waits for contact.
		"faction":    str(who.get("name", "")),
		"race":       str(who.get("race_name", "")),
		"dyson":      float(infra["dyson"]),
		"telescopes": int(infra["telescopes"]),
		"lasers":     int(infra["lasers"]),
		"missiles":   int(infra.get("missiles", 0)),
		"berserkers": int(infra.get("berserkers", 0)),
		"detail":     detail,
		"diplo":      str(_diplo_status.get(star, "")),
		"probed":     probed,
		"dist":       dist,
		# The alliance's strikes at it so far, or -1 when it owes nothing (_punish_owed).
		"punish":     int((_punish_owed[star] as Dictionary).get("attempts", 0))
			if _punish_owed.has(star) else -1,
	}

## A player interstellar colony's infrastructure, grown deterministically from its founding year
## exactly like an alien colony's — a Dyson swarm (0..1), orbital telescopes, and defensive lasers.
func _colony_infra_at(star: String, obs_year: float = -1.0) -> Dictionary:
	# Observed, not current, when a year is given.  The same light-lag _alien_intel applies to a
	# neighbour's infrastructure applies to our own frontier: what a telescope at Sol can say
	# about a colony four hundred light-years out is what it looked like four hundred years ago.
	# Possible at all because this growth is a deterministic function of the founding year, so
	# any past state can be worked out without having stored it.
	var yr: float = float(year) if obs_year < 0.0 else obs_year
	var age: float = yr - float(_colony_year.get(star, year))
	if age <= 0.0:
		return {"dyson": 0.0, "telescopes": 0, "lasers": 0}
	return {
		"dyson":      clampf(age / COLONY_DYSON_YEARS, 0.0, 1.0),
		"telescopes": int(age / COLONY_TELESCOPE_YEARS),
		"lasers":     int(age / COLONY_LASER_YEARS),
	}

## Infrastructure of every player interstellar colony, for the star map's colony readout.
func _player_colony_intel() -> Dictionary:
	var out: Dictionary = {}
	for s in believed_colonies():
		out[str(s)] = _colony_intel_of(str(s))
	return out

## The colony readout as the star map is sent it: for the selected star alone, and only if it is a
## colony we believe we hold — the info box reads one entry.  Built for every colony it took
## 53 ms at five thousand of them, four times a second while the clock ran.
func _selected_colony_intel(star: String) -> Dictionary:
	if star == "" or not _believed_colony(star):
		return {}
	return {star: _colony_intel_of(star)}

## One colony's entry in the readout.
func _colony_intel_of(star: String) -> Dictionary:
	var dist: float = _star_distance_ly(star)
	# Seen as it was when the light left it.
	var infra: Dictionary = _colony_infra_at(star, float(year) - dist)
	var rep: Dictionary = colony_report(star)
	infra["report_age"] = float(rep.get("age", 0.0))
	infra["loyalty"] = float(rep.get("loyalty", 1.0))
	infra["allegiance"] = str(rep.get("text", ""))
	infra["pop_heard"] = float(rep.get("pop", 0.0))
	return infra

## Systems that will fire on human worlds: those whose government is hostile to us plus any at
## war with us, minus any that are allied.  Temperament does not enter into it: an aggressive
## government that is friendly to us takes its neighbours' systems and leaves ours alone.
func _hostile_systems() -> Array:
	var out: Array = []
	for star: String in star_factions:
		var standing: String = str(_diplo_status.get(star, ""))
		if standing == "allied":
			continue
		if standing == "war" or _hostile_to_us(star):
			out.append(star)
	return out

## Advance the alien simulation: detect signatures that have reached us, and let alien
## civilisations expand to new systems.  Batches across however many years elapsed, so it
## behaves the same at 1× and when fast-forwarding millions of years per frame.
func _process_aliens() -> void:
	if game_over:
		return
	var dyears: float = float(year) - _alien_last_year
	if dyears <= 0.0:
		return
	_alien_last_year = float(year)
	_detect_alien_signatures(dyears)
	_spread_aliens(dyears)
	_alien_wars(dyears)
	_fade_kinship()
	_launch_alien_attacks(dyears)


## The earliest year a former colony of ours stops counting itself our friend, so the pass below
## looks at the governments only when one is due: there can be thousands, and this runs every
## frame.  Derived, not saved — -INF has the next pass work it out, which a load and a new run do.
var _kin_next: float = -INF

## A colony that declared for itself parted friendly; that wears off, and to neutral only
## (AllegianceData.goodwill_years).  Its attitude is a stored trait every reader takes through
## Polities.attitude_of, so it is changed in place rather than worked out on the fly.  A
## breakaway from a save made before the fade has no date: it is given one from its founding, or
## from now if that is missing too.  Sol is told if it knew the state was friendly.
func _fade_kinship() -> void:
	if float(year) < _kin_next:
		return
	_kin_next = INF
	var star_of: Dictionary = {}
	for pid: String in _factions:
		var f: Dictionary = _factions[pid]
		if not Polities.is_our_breakaway(f) or Polities.attitude_of(f) != "friendly":
			continue
		if not f.has("kin_until"):
			if star_of.is_empty():
				for s: String in star_polity:
					star_of[str(star_polity[s])] = s
			var since: float = float(f.get("founded", float(year)))
			f["kin_until"] = since + AllegianceData.goodwill_years(
				_star_distance_ly(str(star_of.get(pid, ""))) if star_of.has(pid) else 1.0)
		var due: float = float(f["kin_until"])
		if float(year) < due:
			_kin_next = minf(_kin_next, due)
			continue
		f["attitude"] = "neutral"
		_star_map_stale = true
		if bool((_faction_known.get(pid, {}) as Dictionary).get("aligned", false)):
			_announce("Old ties fade",
				"%s, once %s, no longer counts itself our friend. It regards us neutrally now: what it thinks of us from here on is what passes between us." % [
					str(f.get("name", "?")), str(f.get("parent_name", "a colony of ours"))],
				"kin_fade_%s" % pid)
## How many known civilisations it takes before a distant detection stops earning a card, and how
## far "distant" is.  Counted over every civilisation the player knows of, however it was found —
## a signature resolved by telescope or a system opened up by a survey probe both make the sky
## one civilisation less surprising.
const SIGNATURE_QUIET_AFTER: int = 50
const SIGNATURE_QUIET_LY: float = 100.0

## Roll to pick up each undetected alien signature whose light has had time to arrive.
func _detect_alien_signatures(dyears: float) -> void:
	var tel: float = _telescope_power()
	var newly: int = 0
	for star: String in star_factions.keys():
		if _detected_aliens.has(star):
			continue
		var dist: float = _star_distance_ly(star)
		# The signal can't be seen until its light has crossed the gulf to Sol.
		if float(year) < float(_alien_since.get(star, 0.0)) + dist:
			continue
		var p_year: float = clampf(ALIEN_DETECT_BASE * tel / maxf(dist, 1.0), 0.0, 0.9)
		var p: float = 1.0 - pow(1.0 - p_year, minf(dyears, 1.0e6))
		if _roll("alien_detect", year, star.hash()) < p:
			_note_detected(star, "Signature detected at %s (%.1f ly)." % [star, dist])
			# Early on every signature is news.  Once the known sky is crowded the distant ones
			# stop being: a civilisation three hundred light-years away, learned about after fifty
			# others, changes nothing the player can act on this century — and the cards were
			# burying the detections that do matter.  Near ones keep announcing however many
			# there are, because those are the neighbours.
			var far_and_common: bool = _detected_aliens.size() > SIGNATURE_QUIET_AFTER
			if far_and_common and dist > SIGNATURE_QUIET_LY:
				continue
			# Counted only once past the filter, so a run of suppressed distant detections cannot
			# eat the budget a nearby one was going to need.
			newly += 1
			if newly <= 3:   # avoid a flood of cards when a huge time-slice reveals many
				_announce("Signature detected",
					"A non-thermal electromagnetic signature resolves at %s (%.1f ly). Emission predates detection by ≥%d yr (light-travel time)." % [
						star, dist, int(dist)],
					"detect_%s_%s" % [star, year],
					{"star": star})

## Alien civilisations expand: each occupied system has a per-year chance to found a colony
## at the nearest unoccupied star (their "resources" scale with how many systems they hold,
## so growth compounds).  Batched over the elapsed years and capped by available stars.
func _spread_aliens(dyears: float) -> void:
	if star_factions.is_empty():
		return
	# Decide HOW MANY systems spread before looking for anywhere to put them.  At the base rate
	# a colonisation is rare, so building a candidate list of every uncolonised star first meant
	# allocating (and discarding) a several-thousand-entry array on almost every single year.
	var expected: float = float(star_factions.size()) * ALIEN_SPREAD_RATE * dyears
	var count: int = int(expected)
	if _roll("alien_spread_count", year) < (expected - float(count)):   # fractional remainder → +1
		count += 1
	if count <= 0:
		return
	var targets: Array = []
	for s: Dictionary in StarMapPanel.all_stars():
		var nm: String = str(s["name"])
		if not star_factions.has(nm) and not _col_star_set.has(nm):
			targets.append(nm)
	if targets.is_empty():
		return
	count = mini(mini(count, targets.size()), ALIEN_SPREAD_PER_CALL)
	var sources: Array = star_factions.keys()
	# How much each government already holds, so an overgrown one knows to break up.
	var holdings: Dictionary = {}
	for star: String in star_polity:
		var h: String = str(star_polity[star])
		holdings[h] = int(holdings.get(h, 0)) + 1
	_ensure_star_index()   # for _indexed_pos: founding colonies does not change the catalogue
	for _i in range(count):
		if targets.is_empty():
			break
		var src: String = str(sources[_roll_pick("alien_spread_src", sources.size(), year, _i)])
		var align: String = str(star_factions[src])
		var spos: Vector3 = _indexed_pos(src)
		# Nearest of a random sample, not of everything: the exhaustive scan was O(targets) per
		# colonisation, which is minutes of work once a galaxy has filled.
		# Salt spaces kept apart: the opening pick takes _i * 1000 and the sample loop the
		# thousand slots above it, so iteration 1's first pick is not iteration 0's first sample.
		var best: int = _roll_pick("alien_spread_tgt", targets.size(), year, _i * 1000)
		var best_d: float = spos.distance_to(_indexed_pos(str(targets[best])))
		for _s in range(mini(ALIEN_SPREAD_SAMPLE, targets.size())):
			var ti: int = _roll_pick("alien_spread_tgt", targets.size(), year, _i * 1000 + _s + 1)
			var d: float = spos.distance_to(_indexed_pos(str(targets[ti])))
			if d < best_d:
				best_d = d
				best = ti
		var tgt: String = str(targets[best])
		targets.remove_at(best)
		# The colony belongs to the government that founded it, not merely to its temperament —
		# a state expanding into the next system is still that state, even when it crosses into
		# the volume some other polity would hold.  Alignment comes with the polity, so `align`
		# stays what it always was for stars whose parent has one.
		var pid: String = str(star_polity.get(src, ""))
		if pid != "" and _factions.has(pid):
			if int(holdings.get(pid, 0)) >= POLITY_SPLIT_SYSTEMS:
				# Too big to govern across the light-lag: the colony declares for itself.
				var parent: Dictionary = _factions[pid]
				var splinter: Dictionary = Polities.splinter_of(parent, _star_pos(tgt),
					galaxy_seed, _next_polity_serial(), _hostile_share())
				# Where it came from, kept with it: when it is met, which state it broke from and
				# when is part of what is known about it.
				splinter["parent_id"] = pid
				splinter["parent_name"] = str(parent.get("name", ""))
				splinter["founded"] = float(year)
				_factions[str(splinter["id"])] = splinter
				_attach_star_to_polity(tgt, str(splinter["id"]))
				holdings[str(splinter["id"])] = 1
				# Not announced.  Its first system is a fresh colony nobody has detected, and it
				# is met like one, its origin on its page then.  A card here named governments
				# nobody had seen, the moment they formed, up to two hundred a call.
			else:
				_attach_star_to_polity(tgt, pid)
				holdings[pid] = int(holdings.get(pid, 0)) + 1
		else:
			star_factions[tgt] = align
		_alien_since[tgt] = float(year)   # a fresh signature begins here, en route to Sol

## `tgt` falls to the government `pid`, raiding from `src`.
func _conquer_system(tgt: String, src: String, pid: String) -> void:
	_attach_star_to_polity(tgt, pid)
	# What was owed by the government that held it goes with that government.  Left open, the
	# alliance's strike and our doctrine's answer both landed on the conqueror, which had done
	# neither — and the answer recorded it as the one we struck first.
	_close_punishment(tgt, "taken")
	_grudges.erase(tgt)
	# So does every standing we had with it, and what contact told us.  Only an alliance was
	# cleared before: a system we were at war with stayed at war under a conqueror that is our
	# friend, and fired on us with its arsenal, and the conqueror's traits read as confirmed
	# there without anyone having spoken to it.  What we know of the conqueror is what we know
	# of its government, wherever we learned it.
	var was: String = str(_diplo_status.get(tgt, ""))
	_diplo_status.erase(tgt)
	var known: Variant = _faction_known.get(pid)
	if known is Dictionary and bool((known as Dictionary).get("aligned", false)):
		_known_alignments[tgt] = true
	else:
		_known_alignments.erase(tgt)
	# An ally taken by force.  The alliance was with the government that held it, which no longer
	# does — left in place, the standing made the conqueror's new system one of our allies, and a
	# punisher of itself.  The taking is an aggression the rest punish.
	if was == "allied":
		_record_aggression(src, "took the allied system %s by force" % tgt, false)
	# A conquered system is a damaged one: its development is set back, which also means its
	# captured arsenal is not immediately turned on the next neighbour.
	_alien_since[tgt] = minf(float(year),
		float(_alien_since.get(tgt, float(year))) + ALIEN_CONQUEST_SETBACK_YEARS)

## Aliens fight each other.  An aggressive government raids a neighbouring system held by some
## OTHER government and, if the raid succeeds, keeps it.
##
## Resolved statistically rather than as flights of missiles: the player cannot watch a war
## between two civilisations three hundred light-years away, they can only notice that a system
## they had catalogued now answers to somebody else.  What they see is the ownership change, and
## only for systems they have actually detected.
func _alien_wars(dyears: float) -> void:
	if star_polity.size() < 2 or dyears <= 0.0:
		return
	var aggressors: Array = []
	for star: String in star_polity:
		if str(star_factions.get(star, "")) == "aggressive":
			aggressors.append(star)
	if aggressors.is_empty():
		return
	var expected: float = float(aggressors.size()) * ALIEN_WAR_RATE * dyears * setup_hostility
	var count: int = int(expected)
	if _roll("alien_war_count", year) < (expected - float(count)):
		count += 1
	count = mini(count, ALIEN_WAR_PER_CALL)
	if count <= 0:
		return
	var held: Array = star_polity.keys()
	var announced: int = 0
	# Polity id → systems it holds with a civilisation still in them; built on first need.
	var live_held: Dictionary = {}
	_ensure_star_index()   # for _indexed_pos: nothing below changes the catalogue
	for _i in range(count):
		var src: String = str(aggressors[_roll_pick("alien_war_src", aggressors.size(), year, _i)])
		var src_pid: String = str(star_polity.get(src, ""))
		if src_pid == "":
			continue
		var spos: Vector3 = _indexed_pos(src)
		# Nearest of a random sample, as colonisation does — an exhaustive scan of every held
		# system per raid is what made expansion cost seconds.
		var tgt: String = ""
		var tgt_d: float = INF
		for _s in range(mini(ALIEN_SPREAD_SAMPLE, held.size())):
			var cand: String = str(held[_roll_pick("alien_war_tgt", held.size(), year, _i * 1000 + _s)])
			if str(star_polity.get(cand, "")) == src_pid:
				continue                      # not its own systems
			# A system destroyed by our weapons keeps its star_polity entry, which is what stops
			# _seed_generated_factions settling it again — but there is nobody there to conquer,
			# and "taking" it handed the victor a dead civilisation's arsenal.
			if not star_factions.has(cand):
				continue
			if _col_star_set.has(cand):
				continue                      # ours is a separate matter — see _launch_alien_attacks
			var d: float = spos.distance_to(_indexed_pos(cand))
			if d < tgt_d:
				tgt_d = d
				tgt = cand
		if tgt == "" or tgt_d > ALIEN_WAR_REACH_LY:
			continue
		# Whether it succeeds: what each side has built, by the age of its presence.  A young
		# colony is easy prey; an ancient hostile bristling with lasers is not.
		var atk: Dictionary = _alien_infra_at(src, float(year))
		var def: Dictionary = _alien_infra_at(tgt, float(year))
		var atk_str: float = 1.0 + float(atk["lasers"]) + float(atk.get("missiles", 0))
		var def_str: float = 1.0 + float(def["lasers"]) * 2.0   # defending emplacements count double
		if _roll("alien_war_outcome", year, _i) > atk_str / (atk_str + def_str):
			continue                          # the raid is beaten off
		var loser_pid: String = str(star_polity.get(tgt, ""))
		var loser: Dictionary = _factions.get(loser_pid, {})
		var winner: Dictionary = _factions.get(src_pid, {})
		_conquer_system(tgt, src, src_pid)
		# Kept current once it exists: the system moved from the loser to the winner.  It held a
		# living civilisation (the star_factions check above), so it counted for the loser and
		# counts for the winner now — if it moved at all, which needs a winner to move it to
		# (_attach_star_to_polity does nothing without one).
		if not live_held.is_empty() and not winner.is_empty():
			live_held[loser_pid] = int(live_held.get(loser_pid, 0)) - 1
			live_held[src_pid] = int(live_held.get(src_pid, 0)) + 1
		# Only what the player can see is reported: a system they have detected.
		if not _detected_aliens.has(tgt) or winner.is_empty():
			continue
		# On the timeline only a few per tick; in the governments' records, every one.
		var announce: bool = announced < 2
		var loser_known: bool = _faction_known.has(loser_pid)
		# Did that finish the loser off?  Counted only when it is going to be said — it was
		# counted after EVERY successful raid, a scan of every held system each time, and at
		# sixty raids a call over six thousand systems that was most of a late-game frame.
		# One scan per call, the first time it is needed, then kept current above.
		var remaining: int = -1
		if announce or loser_known:
			if live_held.is_empty():
				live_held = _live_systems_by_polity()
			remaining = int(live_held.get(loser_pid, 0))
		_witness(src_pid, "Took %s from %s." % [tgt, str(loser.get("name", "its holders"))])
		if loser_known:
			_chronicle(loser_pid, "Lost %s to %s." % [tgt, str(winner["name"])])
			if remaining == 0:
				_chronicle(loser_pid, "Systems held: 0.")
		if announce:
			announced += 1
			if remaining == 0 and not loser.is_empty():
				_announce("%s is gone" % str(loser["name"]),
					"%s has taken the last system of %s. The %s hold nothing there now." % [
						str(winner["name"]), str(loser["name"]), str(loser["race_name"])],
					"conquest_end_%s_%s" % [loser_pid, year])
			else:
				_announce("A system changes hands",
					"%s has taken %s from %s." % [str(winner["name"]), tgt,
						str(loser.get("name", "its neighbour"))],
					"conquest_%s_%s" % [tgt, year])


## Polity id → how many systems it holds that still have a civilisation in them.  A system our
## weapons emptied keeps its star_polity entry (so it is not resettled) but holds nobody.
func _live_systems_by_polity() -> Dictionary:
	var out: Dictionary = {}
	for star: String in star_polity:
		if star_factions.has(star):
			var pid: String = str(star_polity[star])
			out[pid] = int(out.get(pid, 0)) + 1
	return out


## Civilisations hostile to us fling relativistic kinetic missiles at human worlds.  Each
## hostile system has a small per-year chance to launch at Sol or one of our colonies;
## the missile crosses at RKKV_BETA and is resolved by _check_incoming_attacks on arrival.
func _launch_alien_attacks(dyears: float) -> void:
	if star_factions.is_empty():
		return
	var hostiles: Array = _hostile_systems()   # hostile to us + at war, minus allied
	# Deterrence (MAD): once the player fields civilisation-ending berserker seeds, an aggressor
	# knows any strike invites its own annihilation — so it grows far more cautious, cutting its
	# launch rate.  The larger the player's arsenal, the harder the throttle (down to a floor); it
	# never stops entirely.  Edge-announced so the player understands the lull (and its return).
	var deter_strength: float = _player_deterrent_strength()
	# Held while the stockpile is, whoever is out there: it went with the last hostile too, and
	# the card that said so claimed the stockpile was empty when it was not, then announced it
	# again when the next hostile appeared.
	var deterred: bool = deter_strength > 0.0
	# The moment a hostile has to take the arsenal seriously: it is what cuts their strike rate.
	if deterred and not hostiles.is_empty():
		grant_achievement("deterrence")
	if deterred != _deterrent_active:
		_deterrent_active = deterred
		if deterred:
			_announce("Deterrence established",
				"Berserker stockpile: %d. Hostile strike rate: %d%% of baseline." % [
					_item_stock("Berserker"),
					int(round(_deterrence_mult(deter_strength) * 100.0))],
				"deterrent_on_%s" % year)
		else:
			_announce("Deterrence lapsed",
				"Berserker stockpile: 0. Hostile strike rate: 100% of baseline.",
				"deterrent_off_%s" % year)
	# Hard-cap the number of missiles in flight — this bounds the array, the per-tick
	# resolution work, and the event/timeline spam even when aliens have overrun the map.
	if incoming_attacks.size() >= RKKV_MAX_INFLIGHT:
		return
	if hostiles.is_empty():
		return
	# Each missile targets a specific inhabited WORLD (a strike destroys only that world, not
	# the whole system): Earth, an in-system colony, or an interstellar colony.
	var targets: Array = ["earth"]
	for cp in colonized_planets:
		targets.append(str(cp))
	for cs in colonized_stars:
		targets.append(str(cs))
	# The launch rate is capped so late-game spread (dozens of hostile systems) doesn't
	# multiply into a barrage; and the batch can never overshoot the in-flight ceiling.
	var attackers: float = minf(float(hostiles.size()), RKKV_ATTACKER_CAP)
	# Doctrine is posture, and posture is visible: a civilisation that shoots first is one worth
	# shooting first, while one that has never answered an attack is a cheap target to keep.
	var expected: float = attackers * ALIEN_AGGRESSION_RATE * dyears * DoctrineData.provocation(contact_doctrine) * setup_hostility
	if deterred:
		expected *= _deterrence_mult(deter_strength)   # bigger arsenal → harder throttle (to a floor)
	var count: int = int(expected)
	if _roll("rkkv_count", year) < (expected - float(count)):
		count += 1
	count = mini(count, RKKV_MAX_INFLIGHT - incoming_attacks.size())
	if count <= 0:
		return
	var launched: int = 0
	for _i in range(count):
		var src: String = str(hostiles[_roll_pick("rkkv_src", hostiles.size(), year, _i)])
		var tgt: String = str(targets[_roll_pick("rkkv_tgt", targets.size(), year, _i)])
		# In-system worlds (Earth/colonies) sit at Sol's distance; a colony star's distance is
		# the separation between the two stars (STARS positions are already in light-years).
		var dist: float = _star_distance_ly(src) if PLANET_TYPES.has(tgt) \
			else _star_pos(src).distance_to(_star_pos(tgt))
		if dist <= 0.0:
			dist = _star_distance_ly(src)
		# Weapon choice, gated by what this system still has on hand: orbital lasers are reusable
		# emplacements; missiles and berserker seeds are consumed when fired (tracked in
		# _alien_fired and subtracted from the age-derived stockpile in _alien_infra_at).
		var arsenal: Dictionary = _alien_infra_at(src, float(year))
		var has_laser: bool = int(arsenal["lasers"]) > 0
		var has_missile: bool = int(arsenal["missiles"]) > 0
		var has_berserker: bool = int(arsenal["berserkers"]) > 0
		if not (has_laser or has_missile or has_berserker):
			continue   # out of ammunition and no laser — this hostile stays quiet this tick
		var kind: String = ""
		var roll: float = _roll("rkkv_kind", year, _i)
		if has_laser and roll < 0.40:
			kind = "laser"
		elif has_berserker and roll < 0.55:
			kind = "berserker"
		elif has_missile:
			kind = "missile"
		elif has_laser:
			kind = "laser"
		else:
			kind = "berserker"
		# Expend the munition — lasers fire for free, missiles and berserkers deplete the magazine.
		if kind == "missile" or kind == "berserker":
			var spent: Dictionary = _alien_fired.get(src, {})
			var mkey: String = "missiles" if kind == "missile" else "berserkers"
			spent[mkey] = int(spent.get(mkey, 0)) + 1
			_alien_fired[src] = spent
		var beta: float = 1.0 if kind == "laser" else (0.3 if kind == "berserker" else RKKV_BETA)
		# Shot at by somebody we have never spoken to. The attitude is in the catalogue either
		# way; _known_alignments is whether WE know it, which is the thing the achievement is
		# about — the first you hear of them is the projectile.
		if not _known_alignments.has(src):
			grant_achievement("dark_forest")
		incoming_attacks.append({
			"source": src, "target": tgt, "kind": kind,
			"source_pid": str(star_polity.get(src, "")),   # who fired it, if the star changes hands
			"start_year": float(year), "end_year": float(year) + dist / beta,
		})
		launched += 1
		# Fired at us: an aggression the alliance punishes — unless we struck first.
		_record_aggression(src, "fired %s at %s" % [FactionIntel.weapon_text(kind),
			_body_display_name(tgt) if PLANET_TYPES.has(tgt) else tgt], true)
		# Recorded whoever fired it — see _faction_log.
		_chronicle(str(star_polity.get(src, "")), "%s launched at %s from %s. Arrival due: %s." % [
			FactionIntel.weapon_text(kind),
			_body_display_name(tgt) if PLANET_TYPES.has(tgt) else tgt, src,
			FactionIntel.fmt_year(float(year) + dist / beta)])
	# One throttled "inbound" notice (not one per missile) — impacts are always reported.  What
	# actually left, not what was planned: a source with nothing to fire is skipped above, and a
	# young civilisation's empty magazine reported projectiles that were never launched.
	if launched > 0 and float(year) - _rkkv_notice_year >= RKKV_LAUNCH_NOTICE_GAP:
		_rkkv_notice_year = float(year)
		var note: String = "%d relativistic projectiles are tracked inbound toward human worlds." % launched \
			if launched > 1 else "A relativistic projectile is tracked inbound toward a human world."
		_announce("Relativistic projectiles inbound", note, "rkkv_notice_%s" % year)

## Resolve relativistic missiles whose arrival year has passed.  A colony strike wipes that
## colony out; a Sol strike guts the home population.  Impacts are COALESCED into at most two
## announcements per tick so a fast-forward cluster can't flood the timeline.
func _check_incoming_attacks() -> void:
	if incoming_attacks.is_empty():
		return
	var still: Array = []
	var earth_by: Dictionary = {}        # what struck Earth this tick, and why it was not stopped
	var worlds_lost: Array = []          # in-system + interstellar colonies destroyed this tick
	var lost_by: Array = []              # and what struck each, the same way
	# Taken in the order they arrive, a shot per laser per year of arrival.  A fast-mode frame
	# reaches projectiles spread over millions of years in one pass, and allowing one decision per
	# pass let the array take the first of a salvo and the rest of it, arriving years apart, land
	# together.  The array recharges from the grid between them (_charge_to_year).
	var due: Array = []
	for a in incoming_attacks:
		if float(year) < float(a.get("end_year", INF)):
			still.append(a)
		else:
			due.append(a)
	due.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return float(x.get("end_year", 0.0)) < float(y.get("end_year", 0.0)))
	var asked_year: float = INF          # a warning is up for one arriving this year
	for a in due:
		var arrives: float = floorf(float(a.get("end_year", 0.0)))
		# A warning waits on the player.  What arrives in a later year has not arrived yet as far
		# as the answer is concerned, and waits for it.
		if arrives > asked_year:
			still.append(a)
			continue
		_charge_to_year(arrives)
		# One shot, one kill, and a shot per laser: each laser can be brought to bear on one
		# projectile as it comes in, so a salvo of more than there are lasers, arriving in the
		# same year, gets the rest through.  It was one shot a year whatever the array, so five
		# charged lasers let two of a three-missile salvo land — and in fast mode, where every
		# launch of a frame leaves in the same year, salvos arrive together far more often.
		# An offered attack stays in the list — _on_threat_fire removes it, _on_threat_accept flags
		# it and lets this loop take it next tick — unless a standing order shot it down on the
		# spot, in which case it is simply not carried over; one arriving the same year while the
		# warning is up waits for the answer with it (_raise_strike_threat holds it).  Nothing
		# here erases from incoming_attacks while walking it: that skipped the next projectile,
		# and `still` then put the destroyed one back, to be shot and paid for again every tick.
		var shots_left: bool = _strike_shots_left(arrives) > 0
		if shots_left and _can_intercept(a):
			if _raise_strike_threat(a):
				_spend_strike_shot(arrives)
			else:
				still.append(a)
				if not _pending_threat.is_empty():
					asked_year = arrives
			continue
		var why: String = _why_not_intercepted(a, not shots_left)
		# Remember who fired.  Every doctrine except Appeasement owes this system an answer,
		# and Grim Trigger never stops owing it.
		# Owed by the government that fired it, not by whoever holds the star when it lands: a
		# system taken in the meantime — by a conqueror, or by our own fleet for a client of ours
		# — was being answered for its old holder's shot, and the answer marked us as the one
		# that struck the new government first.
		var atk_src: String = str(a.get("source", ""))
		var fired_by: String = str(a.get("source_pid", star_polity.get(atk_src, "")))
		if atk_src != "" and DoctrineData.answers(contact_doctrine) \
				and str(star_polity.get(atk_src, "")) == fired_by and not _allied_to_us(atk_src):
			_grudges[atk_src] = int(_grudges.get(atk_src, 0)) + 1
		var tgt: String = str(a.get("target", "earth"))
		var by: Dictionary = {"kind": str(a.get("kind", "missile")), "source": atk_src, "why": why}
		if tgt == "earth":
			if not _world_gone(HOME_WORLD) and earth_by.is_empty():
				earth_by = by                         # the home world specifically
		elif colonized_planets.has(tgt):
			# An in-system colony world: all life on it killed, and what it had built with it,
			# or the roster would go on producing and housing people on a sterilised world.
			_clear_world_holdings(tgt)
			worlds_lost.append(tgt)
			lost_by.append(by)
		elif _col_star_set.has(tgt):
			_lose_colony_star(tgt)                    # an interstellar colony world
			worlds_lost.append(tgt)
			lost_by.append(by)
		# else: that world was already gone before impact — the mass strikes empty space.
	var resolved: bool = still.size() != incoming_attacks.size()
	incoming_attacks = still
	if not worlds_lost.is_empty():
		_mark_prod_dirty()   # removed colonies no longer contribute habitat/output

	# An Earth strike destroys all life on Earth.  It ends the RUN only if there was nowhere else
	# — and "somewhere else" means every kind of holding the species has, not just the two lists
	# of individually-simulated worlds this used to consult.  A civilisation spread across six
	# hundred star clusters and a swathe of the galaxy was being declared extinct because the
	# home planet died, which is the exact opposite of the point of having gone.
	# Each card says what struck and why the array did not stop it.  Every one used to read as a
	# relativistic impact, so a laser strike — which nothing can intercept — looked like a missile
	# the array had let through, and a standing order over charged lasers looked ignored.
	if not earth_by.is_empty():
		world_pop["earth"] = 0.0                       # everyone on Earth is killed
		_devastate_home()
		stats["current_population"] = _total_population()
		var elsewhere: int = _holdings_beyond_earth()
		var struck: String = "Earth is struck by %s and sterilised." % _strike_text(earth_by)
		var why_e: String = str(earth_by["why"])
		if elsewhere <= 0:
			trigger_game_over("Relativistic bombardment",
				"%s%s Inhabited worlds: 0." % [struck, "" if why_e == "" else " " + why_e])
		else:
			# Survived, which is the whole achievement: being hit is not the hard part.
			grant_achievement("killing_star")
			_announce("%s — Earth" % _strike_title(str(earth_by["kind"])),
				"%s%s The species endures in %d settled place%s beyond it." % [
					struck, "" if why_e == "" else " " + why_e, elsewhere, "" if elsewhere == 1 else "s"],
				"rkkv_hit_earth_%s" % year)
	if not worlds_lost.is_empty():
		var first: Dictionary = lost_by[0]
		var same: bool = true
		for b: Dictionary in lost_by:
			same = same and str(b["kind"]) == str(first["kind"])
		var desc: String
		if worlds_lost.size() == 1:
			desc = "%s is annihilated by %s." % [_body_display_name(str(worlds_lost[0])), _strike_text(first)]
			if str(first["why"]) != "":
				desc += " " + str(first["why"])
		elif same:
			desc = "%d worlds are annihilated by %s%s." % [worlds_lost.size(),
				_strike_plural(str(first["kind"])),
				", which nothing can intercept" if str(first["kind"]) == "laser" else ""]
		else:
			var lasers: int = 0
			for b: Dictionary in lost_by:
				if str(b["kind"]) == "laser":
					lasers += 1
			desc = "%d worlds are annihilated by strikes%s." % [worlds_lost.size(),
				", %d of them by laser, which nothing can intercept" % lasers if lasers > 0 else ""]
		_announce("%s — colony lost" % _strike_title(str(first["kind"])) if same else "Colonies lost",
			desc, "rkkv_hit_world_%s" % year)
	if resolved:
		_star_map_changed()

## Shots the array still has for projectiles arriving in year `arrives`: one per laser, less those
## already fired at that year's arrivals.  Kept between passes, so one arriving with a warning up
## and offered once it is answered finds the shot the answer spent.
func _strike_shots_left(arrives: float) -> int:
	var spent: int = int(_strike_shots.get("n", 0)) \
		if float(_strike_shots.get("year", -INF)) == arrives else 0
	return _orbital_laser_count() - spent

## A shot fired at a projectile arriving in year `arrives`.
func _spend_strike_shot(arrives: float) -> void:
	if float(_strike_shots.get("year", -INF)) != arrives:
		_strike_shots = {"year": arrives, "n": 0}
	_strike_shots["n"] = int(_strike_shots["n"]) + 1

## The arrival year shots were last fired at, and how many: see _strike_shots_left.  Not saved:
## nor is the warning it lasts across.
var _strike_shots: Dictionary = {}

## Why the array let `a` through, as a sentence for the card that reports what it struck; "" when
## there is nothing to add.  `spent` when every laser had already fired at that year's arrivals.
## Asked as it lands, before anything else spends the energy it names.
func _why_not_intercepted(a: Dictionary, spent: bool) -> String:
	if str(a.get("kind", "missile")) == "laser":
		return "A laser strike arrives with the light that announces it: nothing can intercept one."
	if bool(a.get("no_intercept", false)):
		return "It was let through."
	if not _has_orbital_laser():
		return "No Orbital Laser stood to meet it."
	if spent:
		var n: int = _orbital_laser_count()
		return "The array had already fired at another arriving that year." if n == 1 \
			else "All %d lasers had already fired at others arriving that year." % n
	if _defence_energy() < StarMapPanel.laser_energy(0.0):
		return "The array and the reserve held less than a shot's charge."
	return ""

## What struck, said in a sentence: "a laser strike from Vega".
func _strike_text(by: Dictionary) -> String:
	var what: String
	match str(by.get("kind", "missile")):
		"laser":     what = "a laser strike"
		"berserker": what = "a berserker swarm"
		_:           what = "a relativistic impactor"
	var src: String = str(by.get("source", ""))
	return what if src == "" else "%s from %s" % [what, src]

## The same, several of them.
static func _strike_plural(kind: String) -> String:
	match kind:
		"laser":     return "laser strikes"
		"berserker": return "berserker swarms"
	return "relativistic impacts"

## The same, as a card's title.
static func _strike_title(kind: String) -> String:
	match kind:
		"laser":     return "Laser strike"
		"berserker": return "Berserker swarm"
	return "Relativistic impact"

## A relativistic impact on the home system destroys a chunk of Earth's infrastructure,
## durably lowering its energy/mineral output — and therefore carrying capacity — until the
## player rebuilds.  At least one Biomass Burner is spared so energy can't collapse entirely,
## and what is in orbit is out of the blast: it used to lose its third with the surface, the
## Orbital Lasers with it, and the rest of a salvo then met fewer of them.
func _devastate_home() -> void:
	var built: Array = planet_buildings.get("earth", [])
	if built.is_empty():
		return
	var orbiting: Dictionary = {}
	for b: String in _orbiting_structures("earth"):
		orbiting[b] = true
	var survivors: Array = []
	var kept_burner: bool = false
	var slot: int = 0
	for b in built:
		slot += 1
		if orbiting.has(b):
			survivors.append(b)
		elif b == "Biomass Burner" and not kept_burner:
			survivors.append(b)   # keep one burner (soft-lock guard)
			kept_burner = true
		elif _roll("rkkv_razing", year, slot) < 0.65:   # ~35% of everything else is wiped out
			survivors.append(b)
	planet_buildings["earth"] = survivors
	_mark_prod_dirty("earth")
	_build_ui_dirty = true

# ── Orbital laser ─────────────────────────────────────────────────────────────

## Does any world have an Orbital Laser built?  Gates the firing panel's availability.
func _has_orbital_laser() -> bool:
	for p: String in planet_buildings:
		if _count_building(p, "Orbital Laser") > 0:
			return true
	return false

## Von Neumann berserkers are available once self-replicating industry is researched.
func _has_berserkers() -> bool:
	return ResearchTree.is_unlocked("self_replicating_industry")

## Weighted size of the player's deterrent arsenal.  A civilisation-ending berserker seed is the
## credible existential threat that makes deterrence work, so it takes at least one to arm it; from
## there each berserker counts in full and each stockpiled relativistic missile a fraction, so a
## bigger arsenal deters harder.  Zero (no deterrence) until the first berserker is on hand.
func _player_deterrent_strength() -> float:
	if not _has_berserkers():
		return 0.0
	var berserkers: float = _player_item_count("Berserker")
	if berserkers < 1.0:
		return 0.0
	return berserkers + _player_item_count("Missile") * MISSILE_DETER_WEIGHT

## Hostile aggression multiplier for a given deterrent strength: one unit throttles attacks to
## DETERRENCE_MULT, and each further unit multiplies them down by DETERRENCE_STACK, bottoming out
## at DETERRENCE_FLOOR.  Returns 1.0 (no throttle) when the player has no deterrent.
func _deterrence_mult(strength: float) -> float:
	if strength <= 0.0:
		return 1.0
	return clampf(DETERRENCE_MULT * pow(DETERRENCE_STACK, strength - 1.0), DETERRENCE_FLOOR, 1.0)

## Fire the Orbital Laser at a star system: a light-speed white pulse that crosses the
## distance over the light-travel time, then obliterates whatever force is there.  The energy is
## flat (StarMapPanel.laser_energy).  There is no power setting: a pulse that lands destroys what
## is there however strong it was, so a dearer one bought nothing.
func _on_laser_requested(star_name: String) -> void:
	if game_over or star_name == "" or not _has_orbital_laser():
		return
	if _attack_in_flight(star_name):
		return
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var cost: float = StarMapPanel.laser_energy(dist)
	if ResearchTree.resources.get("energy", 0.0) < cost:
		return
	ResearchTree.resources["energy"] = maxf(0.0,
		float(ResearchTree.resources.get("energy", 0.0)) - cost)
	interstellar_attacks.append({
		"target": star_name, "kind": "laser",
		"start_year": float(year), "end_year": float(year) + dist,   # light speed: 1 ly/yr
	})
	_note_our_hostility(star_name)
	_chronicle_known_at(star_name, "Laser pulse fired at %s. Impact due: %s." % [
		star_name, FactionIntel.fmt_year(float(year) + dist)])
	_announce("Laser Fired",
		"A directed-energy pulse streaks toward %s at the speed of light. Impact in ~%s." % [
			star_name, Units.format_si(dist, "yr")],
		"laser_%s_%s" % [star_name, year])
	refresh_star_map()

## Launch a von Neumann berserker swarm at a star system.  Uses the same speed/accel flight
## model as a colony ship (player dials in max γ and acceleration); cost is its relativistic
## launch energy scaled by the swarm seed's small rest mass.
func _on_berserker_requested(star_name: String, gamma_max: float, accel: float, count: int) -> void:
	if game_over or star_name == "" or not _has_berserkers():
		return
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var plan: Dictionary = StarMapPanel.plan_flight(dist, gamma_max, accel)
	var cost: float = float(plan["energy"]) * StarMapPanel.BERSERKER_MASS_FRAC
	var years: float = float(plan["years"])
	# Launch a salvo: each seed consumes one crafted Berserker + its launch energy.  Stop early
	# if the magazine or the power budget runs out.
	var launched: int = 0
	for _i in range(maxi(1, count)):
		if float(ResearchTree.resources.get("energy", 0.0)) < cost:
			break
		if not _consume_player_item("Berserker", 1.0):
			break   # no crafted berserker seed left
		ResearchTree.resources["energy"] = maxf(0.0,
			float(ResearchTree.resources.get("energy", 0.0)) - cost)
		interstellar_attacks.append({
			"target": star_name, "kind": "berserker",
			"start_year": float(year), "end_year": float(year) + years,
		})
		launched += 1
	if launched == 0:
		return
	_note_our_hostility(star_name)
	_chronicle_known_at(star_name, "%s launched at %s. Arrival due: %s." % [
		FactionIntel.weapon_text("berserker", launched), star_name,
		FactionIntel.fmt_year(float(year) + years)])
	_announce("Berserkers Launched",
		"%d von Neumann berserker seed%s accelerate toward %s at %s. Arrival in ~%s; they will replicate." % [
			launched, "" if launched == 1 else "s", star_name,
			StarMapPanel.fmt_beta(float(plan["peak_gamma"])), Units.format_si(years, "yr")],
		"berserker_%s_%s" % [star_name, year])
	refresh_star_map()

## Relativistic weaponry (player missiles + recon probes) unlock with interstellar flight.
func _has_player_missiles() -> bool:
	return ResearchTree.is_unlocked("relativistic_navigation")

## Fire a relativistic kinetic missile at a star system: crosses at RKKV_BETA and annihilates
## whatever force is there on arrival.  Cost scales with distance² (aiming a relativistic mass
## across light-years is exacting).
## `why` is "" for a salvo the player fired, and "answer" or "first" for one the contact doctrine
## fired on its own: answering a strike, or opening on a civilisation for having been found.  A
## doctrine's salvo leaves Sol like any other, and was announced exactly like one the player had
## ordered, so in a late game the timeline filled with launches nobody remembered making.  It
## now says whose order it was and where to change it.
func _on_missile_requested(star_name: String, gamma_max: float, accel: float, count: int,
		why: String = "") -> void:
	if game_over or star_name == "" or not _has_player_missiles():
		return
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var plan: Dictionary = StarMapPanel.plan_flight(dist, gamma_max, accel)
	var cost: float = float(plan["energy"]) * StarMapPanel.MISSILE_MASS_FRAC
	var years: float = float(plan["years"])
	# Fire a salvo: each missile consumes one crafted Missile + its launch energy, stopping
	# early when the magazine or power budget is exhausted.
	var launched: int = 0
	for _i in range(maxi(1, count)):
		if float(ResearchTree.resources.get("energy", 0.0)) < cost:
			break
		if not _consume_player_item("Missile", 1.0):
			break   # no crafted missile left
		ResearchTree.resources["energy"] = maxf(0.0,
			float(ResearchTree.resources.get("energy", 0.0)) - cost)
		interstellar_attacks.append({
			"target": star_name, "kind": "missile",
			"start_year": float(year), "end_year": float(year) + years,
		})
		launched += 1
	if launched == 0:
		return
	_note_our_hostility(star_name)
	_chronicle_known_at(star_name, "%s launched at %s. Impact due: %s." % [
		FactionIntel.weapon_text("missile", launched), star_name,
		FactionIntel.fmt_year(float(year) + years)])
	var flight: String = "%d relativistic kinetic missile%s accelerate toward %s at %s. Impact in ~%s." % [
		launched, "" if launched == 1 else "s", star_name,
		StarMapPanel.fmt_beta(float(plan["peak_gamma"])), Units.format_si(years, "yr")]
	if why == "":
		_announce("Relativistic missiles launched", flight, "pmissile_%s_%s" % [star_name, year])
	else:
		var dname: String = str(DoctrineData.get_doctrine(contact_doctrine).get("name", contact_doctrine))
		var order: String = ("%s answers the strike from %s." % [dname, star_name]) if why == "answer" \
			else ("%s fires first on a civilisation for having been found." % dname)
		_announce("Doctrine: missiles launched",
			"Standing orders, not a command: %s %s The Contact Doctrine is set in the Automation panel; under Appeasement nothing is fired." % [order, flight],
			"pmissile_%s_%s" % [star_name, year])
	# The player's own launch is drawn at once.  A doctrine can fire at thousands of systems in one
	# tick, and rebuilding an open map for each was a freeze of its own: it is marked, and redrawn once.
	if why == "":
		refresh_star_map()
	else:
		_star_map_changed()

## Interstellar Mission Design builds warships: see ATTACK_FLEET_RESEARCH.
func _has_attack_fleets() -> bool:
	return ResearchTree.is_unlocked(ATTACK_FLEET_RESEARCH)

## Send an attack fleet of `count` crafted warships at a star system, on the colony ship's flight
## model.  Unlike every other weapon it destroys nothing: on arrival it fights the system's lasers
## (StarMapPanel.fleet_defence) and, if it gets through, the system is given a government of its
## own people allied to us (_install_client).  Beaten off, it is lost, and the system is at war
## with us.
## Refused at a colony of ours, at an ally (already on our side), and at a cluster, a volume of
## thousands of stars rather than one government to take.
func _on_fleet_requested(star_name: String, gamma_max: float, accel: float, count: int) -> void:
	if game_over or star_name == "" or not _has_attack_fleets():
		return
	if _col_star_set.has(star_name) or is_cluster(star_name) \
			or str(_diplo_status.get(star_name, "")) == "allied":
		return
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var plan: Dictionary = StarMapPanel.plan_flight(dist, gamma_max, accel)
	var cost: float = float(plan["energy"]) * StarMapPanel.FLEET_MASS_FRAC
	var years: float = float(plan["years"])
	# Each warship is one crafted Warship and its own launch energy, as a missile is; the fleet
	# is as many as the magazine and the reserve allow.
	var launched: int = 0
	for _i in range(maxi(1, count)):
		if _energy_reserve() < cost:
			break
		if not _consume_player_item("Warship", 1.0):
			break
		ResearchTree.resources["energy"] = maxf(0.0, _energy_reserve() - cost)
		interstellar_attacks.append({
			"target": star_name, "kind": "fleet",
			"start_year": float(year), "end_year": float(year) + years,
		})
		launched += 1
	if launched == 0:
		return
	_note_our_hostility(star_name)
	_chronicle_known_at(star_name, "Attack fleet of %s launched at %s. Arrival due: %s." % [
		FactionIntel.weapon_text("fleet", launched), star_name, FactionIntel.fmt_year(float(year) + years)])
	_announce("Attack fleet launched",
		"%s accelerate toward %s at %s. Arrival in ~%s. If they outnumber its defences, it will be taken and given a government allied to us; nothing there is destroyed." % [
			FactionIntel.weapon_text("fleet", launched), star_name,
			StarMapPanel.fmt_beta(float(plan["peak_gamma"])), Units.format_si(years, "yr")],
		"fleet_%s_%s" % [star_name, year])
	refresh_star_map()

## Where a flight launched at a colony left from, as the map needs it: the position recorded at
## launch, or for a flight from a save that predates that, the colony's star looked up once and
## kept.  Empty for a flight from Sol, and for a colony no lookup can place — the map then has
## nowhere to draw it from, which is better than drawing it out of the Sun.
func _mission_origin_pos(m: Dictionary) -> Array:
	var origin: String = str(m.get("origin", ""))
	if origin == "":
		return []
	if not m.has("origin_pos"):
		var s: Dictionary = _star_lookup(origin)
		var p: Vector3 = s["pos"] if s.has("pos") else Vector3.ZERO
		m["origin_pos"] = [p.x, p.y, p.z] if s.has("pos") else []
	return m["origin_pos"]

## Send a lightweight recon probe to a star.  It travels (relativistically) and, on arrival,
## resolves that system's full current infrastructure and alignment — the only way to see past
## the telescope/light-delay fog before you commit a colony ship.
## Carry out the standing doctrine: answer what is owed, and — under Pre-emption — open on
## hostiles merely for having been found.  Retaliation spends real crafted missiles, so a
## doctrine you cannot supply is a doctrine you do not actually have.
## The player committed to a new standing rule.  Switching to a doctrine that never answers
## clears what was owed — you cannot hold a grudge you have renounced acting on.
func _on_doctrine_changed(id: String) -> void:
	contact_doctrine = id
	if not DoctrineData.answers(contact_doctrine):
		_grudges.clear()

## How many of `item` ("Missile", "Berserker" or "Warship") are sent at a system by default.
func weapon_default(item: String) -> int:
	return clampi(int(weapon_defaults.get(item, 1)), 1, WEAPON_DEFAULT_MAX)

## The player set how many of `item` go at a system by default.  Anything but the two weapons
## that are sent in numbers is ignored.
func set_weapon_default(item: String, count: int) -> void:
	if weapon_defaults.has(item):
		weapon_defaults[item] = clampi(count, 1, WEAPON_DEFAULT_MAX)

func _apply_doctrine() -> void:
	if game_over:
		return
	if not DoctrineData.answers(contact_doctrine):
		_grudges.clear()                    # Appeasement: nothing is owed, nothing remembered
		return
	# The doctrine decides whether and when to fire; how many is the player's standing salvo.
	var salvo: int = weapon_default("Missile")
	# What is under fire, gathered once.  Asking _attack_in_flight of every system walked every
	# strike in the air for each, and with ten thousand civilisations found and a strike on its
	# way to each, one year's tick took most of a minute.
	var in_flight: Dictionary = {}
	for a: Dictionary in interstellar_attacks:
		in_flight[str(a.get("target", ""))] = true
	var missiles: float = _player_item_count("Missile")
	# A doctrine missile costs the same at any range: plan_flight prices the cruise speed, and the
	# doctrine always flies at VN_GAMMA.  So one that cannot be paid for here cannot be paid for
	# anywhere, and the doctrine stops at the first rather than paying a star lookup and a flight
	# plan for every system it has found, every tick, to be refused by each.
	var cost: float = float(StarMapPanel.plan_flight(1.0, VN_GAMMA, VN_ACCEL)["energy"]) \
		* StarMapPanel.MISSILE_MASS_FRAC
	# Answer outstanding attacks.
	for src: String in _grudges.keys():
		var owed: int = int(_grudges[src])
		# Nothing is left there to answer: the system has been destroyed since it fired.  An
		# unforgiving doctrine never settles its account, so without this it went on firing
		# salvo after salvo into empty space.
		if owed <= 0 or not star_factions.has(src):
			_grudges.erase(src)
			continue
		if _allied_to_us(src):
			_grudges.erase(src)             # on our side now: the doctrine does not fire on allies
			continue
		if in_flight.has(src):
			continue                        # the answer is already on its way
		if missiles < 1.0 or _energy_reserve() < cost:
			return                          # empty magazine, or no power to send it — the debt stands
		# Refused without a word (nowhere to aim it): nothing was answered, so nothing is settled.
		if not _doctrine_salvo(src, salvo, "answer", in_flight):
			continue
		missiles = _player_item_count("Missile")
		# A forgiving doctrine settles the account; Grim Trigger keeps the debt open for as long
		# as the system exists, so it answers again whenever its last salvo is no longer in
		# flight and the system is still there.
		if DoctrineData.forgives(contact_doctrine):
			_grudges[src] = owed - 1
			if int(_grudges[src]) <= 0:
				_grudges.erase(src)
	# First strike: fire on what has been detected, whether or not it has done anything.
	# Pre-emption aims only at systems hostile to us — an aggressive government friendly to us is
	# not one; Dark Forest at every civilisation but allies.
	if not DoctrineData.strikes_first(contact_doctrine):
		return
	var at_all: bool = DoctrineData.strike_targets(contact_doctrine) == "all"
	# Who is spared, as _allied_to_us decides it: an alliance is with the government, so it covers
	# every system that government holds, not only the one whose standing records it.  Gathered
	# once, because asking _allied_to_us of every system found walks every standing for each.
	var allied: Dictionary = {}
	var allied_polities: Dictionary = {}
	for ally: String in _allied_systems():
		allied[ally] = true
		var pid: String = str(star_polity.get(ally, ""))
		if pid != "":
			allied_polities[pid] = true
	for star: String in _detected_aliens:
		if not star_factions.has(star):
			continue                        # already gone
		var hostile: bool = _hostile_to_us(star)
		if not hostile and not at_all:
			continue
		if allied.has(star) or allied_polities.has(str(star_polity.get(star, ""))):
			continue                        # an ally is never a first-strike target
		if _grudges.has(star) or in_flight.has(star):
			continue                        # already being answered, or a strike is on its way
		if missiles < 1.0 or _energy_reserve() < cost:
			return
		if not _doctrine_salvo(star, salvo, "first", in_flight):
			continue
		missiles = _player_item_count("Missile")
		# Striking a civilisation not hostile to us is a declaration of war: it will not trade or ally.
		# Only recorded if the missile actually left (the launch can fail for lack of energy).
		if not hostile:
			_diplo_status[star] = "war"
			_chronicle_known_at(star, "Standing set to war with %s: first strike under %s." % [
				star, str(DoctrineData.get_doctrine(contact_doctrine).get("name", contact_doctrine))])

## The energy reserve, as a launch reads it.
func _energy_reserve() -> float:
	return float(ResearchTree.resources.get("energy", 0.0))

## The doctrine's salvo at `star`, fired for `why` ("answer" or "first"); true if any of it left,
## which is then recorded in `in_flight`.
func _doctrine_salvo(star: String, salvo: int, why: String, in_flight: Dictionary) -> bool:
	var before: int = interstellar_attacks.size()
	_on_missile_requested(star, VN_GAMMA, VN_ACCEL, salvo, why)
	if interstellar_attacks.size() == before:
		return false
	in_flight[star] = true
	return true

# ── Third-party punishment ────────────────────────────────────────────────────
#
# A norm is only as good as what happens to whoever breaks it, and the party wronged is not the
# only one who can make something happen.  Our allies punish an aggression against the alliance —
# against us, or against one of them — by striking the system that committed it, and keep striking
# until a strike gets through.  The game the doctrine plays is two-sided; this is the third side.
#
# Everything here is light-delayed: an ally acts on an aggression once its light has reached them,
# and learns its strike was stopped once that light has come back.  The nearest ally that has seen
# the act is the one that fires, so a far-flung alliance answers slowly and a close one quickly.

## The government a star belongs to, for who-struck-first: its polity, or the star itself.
func _hostility_key(star: String) -> String:
	var pid: String = str(star_polity.get(star, ""))
	return pid if pid != "" else star

## We fired on `star`, or declared war on it.  Recorded for its government, and only if nobody has
## struck first yet: if it struck us first, ours is the answer and the record already says so.
func _note_our_hostility(star: String) -> void:
	if star == "" or is_cluster(star):
		return
	var k: String = _hostility_key(star)
	if not _first_hostile.has(k):
		_first_hostile[k] = "us"

## Every system allied with us that still stands.
func _allied_systems() -> Array:
	var out: Array = []
	for star: String in _diplo_status:
		if str(_diplo_status[star]) == "allied" and star_factions.has(star):
			out.append(star)
	return out

## Whether `star`'s government is allied with us, at this star or at any other it holds: the
## standing is recorded per star, and an alliance is with the government.
func _allied_to_us(star: String) -> bool:
	if str(_diplo_status.get(star, "")) == "allied":
		return true
	var pid: String = str(star_polity.get(star, ""))
	if pid == "":
		return false
	for s2: String in _allied_systems():
		if str(star_polity.get(s2, "")) == pid:
			return true
	return false

## The alliance, as far as `offender` is concerned: every ally (`allied`, from _allied_systems,
## when the caller already has it) that is not of the offender's own government.  A government
## does not punish itself.
func _punishers_of(offender: String, allied: Variant = null) -> Array:
	var opid: String = str(star_polity.get(offender, ""))
	var out: Array = []
	for star: String in (allied if allied != null else _allied_systems()):
		if opid != "" and str(star_polity.get(star, "")) == opid:
			continue
		out.append(star)
	return out

## An aggression against the alliance: `src` did `what`.  `against_us` is a weapon fired at a human
## world, and is only an aggression if we did not strike its government first — answering us is
## not.  Taking an allied system is an aggression whoever struck whom.
##
## Opened only while there is an alliance to punish it; an account already open counts the act
## and waits on the strike already owed.
func _record_aggression(src: String, what: String, against_us: bool) -> void:
	if src == "" or not star_factions.has(src):
		return
	# One ally against another is not the alliance's to punish: it would have the rest strike
	# and wipe out a system that is on our side.  A government can be aggressive and our friend.
	if _allied_to_us(src):
		return
	if against_us:
		var k: String = _hostility_key(src)
		if str(_first_hostile.get(k, "them")) == "us":
			return                          # we started it: this is its answer
		_first_hostile[k] = "them"
	if _punish_owed.has(src):
		var rec: Dictionary = _punish_owed[src]
		rec["acts"] = int(rec.get("acts", 1)) + 1
		return
	var allies: Array = _punishers_of(src)
	if allies.is_empty():
		return
	_punish_owed[src] = {"year": float(year), "act": what, "acts": 1, "attempts": 0,
		"next": float(year)}
	_chronicle_known_at(src, "%s %s. The alliance will punish it." % [src, what])
	_announce("The alliance will answer %s" % src,
		"%s %s. Our allies (%d system%s) will strike it until it has been punished: each acts once the light of it reaches them, and the nearest to have seen it fires." % [
			src, what, allies.size(), "" if allies.size() == 1 else "s"],
		"punish_owed_%s_%s" % [src, year], {"star": src})

## The chance the target's lasers stop one punitive strike.
static func _allied_intercept_chance(lasers: int) -> float:
	var l: float = maxf(float(lasers), 0.0)
	return l / (l + PUNISH_DEFENCE_HALF)

## Act on what is owed: for each offender not already under fire, the nearest ally that has seen
## the act launches a strike at it.
func _apply_alliance_punishment() -> void:
	if game_over or _punish_owed.is_empty():
		return
	var under_fire: Dictionary = {}
	for a: Dictionary in allied_strikes:
		under_fire[str(a.get("target", ""))] = true
	var acted: int = 0
	var launched: bool = false
	var allied: Array = _allied_systems()   # once: every account below is weighed against it
	for off: String in _punish_owed.keys():
		if not star_factions.has(off):
			_close_punishment(off, "gone")   # removed by somebody else: there is nothing to punish
			continue
		if _allied_to_us(off):
			_close_punishment(off, "allied") # it has joined us since: the alliance does not strike its own
			continue
		if under_fire.has(off):
			continue                        # the strike owed is on its way
		var rec: Dictionary = _punish_owed[off]
		if float(year) < float(rec.get("next", 0.0)):
			continue                        # the last one was stopped, and they do not know yet
		if allied_strikes.size() >= PUNISH_MAX_INFLIGHT or acted >= PUNISH_PER_CALL:
			break
		var opos: Vector3 = _star_pos(off)
		var by: String = ""
		var by_d: float = INF
		for ally: String in _punishers_of(off, allied):
			var d: float = opos.distance_to(_star_pos(ally))
			if float(year) < float(rec.get("year", year)) + d:
				continue                    # its light has not reached them yet
			if d < by_d:
				by = ally
				by_d = d
		if by == "":
			continue                        # nobody has seen it yet, or the alliance is gone
		acted += 1
		var due: float = float(year) + by_d / RKKV_BETA
		allied_strikes.append({"by": by, "target": off, "start_year": float(year), "end_year": due})
		rec["attempts"] = int(rec.get("attempts", 0)) + 1
		launched = true
		_chronicle_known_at(off, "Allied strike launched at %s from %s, to punish it. Impact due: %s." % [
			off, by, FactionIntel.fmt_year(due)])
		_chronicle_known_at(by, "%s launched a strike at %s, to punish it for an aggression against the alliance." % [by, off])
		_announce("Allied strike launched",
			"%s fires on %s to punish it: %s %s. Impact in ~%s.%s" % [by, off, off,
				str(rec.get("act", "attacked the alliance")), Units.format_si(due - float(year), "yr"),
				"" if int(rec["attempts"]) == 1 else " Attempt %d." % int(rec["attempts"])],
			"punish_launch_%s_%s" % [off, year], {"star": off})
	if launched:
		_star_map_changed()

## Allied strikes arriving.  The target's lasers get one shot at each; one that gets through removes
## the civilisation there and settles the account, one that is stopped leaves it open until the
## sender learns of it — then the alliance tries again.
func _check_allied_strikes() -> void:
	if allied_strikes.is_empty():
		return
	var still: Array = []
	var changed: bool = false
	for a: Dictionary in allied_strikes:
		var due: float = float(a.get("end_year", INF))
		if float(year) < due:
			still.append(a)
			continue
		changed = true
		var t: String = str(a.get("target", ""))
		var by: String = str(a.get("by", ""))
		# Nobody there, or nobody owing: the account was settled while this was in flight, and
		# whoever has settled the empty system since did nothing to the alliance.
		if not star_factions.has(t) or not _punish_owed.has(t):
			_close_punishment(t, "gone")
			continue
		var lasers: int = int(_alien_infra_at(t, due)["lasers"])
		if _roll("allied_intercept", int(due), t.hash()) < _allied_intercept_chance(lasers):
			var heard: float = due + _star_pos(t).distance_to(_star_pos(by))
			if _punish_owed.has(t):
				(_punish_owed[t] as Dictionary)["next"] = heard
			_chronicle_known_at(t, "The allied strike from %s was stopped by the lasers at %s." % [by, t])
			_announce("Allied strike stopped",
				"The lasers at %s stop the strike from %s. The alliance will try again once word of it reaches %s, in ~%s." % [
					t, by, by, Units.format_si(maxf(heard - float(year), 0.0), "yr")],
				"punish_stopped_%s_%s" % [t, year], {"star": t})
			continue
		var what: String = str((_punish_owed.get(t, {}) as Dictionary).get("act", "attacked the alliance"))
		_chronicle_known_at(t, "Allied strike from %s reached %s. Civilisation at %s removed: punished for an aggression against the alliance." % [by, t, t])
		_close_punishment(t, "punished", by, what)   # before the wipe, which would close it as "gone"
		_wipe_system(t)
	allied_strikes = still
	if changed:
		_star_map_changed()

## Settle an account: `how` is "punished" (an allied strike from `by` got through), "gone" (the
## system was removed some other way, and there is no one left to punish) or "taken" (another
## government conquered it, and the one that committed the aggression no longer holds it).
func _close_punishment(off: String, how: String, by: String = "", what: String = "") -> void:
	if not _punish_owed.has(off):
		return
	var rec: Dictionary = _punish_owed[off]
	_punish_owed.erase(off)
	if how == "punished":
		var n: int = int(rec.get("attempts", 1))
		_announce("Punished: %s" % off,
			"The allied strike from %s reaches %s, which %s. The civilisation there is gone and the alliance stands down%s." % [
				by, off, what, "" if n <= 1 else ", after %d strikes" % n],
			"punish_done_%s_%s" % [off, year], {"star": off})
	elif how == "taken":
		_chronicle_known_at(off, "The alliance stands down at %s: the government that attacked it no longer holds the system." % off)
	elif how == "allied":
		_chronicle_known_at(off, "The alliance stands down at %s: it is allied with us now." % off)
	else:
		_chronicle_known_at(off, "The alliance stands down: nobody is left at %s to punish." % off)

## Seed a star with a crafted von Neumann Probe.  This replaces the old automation toggle: the
## fleet is no longer a switch you flip but an object you build, launch, and then cannot recall
## — on arrival it colonises and assembles fresh probes that leave on their own.
## `doctrine` is recorded with the orders and read by nothing: how anyone found is treated is the
## Contact Doctrine's (_apply_doctrine).  Left as a parameter for the callers that pass one.
func _on_vn_probe_requested(star_name: String, gamma_max: float, accel: float,
		mission: String = DoctrineData.DEFAULT_MISSION, doctrine: String = "") -> void:
	if doctrine == "":
		doctrine = contact_doctrine
	if game_over or star_name == "" or _col_star_set.has(star_name):
		return
	# Only a mission that CLAIMS the system is refused.  A surveyor or a relay threatens nobody,
	# and putting one in a neighbour's sky is how you learn anything about them at all.
	if _star_known_occupied(star_name) and DoctrineData.mission_claims(mission):
		_announce("Target already inhabited",
			"%s holds a civilisation. Colonisation probe not launched: target system is inhabited. Recon and relay probes may still be sent." % star_name,
			"occupied_seed_%s" % star_name)
		return
	if _player_item_count("VNProbe") < 1.0:
		return
	for m in interstellar_missions:
		if str(m.get("target", "")) == star_name:
			return                      # already en route
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var plan: Dictionary = StarMapPanel.plan_flight(dist, gamma_max, accel)
	var cost: float = float(plan["energy"]) * DoctrineData.mission_mass_frac(mission)
	if float(ResearchTree.resources.get("energy", 0.0)) < cost:
		return
	if not _consume_player_item("VNProbe", 1.0):
		return
	ResearchTree.resources["energy"] = maxf(0.0,
		float(ResearchTree.resources.get("energy", 0.0)) - cost)
	var years: float = float(plan["years"])
	interstellar_missions.append({
		"target": star_name, "vn": true,
		"lost": not _flight_survives(dist, float(plan.get("peak_gamma", gamma_max)),
			star_name, year, "vn"),
		# Orders travel with the probe — and into every probe it builds.
		"mission": mission, "doctrine": doctrine,
		"start_year": float(year), "end_year": float(year) + years,
		"accel_time_frac": float(plan.get("accel_time_frac", 0.5)),
		"accel_dist_frac": float(plan.get("accel_dist_frac", 0.5)),
		"speed_c": float(plan.get("speed_c", 0.1)),
	})
	# _on_vn_probe_requested builds the mission itself and does NOT go through _vn_launch, so
	# the hook there does not cover the probe the player sends by hand — which is the one the
	# achievement is named for. Both paths grant it; grant_achievement is idempotent.
	grant_achievement("we_are_bob")
	var mi: Dictionary = DoctrineData.get_mission(mission)
	_announce("von Neumann probe away",
		"A self-replicating seed departs for %s under %s orders. %s" % [
			star_name, str(mi["name"]).to_lower(), str(mi["desc"])],
		"vn_launch_%s_%s" % [star_name, year])
	refresh_star_map()

func _on_probe_requested(star_name: String, gamma_max: float, accel: float) -> void:
	if game_over or star_name == "" or not _has_player_missiles():
		return
	if _infra_probed.has(star_name):
		return
	for m in probe_missions:
		if str(m.get("target", "")) == star_name:
			return   # one probe per target at a time
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	var plan: Dictionary = StarMapPanel.plan_flight(dist, gamma_max, accel)
	var cost: float = float(plan["energy"]) * StarMapPanel.PROBE_MASS_FRAC
	if ResearchTree.resources.get("energy", 0.0) < cost:
		return
	ResearchTree.resources["energy"] = maxf(0.0,
		float(ResearchTree.resources.get("energy", 0.0)) - cost)
	var years: float = float(plan["years"])
	probe_missions.append({
		"target": star_name, "start_year": float(year), "end_year": float(year) + years,
		"lost": not _flight_survives(dist, float(plan.get("peak_gamma", gamma_max)),
			star_name, year, "probe"),
		"accel_time_frac": float(plan.get("accel_time_frac", 0.5)),
		"accel_dist_frac": float(plan.get("accel_dist_frac", 0.5)),
	})
	_announce("Recon probe launched",
		"A lightweight probe departs Sol for %s. Arrival in ~%s; it will resolve the system's full state." % [
			star_name, Units.format_si(years, "yr")],
		"probe_%s_%s" % [star_name, year])
	refresh_star_map()

## Resolve probes that have arrived: full current intel on their target (overrides the
## telescope/light-delay limit for that system henceforth).
func _check_probe_arrivals() -> void:
	if probe_missions.is_empty():
		return
	var still: Array = []
	for m in probe_missions:
		if float(year) >= float(m.get("end_year", INF)):
			var t: String = str(m.get("target", ""))
			if bool(m.get("lost", false)):
				_announce_flight_lost(t, true)
				continue       # no intel: the system is exactly as unknown as before
			_infra_probed[t] = true
			_settle_generated_civ(_star_lookup(t))   # see _settle_generated_civ
			if star_factions.has(t):
				_note_detected(t, "Probe arrived at %s (%.1f ly)." % [t, _star_distance_ly(t)])
				_reveal_alignment(t)
				_announce("Probe report — %s" % t,
					"The probe resolves %s. Its government is %s. Full infrastructure recorded." % [
						t, _traits_text(t)],
					"probe_report_%s_%s" % [t, year])
			else:
				_announce("Probe report — %s" % t,
					"The probe resolves %s: no civilisation present." % t,
					"probe_report_%s_%s" % [t, year])
		else:
			still.append(m)
	probe_missions = still
	_star_map_changed()

## Transmit a message to a detected alien system.  It (and any reply) travel at light speed,
## so the outcome resolves after a round trip of 2×distance years.
func _on_message_requested(star_name: String, kind: String) -> void:
	if game_over or star_name == "" or not _detected_aliens.has(star_name) or not star_factions.has(star_name):
		return
	for m in outgoing_messages:
		if str(m.get("target", "")) == star_name:
			return   # a message is already in transit to this system
	var dist: float = _star_distance_ly(star_name)
	if dist <= 0.0:
		return
	if kind != "war":
		if ResearchTree.resources.get("energy", 0.0) < MSG_ALLY_ENERGY:
			return
		ResearchTree.resources["energy"] = maxf(0.0,
			float(ResearchTree.resources.get("energy", 0.0)) - MSG_ALLY_ENERGY)
	outgoing_messages.append({
		"target": star_name, "kind": kind,
		"start_year": float(year), "end_year": float(year) + 2.0 * dist,   # there and back
	})
	if kind == "war":
		_note_our_hostility(star_name)      # a declaration of war is striking first in words
	_chronicle_known_at(star_name, "%s sent to %s. Reply due: %s." % [
		str(MESSAGE_NAMES.get(kind, kind.capitalize())), star_name,
		FactionIntel.fmt_year(float(year) + 2.0 * dist)])
	_announce("Transmission sent",
		"%s message dispatched to %s (%.1f ly). A reply, if any, returns in ~%s." % [
			kind.capitalize(), star_name, dist, Units.format_si(2.0 * dist, "yr")],
		"msg_%s_%s_%s" % [kind, star_name, year])
	refresh_star_map()

## Resolve message round-trips whose reply has arrived.
func _check_message_arrivals() -> void:
	if outgoing_messages.is_empty():
		return
	var still: Array = []
	for m in outgoing_messages:
		# A consignment to a colony of ours is settled when it gets there, halfway round.
		if bool(m.get("own", false)) and not bool(m.get("delivered", false)) \
				and float(year) >= 0.5 * (float(m.get("start_year", 0.0)) + float(m.get("end_year", INF))):
			_deliver_consignment(m)
		if float(year) >= float(m.get("end_year", INF)):
			if str(m.get("kind", "")) == "trade" and (m as Dictionary).has("offer"):
				_resolve_trade(m)
			else:
				_resolve_message(str(m.get("target", "")), str(m.get("kind", "contact")))
		else:
			still.append(m)
	outgoing_messages = still
	_star_map_changed()

## A consignment to one of our own colonies reaching it, one light-crossing after it was sent.
##
## This is where it is settled, not when the reply gets home: the colony takes what is sent and
## fills the request from its stores as they are on the day the ship arrives, and its loyalty
## answers then.  Settled at the reply, a whole crossing late, the colony was supplied by a ship
## that had not reached it, and one that seceded after the goods had landed sent them back.
##
## Both halves move for real: what was escrowed at home is unloaded into the colony's own store,
## and what was asked for comes out of that store and starts home.  A colony that has spent the
## intervening centuries shipping its stock elsewhere simply has less than it did, and the
## request is filled as far as it goes — refusing outright would be stranger, because nobody
## over there decided anything.
func _deliver_consignment(m: Dictionary) -> void:
	m["delivered"] = true
	var star: String = str(m.get("target", ""))
	if not is_own_colony(star):
		m["landed"] = false
		m["refused_by"] = "seceded" if _seceded.has(star) else "gone"
		return
	m["landed"] = true
	var offer: Dictionary = m.get("offer", {})
	for k: String in offer:
		_add_stockpile(k, float(offer[k]), star)
	# And somebody at home still cares, which the far end can tell — see _supply_allegiance.  Only
	# for something that arrived: a ship that came only to collect is not a supply run.
	if not offer.is_empty():
		_supply_allegiance(star)
	var got: Dictionary = {}
	var short: Dictionary = {}
	var inv: Dictionary = _planet_inv(star)
	var request: Dictionary = m.get("request", {})
	for k: String in request:
		var want: float = float(request[k])
		if k in GLOBAL_POOLS:
			# Energy and science are one pool for the whole civilisation — there is nothing to
			# carry and nothing to be short of, so these are simply not shipped.
			continue
		var have: float = float(inv.get(k, 0.0))
		var take: float = minf(want, have)
		if take > 0.0:
			_deduct_stockpile(k, take, star)
			got[k] = take
		if take < want - 1.0:
			short[k] = want - take
	m["got"] = got
	m["short"] = short


## The reply to a consignment to one of our own colonies, home: what it sent back is unloaded at
## `world`, or, if the ship found the colony gone or no longer ours, what was sent comes back.
func _resolve_own_colony_trade(m: Dictionary, star: String, world: String, where: String,
		offer: Dictionary, _request: Dictionary) -> void:
	if not bool(m.get("delivered", false)):
		_deliver_consignment(m)        # a save from before the crossing was settled on arrival
	if not bool(m.get("landed", false)):
		_trade_transfer(offer, world)
		if str(m.get("refused_by", "")) == "seceded":
			_announce("Consignment refused at %s" % star,
				"The consignment to %s came back: it has declared independence and takes no consignments from us. Returned to %s: %s." % [
					star, where, TradeData.bundle_text(offer)],
				"ship_lost_%s_%s" % [star, year])
		else:
			_announce("Nothing left at %s" % star,
				"The consignment to %s came back: the colony is gone. Returned to %s: %s." % [
					star, where, TradeData.bundle_text(offer)],
				"ship_lost_%s_%s" % [star, year])
		return
	var got: Dictionary = m.get("got", {})
	var short: Dictionary = m.get("short", {})
	_trade_transfer(got, world)
	var text: String = TradeData.bundle_text(got) if not got.is_empty() else "nothing"
	var tail: String = ""
	if not short.is_empty():
		tail = " %s could not fill the rest (%s) — it has been mining for itself, not for us." % [
			star, TradeData.bundle_text(short)]
	_announce("Consignment from %s" % star,
		"Received at %s: %s. Delivered to the colony: %s.%s" % [
			where, text, TradeData.bundle_text(offer), tail],
		"ship_%s_%s" % [star, year])


## Apply a diplomatic reply, by how the system's government regards us (Polities.ATTITUDES): a
## friendly one accepts alliance and trade, a neutral one trades and allies only once trading, an
## unfriendly one declines both; a hostile one rebuffs (and an overture to it turns it openly to
## war).  Its temperament does not enter into it.  Any contact reveals both.
func _resolve_message(star: String, kind: String) -> void:
	if not star_factions.has(star):
		return   # the system is gone
	_reveal_alignment(star)
	var att: String = _attitude_of(star)
	match kind:
		"contact":
			if _diplo_status.get(star, "") == "":
				_diplo_status[star] = "contact"
			_chronicle_known_at(star, "Reply from %s: contact acknowledged." % star)
			_announce("Reply from %s" % star,
				"Contact established. %s is %s." % [star, _traits_text(star)],
				"reply_%s_%s" % [star, year])
		"ally":
			# Who accepts depends on attitude: a friendly system allies with us, a neutral one
			# only once it already trades with us, an unfriendly one never — and a hostile one
			# takes the overture as an opening and goes to war.  Any system we have struck, or
			# declared war on, is at war with us and will neither trade nor ally (doctrine.gd);
			# TradeData.assess refuses a trade on the same status.
			var standing: String = str(_diplo_status.get(star, ""))
			if att == "hostile":
				_diplo_status[star] = "war"
				_chronicle_known_at(star, "Reply from %s: overture rebuffed. Standing: at war." % star)
				_announce("Reply from %s" % star,
					"%s rebuffs the overture and turns openly hostile." % star, "reply_%s_%s" % [star, year])
			elif standing == "war":
				_chronicle_known_at(star, "Reply from %s: alliance refused. Standing: at war." % star)
				_announce("Reply from %s" % star,
					"%s refuses: the two civilisations are at war." % star, "reply_%s_%s" % [star, year])
			elif standing == "allied":
				# An overture to an ally — a second one sent before the first was answered, or one
				# sent since.  A neutral ally is no longer "trading", so this fell to the refusal
				# below and the reply said it declined an alliance it is in.
				_chronicle_known_at(star, "Reply from %s: the alliance stands." % star)
				_announce("Reply from %s" % star, "%s reaffirms the alliance." % star, "reply_%s_%s" % [star, year])
			elif att == "friendly" or (att == "neutral" and standing == "trading"):
				_diplo_status[star] = "allied"
				_chronicle_known_at(star, "Reply from %s: alliance accepted." % star)
				_announce("Reply from %s" % star, "%s accepts an alliance." % star, "reply_%s_%s" % [star, year])
			else:
				# Declined, not resented: the standing is what it was, or contact if there was none.
				if standing == "":
					_diplo_status[star] = "contact"
				var why: String = "it takes no side with a civilisation it does not yet trade with" \
					if att == "neutral" else "it wants nothing to do with us beyond what it must"
				_chronicle_known_at(star, "Reply from %s: alliance declined (%s toward us). Standing: %s." % [
					star, att, FactionIntel.standing_label(str(_diplo_status[star])).to_lower()])
				_announce("Reply from %s" % star,
					"%s declines the alliance: %s." % [star, why], "reply_%s_%s" % [star, year])
		"trade":
			# A fixed-cache trade message, from saves made before trade proposals existed (a
			# proposal carries an "offer" and is resolved by _resolve_trade instead).  A neutral
			# system takes it as a friendly one does; an unfriendly one wants better terms than a
			# fixed cache, and refuses.
			var trades: bool = att == "friendly" or att == "neutral"
			if trades and str(_diplo_status.get(star, "")) == "war":
				_chronicle_known_at(star, "Reply from %s: trade refused. Standing: at war." % star)
				_announce("Reply from %s" % star,
					"%s refuses: the two civilisations are at war." % star, "reply_%s_%s" % [star, year])
			elif trades:
				if _diplo_status.get(star, "") != "allied":
					_diplo_status[star] = "trading"
				ResearchTree.resources["science"]  = float(ResearchTree.resources.get("science", 0.0)) + 5.0e12
				ResearchTree.resources["energy"]    = float(ResearchTree.resources.get("energy", 0.0)) + 2.0e9
				ResearchTree.resources["minerals"]  = float(ResearchTree.resources.get("minerals", 0.0)) + 5.0e8
				_chronicle_known_at(star, "Reply from %s: trade accepted." % star)
				_announce("Reply from %s" % star,
					"%s agrees to trade. A cache of science, energy, and materials is received." % star,
					"reply_%s_%s" % [star, year])
			else:
				_chronicle_known_at(star, "Reply from %s: trade refused." % star)
				_announce("Reply from %s" % star, "%s refuses to trade." % star, "reply_%s_%s" % [star, year])
		"war":
			_diplo_status[star] = "war"
			_chronicle_known_at(star, "Reply from %s: declaration of war received. Standing: at war." % star)
			_announce("Reply from %s" % star,
				"%s registers your declaration of war." % star, "reply_%s_%s" % [star, year])

# ── Interstellar trade ────────────────────────────────────────────────────────
# A proposal is composed in the trade panel (trade_panel.gd), valued and judged by TradeData, and
# travels like any other message: out at light speed, reply back at light speed.  The goods offered
# are taken into escrow when it is sent, so they cannot be spent while the answer is on its way;
# acceptance releases the request, refusal returns the offer.

## Worlds a trade can go through: every inhabited world in the Sol system — each keeps its own
## inventory.  [display name, id] pairs, home first.  A world that has gone, Earth included, is
## left out, so no proposal is sent from or landed at a disassembled Earth.
func _trade_worlds() -> Array:
	var out: Array = []
	for w in ([HOME_WORLD] as Array) + colonized_planets:
		var id: String = str(w)
		if not _world_gone(id):
			out.append([_body_display_name(id), id])
	return out

## What can be offered from `world`: every priced good held there, plus the civilisation-wide
## energy and science reserves.  key → amount.
func trade_holdings(world: String) -> Dictionary:
	var vals: Dictionary = TradeData.values(self)
	var out: Dictionary = {
		"energy":  float(ResearchTree.resources.get("energy", 0.0)),
		"science": float(ResearchTree.resources.get("science", 0.0)),
	}
	var inv: Dictionary = _planet_inv(world)
	for k: String in inv:
		if float(inv[k]) > 0.0 and vals.has(k):
			out[k] = float(inv[k])
	return out

## What the trade panel shows about a partner — what this civilisation KNOWS: its attitude to us
## only if contact has revealed it, and a supply capacity read from light-delayed intel.
func trade_context(star: String) -> Dictionary:
	var dist: float = _star_distance_ly(star)
	# This system's intel alone: the panel asks again while it is open, and building every
	# detected system's to read one was the whole of the cost.
	var intel: Dictionary = {}
	if star_factions.has(star) and _detected_aliens.has(star):
		intel = _alien_intel_for(star, _telescope_power(), dist)
	var in_transit: bool = false
	for m in outgoing_messages:
		if str((m as Dictionary).get("target", "")) == star:
			in_transit = true
	# Ours as far as Sol knows: a colony that has seceded is still ours here until the word
	# arrives, as the map draws it.  Judged on the truth, the panel opened on our own colony as a
	# trade with an unknown alien and gave away the secession before its news had landed.
	var ours: bool = _believed_colony(star)
	return {
		"star":          star,
		"dist_ly":       dist,
		"reply_years":   2.0 * dist,
		"attitude":      "ours" if ours else str(intel.get("attitude", "unknown")),
		"status":        "own colony" if ours else str(_diplo_status.get(star, "")),
		# What a colony of ours can supply is what it is actually holding, not a figure derived
		# from how developed it looks: this civilisation can see into its own stores.
		"capacity":      TradeData.capacity(colony_maturity(star)) if ours \
			else TradeData.capacity(float(intel.get("dyson", 0.0))),
		"own_colony":    ours,
		"holdings":      _planet_inv(star).duplicate() if ours else {},
		"in_transit":    in_transit,
		"transmit_cost": MSG_ALLY_ENERGY,
		"worlds":        _trade_worlds(),
		"values":        TradeData.values(self),
	}

## Why `offer` cannot be shipped to `star` as a consignment to a colony of ours, or "".  The
## trade panel shuts Send on the same answer.
func own_consignment_refusal(star: String, offer: Dictionary) -> String:
	if not _believed_colony(star):
		return ""
	var pooled: Array = []
	for k: String in offer:
		if k in GLOBAL_POOLS and float(offer[k]) > 0.0:
			pooled.append(TradeData.display_name(k))
	if pooled.is_empty():
		return ""
	return "%s %s shared by the whole civilisation: there is nothing to ship to a colony of ours." % [
		" and ".join(pooled), "is" if pooled.size() == 1 else "are"]

## Energy a proposal's goods cost to move, both ways.  Mass costs energy to move, and a
## consignment to our own colony is mostly mass.  Both directions are paid up front: the far end
## cannot be asked to find the energy, because by the time it hears the request this
## civilisation may not be in a position to send any.
##
## propose_trade charges this and the trade panel gates Send on it, so the panel cannot offer a
## proposal the send then refuses.
func trade_freight(star: String, offer: Dictionary, request: Dictionary) -> float:
	return consignment_energy(star, offer) + consignment_energy(star, request)

## Send a trade proposal.  Returns "" on success, or why it could not be sent.  The panel checks
## the same things first; this is the authority, so nothing is spent unless every check passes.
func propose_trade(star: String, world: String, offer: Dictionary, request: Dictionary) -> String:
	if game_over:
		return "The run has ended."
	if not _believed_colony(star) \
			and (not star_factions.has(star) or not _detected_aliens.has(star)):
		return "No known civilisation at %s." % star
	for m in outgoing_messages:
		if str((m as Dictionary).get("target", "")) == star:
			return "A message to %s is already in transit." % star
	var world_ok: bool = false
	for w: Array in _trade_worlds():
		if str(w[1]) == world:
			world_ok = true
	if not world_ok:
		return "%s is not a world that can trade." % _body_display_name(world)
	if offer.is_empty() and request.is_empty():
		return "The proposal is empty."
	# Energy, science and minerals are pools the whole civilisation shares (GLOBAL_POOLS): there
	# is nothing to carry to a colony of ours, and what was "delivered" landed straight back in
	# the pool it left — a free supply run that bought the colony's loyalty for the price of the
	# transmission.
	var own_bad: String = own_consignment_refusal(star, offer)
	if own_bad != "":
		return own_bad
	var vals: Dictionary = TradeData.values(self)
	var clean_offer: Dictionary = {}
	var clean_request: Dictionary = {}
	for k: String in offer:
		if float(offer[k]) > 0.0 and vals.has(k):
			clean_offer[k] = float(offer[k])
	for k: String in request:
		if float(request[k]) > 0.0 and vals.has(k):
			clean_request[k] = float(request[k])
	# Everything offered must be on hand, and the transmission paid for on top of any energy offered.
	var have: Dictionary = trade_holdings(world)
	for k: String in clean_offer:
		if float(have.get(k, 0.0)) < float(clean_offer[k]):
			return "Not enough %s: %s offered, %s available." % [TradeData.display_name(k),
				TradeData.format_amount(k, float(clean_offer[k])), TradeData.format_amount(k, float(have.get(k, 0.0)))]
	var freight: float = trade_freight(star, clean_offer, clean_request)
	var energy_need: float = MSG_ALLY_ENERGY + freight + float(clean_offer.get("energy", 0.0))
	if float(ResearchTree.resources.get("energy", 0.0)) < energy_need:
		return "Not enough energy for the transmission, the freight and the energy offered (%s needed)." % Units.format_si(energy_need, "J")

	# Escrow: the offer leaves the stores now, and the transmission is paid.
	ResearchTree.resources["energy"] = float(ResearchTree.resources.get("energy", 0.0)) \
		- MSG_ALLY_ENERGY - freight
	for k: String in clean_offer:
		_deduct_stockpile(k, float(clean_offer[k]), world)
	var dist: float = _star_distance_ly(star)
	outgoing_messages.append({
		"target": star, "kind": "trade", "world": world,
		# Whether this was a consignment to one of our own colonies, as Sol believed when it was
		# sent.  Asked again on arrival it can no longer be told: a colony lost meanwhile is
		# either nobody's or somebody else's.
		"own": _believed_colony(star),
		"offer": clean_offer, "request": clean_request,
		"start_year": float(year), "end_year": float(year) + 2.0 * dist,
	})
	_chronicle_known_at(star, "Trade proposal sent to %s. Offered: %s. Requested: %s. Reply due: %s." % [
		star, TradeData.bundle_text(clean_offer), TradeData.bundle_text(clean_request),
		FactionIntel.fmt_year(float(year) + 2.0 * dist)])
	_announce("Trade proposal sent",
		"Proposal transmitted to %s (%.1f ly) from %s. Offered: %s. Requested: %s. Reply expected in ~%s." % [
			star, dist, _body_display_name(world), TradeData.bundle_text(clean_offer),
			TradeData.bundle_text(clean_request), Units.format_si(2.0 * dist, "yr")],
		"trade_sent_%s_%s" % [star, year])
	refresh_star_map()
	return ""

## A trade proposal's reply has arrived.  The partner judged it when it reached them — by its
## true alignment, the standing between the two, and what it could supply then — and the answer
## has spent the same time again crossing back.
func _resolve_trade(m: Dictionary) -> void:
	var star: String = str(m.get("target", ""))
	var offer: Dictionary = m.get("offer", {})
	var request: Dictionary = m.get("request", {})
	# Goods land where the proposal came from — or, if that world has since been lost, where an
	# undeliverable hold is unloaded: Earth, else a colony still standing (_cargo_home).
	var world: String = str(m.get("world", HOME_WORLD))
	var alive: bool = false
	for w: Array in _trade_worlds():
		if str(w[1]) == world:
			alive = true
	if not alive:
		world = _cargo_home(HOME_WORLD)
	var where: String = _body_display_name(world)
	# A colony of ours is not a negotiation. There is nobody to haggle with, no alignment to
	# reveal and no standing to earn — only the physical question of whether it has the goods,
	# asked at the moment the request reaches it rather than when it was sent.
	#
	# Routed on what it was when sent as well as what it is now, so a consignment to a colony
	# that was destroyed or seceded in the meantime comes back as one — rather than as a trade
	# with "no civilisation" or, for a seceded colony, a negotiation with its new government.
	if is_own_colony(star) or bool(m.get("own", false)):
		_resolve_own_colony_trade(m, star, world, where, offer, request)
		return
	if not star_factions.has(star):
		_trade_transfer(offer, world)
		_announce("No reply from %s" % star,
			"The proposal to %s went unanswered: no civilisation remains there. Offered goods returned to %s: %s." % [
				star, where, TradeData.bundle_text(offer)],
			"trade_none_%s_%s" % [star, year])
		return
	_reveal_alignment(star)
	var vals: Dictionary = TradeData.values(self)
	var ov: float = TradeData.bundle_value(offer, vals)
	var rv: float = TradeData.bundle_value(request, vals)
	var dist: float = _star_distance_ly(star)
	var judged_at: float = float(m.get("end_year", year)) - dist      # when it reached them
	var cap: float = TradeData.capacity(float(_alien_infra_at(star, judged_at)["dyson"]))
	var status: String = str(_diplo_status.get(star, ""))
	var verdict: Dictionary = TradeData.assess(ov, rv, status, _attitude_of(star), cap)
	if bool(verdict["accept"]):
		_trade_transfer(request, world)
		if status != "allied":
			_diplo_status[star] = "trading"
		var got: String = TradeData.bundle_text(request) if not request.is_empty() else "nothing (a gift)"
		_chronicle_known_at(star, "Trade with %s accepted. Received: %s. Delivered: %s." % [
			star, got, TradeData.bundle_text(offer)])
		grant_achievement("rendezvous")
		_announce("Trade accepted — %s" % star,
			"%s accepts the proposal. Received at %s: %s. Delivered: %s." % [
				star, where, got, TradeData.bundle_text(offer)],
			"trade_yes_%s_%s" % [star, year])
		return
	_trade_transfer(offer, world)
	var why: String = ""
	match str(verdict["reason"]):
		"hostile":
			why = "%s refuses to trade." % star
		"war":
			why = "%s refuses: the two civilisations are at war." % star
		"capacity":
			why = "%s declines: the request (%s) exceeds what it could supply (%s)." % [
				star, Units.format_si(rv, "J"), Units.format_si(cap, "J")]
		_:
			why = "%s declines: offer value %d %% of request value; accepted at %d %% or more." % [
				star, int(round(float(verdict["ratio"]) * 100.0)), int(round(float(verdict["need"]) * 100.0))]
	_chronicle_known_at(star, "Trade proposal refused. %s" % why)
	_announce("Trade refused — %s" % star,
		"%s Offered goods returned to %s: %s." % [why, where, TradeData.bundle_text(offer)],
		"trade_no_%s_%s" % [star, year])

## Move a bundle into `world`: materials to its inventory, energy and science to the reserves.
## A `world` of "" means every world in the solar system has gone: the reserves still take what
## is theirs, and the materials have nowhere to land.
func _trade_transfer(bundle: Dictionary, world: String) -> void:
	for k: String in bundle:
		var amt: float = float(bundle[k])
		if amt > 0.0 and (world != "" or k in GLOBAL_POOLS):
			_add_stockpile(k, amt, world)

## Is there already a weapon strike in flight to this star?  (Prevents double-firing.)
func _attack_in_flight(star_name: String) -> bool:
	for a in interstellar_attacks:
		if str(a.get("target", "")) == star_name:
			return true
	return false

## Resolve any weapon strikes whose arrival year has passed: the target's alien force is
## destroyed (berserkers also leave the system consumed).
func _check_interstellar_attacks() -> void:
	if interstellar_attacks.is_empty():
		return
	# A salvo lands as one event, the way it is drawn as one track.
	#
	# Resolving round by round told the wrong story: the first arrival erased the system, so
	# every other round in the same salvo reported striking EMPTY SPACE — ten missiles read as
	# one hit and nine misses, and since the popup queue keeps the most recent few, the cards
	# the player actually saw were the misses.  What happened is that ten missiles hit a
	# defended system, so that is what is said, once, with the number.
	var still: Array = []
	var landed: Array = []              # arrivals this tick, in order of first appearance
	var group: Dictionary = {}          # "target|kind" → index into landed
	for a in interstellar_attacks:
		if float(year) < float(a.get("end_year", INF)):
			still.append(a)
			continue
		var target: String = str(a.get("target", ""))
		var kind: String = str(a.get("kind", "laser"))
		var key: String = "%s|%s" % [target, kind]
		if group.has(key):
			var g: Dictionary = landed[int(group[key])]
			g["count"] = int(g["count"]) + 1
			continue
		group[key] = landed.size()
		landed.append({"target": target, "kind": kind, "count": 1})
	interstellar_attacks = still
	if landed.is_empty():
		return

	# Whether anything was there is answered BEFORE anything is erased, so every weapon group
	# arriving at one system this year tells the same truth about what it found.
	var defended: Dictionary = {}
	# Every weapon but an attack fleet destroys what it reaches.  A fleet takes it instead, after
	# the rest: arriving the year our own strike does, it finds the strike's work.
	var struck: Dictionary = {}
	for g: Dictionary in landed:
		var t: String = str(g["target"])
		if not defended.has(t):
			defended[t] = star_factions.has(t)
		if str(g["kind"]) != "fleet":
			struck[t] = true
	for t: String in struck:
		_wipe_system(t)

	for g: Dictionary in landed:
		var target: String = str(g["target"])
		var kind: String = str(g["kind"])
		var n: int = int(g["count"])
		if kind == "fleet":
			_fleet_arrives(target, n, struck.has(target))
			continue
		# A cluster is a volume, not a system: a weapon aimed at one takes a SHARE of it.
		if is_cluster(target):
			_resolve_cluster_strike(target, kind, n)
			continue
		var had: bool = bool(defended.get(target, false))
		# star_polity outlives the system (see above), so the government it belonged to is still
		# the one this is recorded against.
		if had:
			_chronicle_known_at(target, "%s reached %s. Civilisation at %s removed." % [
				FactionIntel.weapon_text(kind, n), target, target])
		var many: bool = n > 1
		var outcome: String = "The force there is obliterated." if had \
			else ("They strike empty space." if many else "It strikes empty space.")
		if kind == "berserker":
			_announce("Berserker Strike",
				"%s %s %s and devour%s the system. %s" % [
					("%d berserker swarms" % n) if many else "The berserker swarm",
					"reach" if many else "reaches", target, "" if many else "s",
					"The hostile force is annihilated." if had else "Nothing organised remained."],
				"berserker_hit_%s_%s" % [target, year])
		elif kind == "missile":
			_announce("Relativistic Impact",
				"%s %s %s. %s" % [
					("%d relativistic missiles" % n) if many else "The relativistic missile",
					"shatter" if many else "shatters", target, outcome],
				"pmissile_hit_%s_%s" % [target, year])
		else:
			_announce("Laser Strike",
				"%s %s %s. %s" % [
					("%d laser pulses" % n) if many else "The laser pulse",
					"lance" if many else "lances", target, outcome],
				"laser_hit_%s_%s" % [target, year])
	_star_map_changed()

## An attack fleet of `n` warships reached `target`; `struck` if our own weapons emptied it this
## year.  Where nobody is left to take, or the system has come over to us since it left, there is
## nothing to fight.  Otherwise it fights: more warships than StarMapPanel.fleet_defence of the
## lasers there now take the system (_install_client), and fewer are lost.
func _fleet_arrives(target: String, n: int, struck: bool) -> void:
	var ships: String = FactionIntel.weapon_text("fleet", n)
	var many: bool = n > 1
	if struck or is_cluster(target) or not star_factions.has(target):
		_announce("Attack fleet arrives",
			"%s %s %s and find%s no one to take: %s" % [ships, "reach" if many else "reaches",
				target, "" if many else "s",
				"our own strike arrived first." if struck else "nothing organised remains there."],
			"fleet_hit_%s_%s" % [target, year])
		return
	if str(_diplo_status.get(target, "")) == "allied":
		_chronicle_known_at(target, "Attack fleet of %s reached %s and stood down: the system is allied with us." % [ships, target])
		_announce("Attack fleet stands down",
			"%s %s %s and stand%s down: it allied with us while the fleet was on its way." % [
				ships, "reach" if many else "reaches", target, "" if many else "s"],
			"fleet_hit_%s_%s" % [target, year])
		return
	var lasers: int = int(_alien_infra_at(target, float(year))["lasers"])
	var need: float = StarMapPanel.fleet_defence(lasers)
	# A battle is contact of a kind: whoever fought it has seen what the system is.
	_reveal_alignment(target)
	if float(n) <= need:
		_diplo_status[target] = "war"
		_chronicle_known_at(target, "Attack fleet of %s destroyed at %s by %d orbital laser%s. Standing: at war." % [
			ships, target, lasers, "" if lasers == 1 else "s"])
		_announce("Attack fleet destroyed",
			"%s %s %s and %s destroyed by its defences: %d orbital laser%s, which only more than %s warships get through. %s is at war with us." % [
				ships, "reach" if many else "reaches", target, "are" if many else "is",
				lasers, "" if lasers == 1 else "s", _n_int(need), target],
			"fleet_hit_%s_%s" % [target, year], {"star": target})
		return
	_install_client(target, n, lasers)

## Our attack fleet took `target` with `n` warships against `lasers`.  Nothing there is destroyed:
## the system breaks from the government that held it and is given one of its own people allied to
## us (Polities.client_of).  As when a neighbour takes a system (_conquer_system), what was owed by
## and against the old government goes with that government, and the taking sets its development
## back.  The fleet stays as its garrison, so what is there is seen as it is.
func _install_client(target: String, n: int, lasers: int) -> void:
	var old_pid: String = str(star_polity.get(target, ""))
	var old: Dictionary = faction_of(target)
	var client: Dictionary = Polities.client_of(old, _star_pos(target), galaxy_seed, _next_polity_serial())
	client["founded"] = float(year)
	var cid: String = str(client["id"])
	_factions[cid] = client
	_attach_star_to_polity(target, cid)
	_close_punishment(target, "taken")
	_grudges.erase(target)
	_alien_fired.erase(target)          # the old government's arsenal, spent or not, went with it
	_alien_since[target] = minf(float(year),
		float(_alien_since.get(target, float(year))) + ALIEN_CONQUEST_SETBACK_YEARS)
	_diplo_status[target] = "allied"
	_infra_probed[target] = true
	_note_known(cid, "Installed at %s by our attack fleet, in place of %s." % [
		target, str(old.get("name", "its government"))])
	_reveal_alignment(target)
	var ships: String = FactionIntel.weapon_text("fleet", n)
	if _faction_known.has(old_pid):
		_chronicle(old_pid, "Lost %s to our attack fleet." % target)
	_chronicle(cid, "Took power at %s with our attack fleet of %s, against %d orbital laser%s. Standing: allied." % [
		target, ships, lasers, "" if lasers == 1 else "s"])
	_announce("%s taken" % target,
		"%s break the defences of %s (%d orbital laser%s). The %s now hold it, a government of its own %s people allied with us, in place of %s. Nothing there was destroyed." % [
			ships, target, lasers, "" if lasers == 1 else "s", str(client["name"]),
			str(client["race_name"]), str(old.get("name", "its government"))],
		"fleet_hit_%s_%s" % [target, year], {"star": target})

## A whole number of warships, as said.
static func _n_int(v: float) -> String:
	return str(int(round(v)))

## A strike got through: the civilisation at `t` is gone, and everything recorded about it with it.
## Ours and the alliance's alike land here.
func _wipe_system(t: String) -> void:
	if star_factions.has(t):
		# The system is now empty, and empty means COLONISABLE.  Remembered so a colony near
		# it can be woken: everything nearby retired long ago, when this star was somebody
		# else's and there was nowhere else to go.
		_vn_freed.append(t)
	star_factions.erase(t)        # the force there is wiped out
	_diplo_status.erase(t)
	_infra_probed.erase(t)
	# And everything else recorded about who lived there, so a polity that later spreads into
	# the empty system starts from nothing: no munitions spent by the dead to subtract from
	# its arsenal, and no detection or alignment it has not earned.  star_polity is kept: it
	# is the record that stops _seed_generated_factions bringing the dead civilisation back.
	_alien_since.erase(t)
	_alien_fired.erase(t)
	_detected_aliens.erase(t)
	_known_alignments.erase(t)
	_grudges.erase(t)             # nothing left to answer
	# Nor to punish.  Closed here, not when the next punishment pass notices: a polity spreading
	# into the empty system before then took over the account, and the alliance struck it.
	_close_punishment(t, "gone")

## Hang the night sky on WorldRoot.
##
## Built in code rather than placed in the scene because it is derived data: the shell is one
## quad per catalogued star, and the catalogue is generated from the galaxy seed, so there is
## nothing to author.  The scene's WorldEnvironment is now a flat dark blue behind it instead of
## a panorama photograph.
func _setup_star_sky() -> void:
	var world := get_node_or_null("WorldRoot")
	if world == null or world.has_node("StarSky"):
		return
	# Loaded by path rather than by class_name — see star_sky.gd for why.
	var sky: Node3D = load("res://star_sky.gd").new()
	sky.name = "StarSky"
	world.add_child(sky)


## Queue a timeline notification (shared helper for interstellar events).
## Put an event on the timeline and in the notification queue.
##
## `extra` carries anything the card should be able to act on — a "star" key makes the card
## clickable and takes the player to that star on the map, which is the only thing a detection
## three hundred light-years away actually invites them to do.
# ── Achievements ──────────────────────────────────────────────────────────────
#
# What a run is remembered for.  See achievements.gd for what each one is and why the failures
# are hidden.
#
# Granted two ways.  Anything with a MOMENT — a probe away, a colony lost, a world finished —
# is granted at that moment, because the moment is the only place the fact exists; by the next
# tick a seceded colony is simply gone and there is nothing left to notice.  Anything that is a
# THRESHOLD on state the game already keeps is swept once a year instead, which is cheap and
# cannot be missed by a condition that was briefly true between ticks.

## id → the year it was earned.  A year rather than a bool, so the run summary can say when.
var achievements_earned: Dictionary = {}

## ── High-water marks ──────────────────────────────────────────────────────────
##
## What the run is measured by, which is NOT what it holds at the end.
##
## game_over_screen._build_stats_text already decided this and says so: the final population and
## the final colony count are "deliberately absent", because at the end they are both zero or
## near enough. A run that held six thousand stars for a billion years and a run that never left
## Earth both finish with nothing, and reporting the last moment cannot tell them apart.
##
## So the summary reports PEAKS, and they have to be kept as they happen — the stats graph is
## downsampled, and the year a record was set is not recoverable from it afterwards.
##
## stars_at_front is the one the whole rival-front feature exists to produce: how much of the
## galaxy was yours when somebody else's probes turned up. Captured once, and never moved again.
var peak_population: float = 0.0
var peak_population_year = 0
var peak_stars: int = 0
var peak_worlds: int = 0
var stars_at_front: int = -1          # -1 = the front was never seen

## The run, as a record: [[label, value], …].
##
## ── Why it reads like an instrument printout ──
##
## VOICE.md: the game reports, it does not narrate. There is no "you held" and no closing
## sentence, because a summary that told the player what their run amounted to would be making
## the conclusion for them. Facts in a column, and the juxtaposition is the only lever — a span
## of four billion years sitting above a population that peaked for a moment says what it says.
##
## ── Why rows are omitted rather than zeroed ──
##
## A run that never met the front and a run that lost everything to it are different runs, and a
## table of blanks reads as a form rather than a record. A row appears when the thing it reports
## happened. The consequence is that two summaries are not always the same shape, which is
## correct: they are records of different runs.
##
## Peaks, not final state, for the reason the high-water marks document.
func run_summary() -> Array:
	var rows: Array = []
	rows.append(["Span", "%s – %s" % [_summary_year(TimelineCanvas.START_YEAR), _summary_year(year)]])
	rows.append(["Humans who ever lived", Units.format_si(_people_ever_lived, "")])
	if peak_population > 0.0:
		rows.append(["Peak population", "%s  (year %s)" % [
			Units.format_si(peak_population, ""), _summary_year(peak_population_year)]])
	rows.append(["Entropy exported", Units.format_si(entropy_exported, "J/K")])

	if peak_worlds > 0:
		rows.append(["Worlds settled in system", "%d of %d" % [
			peak_worlds, _settleable_bodies().size()]])
	if peak_stars > 0:
		rows.append(["Stars held, peak", str(peak_stars)])
	if not _seceded.is_empty():
		rows.append(["Stars lost to secession", str(_seceded.size())])
	if not _disassembled.is_empty():
		rows.append(["Worlds disassembled", str(_disassembled.size())])

	if SolarSystem.star_drift_dist_ly > 0.0:
		rows.append(["Sol displaced", Units.format_si(SolarSystem.star_drift_dist_ly, "ly")])
	var lifted: float = 1.0 - SolarSystem.star_mass_msun
	if lifted > 0.005:
		rows.append(["Sol mass removed", "%.1f%%" % (lifted * 100.0)])

	# The rival front, which is the comparison the feature exists to produce.
	if front_seen:
		rows.append(["Rival front seen", "year %s" % _summary_year(Years.held(front_year))])
		if stars_at_front >= 0:
			rows.append(["Stars held when it arrived", str(stars_at_front)])

	# Hidden achievements are left out of the denominator for the reason the page does it: the
	# total would otherwise say how many ways there are to lose.
	var visible_total: int = 0
	for a: Dictionary in AchievementData.ACHIEVEMENTS:
		if not bool(a.get("hidden", false)) or achievements_earned.has(str(a["id"])):
			visible_total += 1
	rows.append(["Achievements", "%d of %d" % [achievements_earned.size(), visible_total]])
	return rows


## A year for the record.
##
## Plain below ten thousand and SI above it: a run spends most of its length in years with more
## digits than a column can carry, and "1945" is not "1.9 kyr". The unit is carried above the
## threshold because "4.2 G" alone does not say what it counts — the same way
## _announce_star_lifting already writes a date.
## A year as the game prints it: the digits while it is an int, and the timeline's short form
## (TimelineCanvas.fmt_year) once it is a float — 10²⁰ rather than twenty-one digits.
func year_text(y) -> String:
	return str(y) if y is int else TimelineCanvas.fmt_year(float(y))


func _summary_year(y) -> String:
	return str(y) if (y is int and absi(y) < 10000) else Units.format_si(float(y), "yr")


## The record as one block of text, for the clipboard.  Two runs are compared by someone pasting
## them side by side, which is the whole reason the peaks are kept.
func run_summary_text() -> String:
	var out: String = "%s — run record\n" % ProjectSettings.get_setting("application/config/name")
	for r: Array in run_summary():
		out += "%-28s %s\n" % [str(r[0]), str(r[1])]
	var earned: Array = []
	for id: String in achievements_earned:
		earned.append("%s (%s)" % [AchievementData.name_of(id),
			_summary_year(Years.held(achievements_earned[id]))])
	earned.sort()
	if not earned.is_empty():
		out += "\n" + "\n".join(earned) + "\n"
	return out


## Update the high-water marks.  Four compares on the year tick; nothing here walks anything.
func _update_peaks() -> void:
	var pop: float = float(stats.get("current_population", 0.0)) + _region_population()
	if pop > peak_population:
		peak_population = pop
		peak_population_year = year
	peak_stars = maxi(peak_stars, colonized_stars.size())
	peak_worlds = maxi(peak_worlds, colonized_planets.size())
	# Captured the year the front's light ARRIVES, not the year it started: what the player had
	# when they found out is the figure they can be held to.
	if stars_at_front < 0 and front_seen:
		stars_at_front = colonized_stars.size()


## Hand the page the record. Called on every grant and when the page opens, so what is shown
## and what is in the save cannot disagree.
func _push_achievements() -> void:
	if sidebar and sidebar.achievements_page:
		sidebar.achievements_page.set_earned(achievements_earned)
		sidebar.achievements_page.set_record(run_summary(), run_summary_text())


## What last went badly wrong, and when: {"kind": String, "year": int}.
##
## Only one ending condition actually exists for the three catastrophes — they kill people, and
## the run ends when there is nobody left, under a single cause. So the ending cannot say what
## did it unless something remembers, and this is what remembers.
##
## SAVED, which is a reversal: it was left out as "a few years of context, not run state" while
## only an achievement read it. The extinction screen reads it now, and a run reloaded from the
## wrong side of a war would have ended with the screen unable to say there had been one.
var _last_catastrophe: Dictionary = {}

## How stale the news of a lost colony has to be to be worth an achievement of its own. Five
## hundred light-years is well past the point where governing one was ever possible.
const ACH_LATE_NEWS_YEARS: float = 500.0

## How recently a catastrophe has to have landed for an ending to be blamed on it. A collapse is
## not instant — the survivors dwindle — but a war a hundred thousand years ago did not do it.
const CATASTROPHE_BLAME_WINDOW_YEARS: int = 500

## The catastrophe an ending can still be blamed on, or "" if none can.
##
## One place, because the ending screen and the achievement both ask. A window that drifted
## between the two would name a war on the extinction screen and not in the record, which is the
## sort of disagreement nobody notices until somebody compares two runs.
func _recent_catastrophe() -> String:
	if _last_catastrophe.is_empty():
		return ""
	if float(year) - float(_last_catastrophe.get("year", 0)) > CATASTROPHE_BLAME_WINDOW_YEARS:
		return ""
	return str(_last_catastrophe.get("kind", ""))

## Award one.  Idempotent, and returns whether this call was the one that earned it, so a caller
## inside a loop can announce the first without checking first.
func grant_achievement(id: String) -> bool:
	if achievements_earned.has(id):
		return false
	var rec: Dictionary = AchievementData.by_id(id)
	if rec.is_empty():
		push_warning("grant_achievement: no such achievement '%s'" % id)
		return false
	achievements_earned[id] = year
	_push_achievements()
	_announce("Achievement: %s" % str(rec["name"]), str(rec["desc"]),
		"ach_%s" % id, {"category": "achievement"})
	return true


## Everything that is a threshold on state rather than an event.
##
## Called once a year from the year tick.  Every test below is a field read or a size, except
## the two that walk the solar system's own bodies — a dozen — and they stop being walked once
## earned.  Nothing here walks the colony roster, which is fifteen thousand entries: the
## achievements that are about colonies are granted where a colony changes instead.
func _check_achievements() -> void:
	# ── The swarm ──
	if interstellar_missions.size() >= 1000:
		grant_achievement("we_are_legion")
	if colonized_stars.size() >= 1000:
		grant_achievement("star_maker")
	if left_sol_cell:
		grant_achievement("deepness")

	# ── Stellar engineering ──
	if SolarSystem.star_drift_dist_ly >= 1.0:
		grant_achievement("wandering_sun")
	if SolarSystem.star_drift_dist_ly >= 100.0:
		grant_achievement("caravan")
	if SolarSystem.star_mass_msun <= 0.90:
		grant_achievement("stealing_fire")
	# The thruster at full size.  There is only one mirror and only three sizes of it, so this
	# is "the biggest one, standing" — read off the catalogue rather than written down here, so
	# retuning the coverage cannot leave an achievement nobody can reach.  It used to ask for
	# 0.99 of the sky, which a fleet of five-hundredths-of-a-percent segments could in principle
	# reach by the twenty thousandth of them and which one mirror never can.
	if SolarSystem.star_mirror_coverage >= BuildingData.max_mirror_coverage() - 1.0e-9:
		grant_achievement("accelerando")

	# ── Thinking ──
	if _cached_compute_ai > _cached_compute_human and _cached_compute_ai > 0.0:
		grant_achievement("permutation_city")
	if _get_compute_rate() >= ACH_DEEP_THOUGHT_FLOPS:
		grant_achievement("deep_thought")

	# ── Deep time.  The eras the timeline already names. ──
	if float(year) >= ACH_TAU_ZERO_YEAR:
		grant_achievement("tau_zero")
	if float(year) >= ACH_DEGENERATE_YEAR:
		grant_achievement("city_and_stars")
	if float(year) >= ACH_HEAT_DEATH_YEAR:
		grant_achievement("last_question")

	# ── Secession, as a share of what was ever held ──
	if _seceded.size() > 0 and _seceded.size() * 2 >= colonized_stars.size() + _seceded.size():
		grant_achievement("foundation")

	# ── The solar system, settled.  A dozen bodies, and only while unearned. ──
	if not achievements_earned.has("the_expanse"):
		var all_settled: bool = true
		for body: String in _settleable_bodies():
			if not colonized_planets.has(body):
				all_settled = false
				break
		if all_settled and not _settleable_bodies().is_empty():
			grant_achievement("the_expanse")

	# ── The front ──
	# Swept rather than hooked, because both are about the SHAPE of the front rather than a
	# moment: a cell changes hands over centuries and there is no instant to hang either on.
	# Skipped entirely until the front is real and seen, which is most runs.
	if front_active() and front_seen and not front_cells.is_empty():
		if not achievements_earned.has("first_come"):
			for star: String in colonized_stars:
				var sh: float = front_share(_region_id(_star_pos(star)))
				if sh > 0.0:
					grant_achievement("first_come")
					break
		if not achievements_earned.has("boxed_in") and _ach_boxed_in():
			grant_achievement("boxed_in")

	# ── Taken apart ──
	if not achievements_earned.has("all_these_worlds"):
		var whole: Array = []
		for body: String in _settleable_bodies():
			if not _disassembled.has(body):
				whole.append(body)
		if whole.is_empty():
			grant_achievement("all_these_worlds")
		elif whole.size() == 1 and str(whole[0]) == ACH_EUROPA:
			grant_achievement("except_europa")

## The cause and description for an extinction by running out of people.
##
## The three catastrophes have no ending of their own: each kills a great many people and the
## run ends when there is nobody left, under one cause. So the screen said the species ran out
## of people and never what did it — a war, a rock and a plague produced the same six words.
##
## Named here rather than at the catastrophe, because a catastrophe is only the cause of an
## ending if the ending followed it; most do not. The interval is reported rather than elided:
## a collapse three centuries after a war is a different fact from one the same year, and
## stating the number is the whole of the difference (VOICE.md — report, do not narrate).
func _collapse_ending() -> Array:
	var tail: String = "No humans remain on any world. Inhabited worlds: 0."
	var kind: String = _recent_catastrophe()
	if kind == "":
		return ["Population collapse", tail]
	var hit = Years.held(_last_catastrophe.get("year", year))
	var gap = Years.held(maxf(float(year) - float(hit), 0.0))
	var what: String = ""
	var cause: String = "Population collapse"
	match kind:
		"asteroid":
			cause = "Impact"
			what = "Impactor: year %s." % year_text(hit)
		"pandemic":
			cause = "Pandemic"
			what = "Outbreak: year %s." % year_text(hit)
		"nuclear":
			cause = "Nuclear war"
			what = "Exchange: year %s." % year_text(hit)
		_:
			return ["Population collapse", tail]
	var span: String = "Collapse followed in the same year." if gap == 0 \
		else "Interval to collapse: %s year%s." % [year_text(gap), "" if gap == 1 else "s"]
	return [cause, "%s %s %s" % [what, span, tail]]


## What the run is remembered for ending as.
##
## Every ending goes through trigger_game_over, so this is the one place that has to know them.
## The three catastrophes do not have endings of their own — they kill people and the run ends
## as a population collapse — so the cause is read from _last_catastrophe instead, and only if
## one landed recently enough to plausibly be the reason.
##
## A collapse arrives here under the name _collapse_ending gave it, which is the catastrophe's
## own ("Impact", "Pandemic", "Nuclear war") whenever one is to blame, so every one of those is a
## collapse too.  Matching only the generic name meant the real path never granted any of them.
func _grant_ending_achievement(cause: String) -> void:
	match cause:
		"Planetary nebula", "Solar envelope expansion":
			grant_achievement("time_machine")
		"Loss of control":
			grant_achievement("no_mouth")
		"Population collapse", "Impact", "Pandemic", "Nuclear war":
			match _recent_catastrophe():
				"asteroid": grant_achievement("lucifers_hammer")
				"nuclear":  grant_achievement("canticle")
			grant_achievement("last_man")
	# Earned the wrong way: the title, for a run that ended without ever reaching orbit.  A
	# landing in the system is not the only way off Earth: a colony ship to another star, or a
	# von Neumann probe, went through orbit too, and a run that had settled Barnard's Star was
	# being told it never left the ground.
	if not (achievements_earned.has("small_step") or achievements_earned.has("foothold")
			or achievements_earned.has("we_are_bob")):
		grant_achievement("kardashev")


## Traits, as a splice lands.  Takes the record rather than the world, because the caller
## already has it and looking it up again would be a second dictionary probe for nothing.
func _check_trait_achievements(st: Dictionary) -> void:
	var traits: Array = st.get("traits", [])
	if traits.size() >= StockData.MAX_TRAITS:
		grant_achievement("homo_superior")
	if traits.has("longevity") and traits.has("high_intelligence"):
		grant_achievement("beggars_in_spain")


## Whether the front has closed the space around Sol: every neighbouring region denied.
##
## Measured on the ring of cells around the frame origin rather than on the whole grid, because
## "boxed in" is a statement about where you can still go from here, not about how much of the
## galaxy somebody holds.
func _ach_boxed_in() -> bool:
	var here: Vector3 = SolarSystem.sol_position()
	var neighbours: int = 0
	var denied: int = 0
	for dx: int in [-1, 0, 1]:
		for dz: int in [-1, 0, 1]:
			if dx == 0 and dz == 0:
				continue
			var probe: Vector3 = here + Vector3(float(dx), 0.0, float(dz)) * HEX_SIZE * 1.8
			var id: String = _region_id(probe)
			if not _regions.has(id):
				continue
			neighbours += 1
			if FrontData.denies(front_share(id)):
				denied += 1
	return neighbours >= 4 and denied == neighbours


## Compute at which a civilisation is thinking on a scale nobody designed the units for.
## Earth in 1945 runs about 3e26 FLOP/s of human thought, so this is a thousandfold on that.
const ACH_DEEP_THOUGHT_FLOPS: float = 3.0e29
## The last star formation; past here the galaxy is lit by what is already burning.
const ACH_TAU_ZERO_YEAR: float = 1.0e14
## The degenerate era: no main-sequence stars left anywhere.
const ACH_DEGENERATE_YEAR: float = 1.0e20
## Heat death, as the timeline draws it (see timeline_canvas.HEAT_DEATH_YEAR).
const ACH_HEAT_DEATH_YEAR: float = 1.0e100

## The bodies a civilisation could actually live on — what "settle everything" and "take
## everything apart" are both measured against.
##
## launch_endpoints(), which is the same list the Launches panel offers and already means
## "planets AND every buildable moon": a hand-written list here would be a second catalogue to
## keep in step, and a moon added later would silently stop counting. Earth is left out because
## it is where you start — settling it is not an achievement, and taking it apart has one of its
## own.
##
## Cached: the catalogue does not change during a run, and this is read on the year tick.
func _settleable_bodies() -> Array:
	if _ach_bodies.is_empty():
		for e: Array in launch_endpoints(true):
			var id: String = str(e[1])
			if id != HOME_WORLD:
				_ach_bodies.append(id)
	return _ach_bodies
var _ach_bodies: Array = []

## Europa, by its catalogue id.  The one world the quote says to leave alone.
const ACH_EUROPA: String = "jupiter_moon_1"


func _announce(title: String, desc: String, id: String, extra: Dictionary = {}) -> void:
	var notif: Dictionary = {
		"id": id, "year": year, "title": title, "desc": desc, "category": "civilization",
	}
	for k: String in extra:
		notif[k] = extra[k]
	_pending_event_notifications.append(notif)
	if timeline_panel:
		timeline_panel.add_live_event(notif)

## The player moved one budget slider.
##
## Marks production dirty because science is billed off this allocation, so the cached rate is
## wrong the instant any weight moves — including a simulation's, which takes from the same pool.
func _on_compute_alloc_changed(track: String, pool: String, weight: float) -> void:
	if not COMPUTE_TRACKS.has(track) or not COMPUTE_POOLS.has(pool):
		return
	if not compute_alloc.has(track):
		compute_alloc[track] = {}
	(compute_alloc[track] as Dictionary)[pool] = maxf(weight, 0.0)
	_mark_prod_dirty()
	refresh_compute_panel()


## A save written before the scalar drift existed carries only the position vector, so the
## distance travelled is recovered from its length — exact for any drift an older run could have
## reached, since the overflow this fixes needs 1.8e19 ly and the old integrator could not get
## there without having already gone superluminal.
## Forget any cluster a save names that the generator no longer produces.
##
## Clusters are saved by NAME, and the generator changed: they are addressed by tile now
## ("Cluster -8:4-439") rather than by a bare running index ("Cluster C-001"), and the tile holds
## four times as many of them, so the old names do not exist and the positions behind them have
## moved.  There is no honest migration — C-042 is not any particular cluster in the new field —
## so the entries are dropped rather than silently rebound to whatever now sits at that index.
##
## A save made since the change loses nothing: every name it holds is still generated.
func _drop_unknown_clusters() -> void:
	# Matched on the OLD NAME SERIES, not on what happens to be generated right now.  Two
	# reasons it cannot be "anything the generator does not currently produce": a cluster in a
	# tile that is simply not loaded is still real and its holdings must survive Sol wandering
	# out of range and back, and the save round-trip audits put their own probe keys in these
	# dictionaries and expect them back verbatim.
	#
	# "Cluster C-042" is the legacy form and can never be generated again; "Cluster -8:4-042"
	# is the current one.  Nothing else is touched.
	var dropped: int = 0
	for book: Dictionary in [cluster_colonized, cluster_aliens]:
		for name_v: Variant in (book.keys() as Array):
			var nm: String = str(name_v)
			if not nm.begins_with("Cluster C-"):
				continue
			book.erase(nm)
			dropped += 1
	if dropped > 0:
		push_warning("dropped %d cluster record(s) from a save predating tile-addressed clusters"
			% dropped)


func _migrate_star_drift() -> void:
	if SolarSystem.star_drift_dist_ly >= 0.0:
		return
	var v: Vector3 = SolarSystem.star_drift_ly
	SolarSystem.star_drift_dist_ly = v.length() if v.is_finite() else 0.0


## Fill in anything a loaded save did not carry.
##
## A save written before the budgets existed has one number, compute_forecast_share, and no
## frontiers.  That share is spread evenly over the simulations in both pools, which is the
## closest thing to what it used to mean, and each frontier is seeded at the horizon that share
## was buying — so a loaded run resumes with the sight it had rather than starting blind and
## climbing back.
func _migrate_compute_alloc() -> void:
	if compute_alloc.is_empty():
		var fore: float = clampf(compute_forecast_share, 0.0, FORECAST_MAX_SHARE)
		compute_alloc = {}
		for t: String in COMPUTE_TRACKS:
			var w: float = (1.0 - fore) if t == "science" else (fore / float(FORECAST_TRACKS.size()))
			compute_alloc[t] = {"human": w, "ai": w}
	for t: String in COMPUTE_TRACKS:
		if not compute_alloc.has(t):
			compute_alloc[t] = {"human": 0.0, "ai": 0.0}
		for pool: String in COMPUTE_POOLS:
			if not (compute_alloc[t] as Dictionary).has(pool):
				(compute_alloc[t] as Dictionary)[pool] = 0.0
	if foresight_frontier.is_empty():
		var seeded: float = float(year) + forecast_equilibrium_years()
		for t: String in FORECAST_TRACKS:
			foresight_frontier[t] = seeded
	for t: String in FORECAST_TRACKS:
		foresight_frontier[t] = clampf(float(foresight_frontier.get(t, float(year))),
			float(year), float(year) + FORECAST_LYAPUNOV_YEARS)


## Everything the compute panel needs, in one dictionary so adding a readout does not mean
## another positional argument.  All of it read off Game, so the panel never does the arithmetic
## a second time and the two cannot drift apart.
func compute_panel_state() -> Dictionary:
	var shares: Dictionary = compute_shares()
	var tracks: Array = []
	for t: String in COMPUTE_TRACKS:
		var sh: Dictionary = shares.get(t, {})
		var flops: float = 0.0
		for pool: String in COMPUTE_POOLS:
			flops += pool_compute(pool) * float(sh.get(pool, 0.0))
		var row: Dictionary = {
			"track": t,
			"label": COMPUTE_TRACK_LABELS.get(t, t),
			"note": COMPUTE_TRACK_NOTES.get(t, ""),
			"weights": {
				"human": float((compute_alloc.get(t, {}) as Dictionary).get("human", 0.0)),
				"ai":    float((compute_alloc.get(t, {}) as Dictionary).get("ai", 0.0)),
			},
			"shares": {"human": float(sh.get("human", 0.0)), "ai": float(sh.get("ai", 0.0))},
			"flops": flops,
			"forecast": FORECAST_TRACKS.has(t),
		}
		if FORECAST_TRACKS.has(t):
			row["horizon"] = forecast_horizon_years(t)
			row["settles"] = forecast_equilibrium_years(t)
		else:
			row["science_rate"] = float(_get_total_production().get("science", 0.0))
		tracks.append(row)
	return {
		"human": pool_compute("human"),
		"ai": pool_compute("ai"),
		# What a unit of each kind of thinking is worth once it is pointed at the tree.  Shown
		# beside the pool totals because the totals alone no longer say which pool is the more
		# valuable place to put research — that is the whole point of there being two numbers.
		"human_efficiency": human_research_efficiency(),
		"ai_efficiency": ai_research_efficiency(),
		"unlocked": ResearchTree.is_unlocked(FORECAST_RESEARCH),
		"lyapunov": FORECAST_LYAPUNOV_YEARS,
		"science_floor": 1.0 - FORECAST_MAX_SHARE,
		"tracks": tracks,
	}


## Push the live figures to the compute panel.
func refresh_compute_panel() -> void:
	if sidebar == null or sidebar.compute_panel == null:
		return
	sidebar.compute_panel.set_state(compute_panel_state())


## A timeline card naming a star was clicked: open the star map and go to it.
##
## The map opens either way.  A star the map cannot currently resolve — one outside the rendered
## sky — still leaves the player looking at the right panel rather than at nothing happening,
## which is a better answer to the click than refusing it.
func _on_timeline_star_focus(star_name: String) -> void:
	if sidebar == null or sidebar.star_map == null:
		return
	sidebar.show_star_map()
	sidebar.star_map.focus_star(star_name)


## Snapshot of every launchable planet's current orbital angle (radians), so the
## LaunchPanel can compute the actual-path (launch-window) energy cost.
func _build_orbital_state() -> Dictionary:
	const NAMES := ["mercury", "venus", "earth", "mars", "asteroid_belt",
		"jupiter", "saturn", "uranus", "neptune", "kuiper_belt"]
	var out: Dictionary = {}
	for pname: String in NAMES:
		var p := get_node_or_null("WorldRoot/Planets/" + pname) as Planet
		if p:
			out[pname] = p.orbit_angle
	return out

## Returns whether the file was actually written.
##
## It used to return nothing, which was fine while the only caller was a test that could look at
## the disk itself.  A player pressing Save needs to be told: the directory may not exist, the
## path may not be writable, and silence reads exactly like success.
func save_game(path: String = "") -> bool:
	if path == "":
		path = GameSession.current_save_path
	if path == "":
		path = "user://saves/default.json"
	# Created on demand.  A fresh install has no user://saves, and FileAccess.open(WRITE) into a
	# directory that is not there fails without saying so.
	var dir: String = path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)

	# Everything that is only a value lives in SaveSchema.FIELDS and is written from there, so a
	# field cannot be saved here and forgotten in load_game(). What is left below is the handful
	# that needs more than a copy: another object's own format, a running total, a derived count.
	var data: Dictionary = SaveSchema.encode(self, SolarSystem)
	data["save_version"] = SaveSchema.VERSION

	data["research"]           = ResearchTree.save_state()
	# The array's charge goes back into the reserve it came from; a load fills it again.
	var saved_res: Dictionary = ResearchTree.resources.duplicate()
	saved_res["energy"] = float(saved_res.get("energy", 0.0)) + _laser_charge
	data["resources"]          = saved_res
	data["galaxy_seed"]        = galaxy_seed
	data["home_sky"]           = "real" if StarMapPanel.home_sky_real() else "procedural"
	data["cluster_count"]      = StarMapPanel.cluster_count()
	# Brought up to date first.  The reach is pushed only while the star map is open, so a run
	# that had not opened it saved the reach it started with, and the load — which does push it —
	# came back with the reach its telescopes and colonies had earned: saved again, the same run
	# wrote a different file.  The range never shrinks, so this only ever catches it up.
	_push_observation_range()
	data["observation_range_ly"] = StarMapPanel.observation_range_reached()
	data["star_mass_msun"]     = SolarSystem.star_mass_msun
	data["star_lifted_msun"]   = SolarSystem.star_lifted_msun
	data["contact_doctrine"]   = contact_doctrine
	data["weapon_defaults"]    = weapon_defaults
	data["planet_buildings"]   = _buildings_to_counts()
	data["compound_inventory"] = compound_inventory
	data["production_jobs"]    = production_panel.get_jobs()
	data["automation_rules"]   = _automation_rules
	data["supply_routes"]      = _supply_routes
	data["policies"]           = policies
	data["stats_history"]      = statistics_page.get_save_data()
	data["solar_satellites_deployed"] = solar_satellites_deployed
	# In whole people: the running total and the sum a load makes of world_pop add the worlds'
	# fractions in different orders, and need not agree past the point.
	data["population"]         = roundf(float(stats.get("current_population", EARTH_NATURAL_K)))
	data["people_ever_lived"]  = _people_ever_lived
	data["world_pop"]          = world_pop
	data["colonized_stars"]    = colonized_stars
	data["colonized_year"]     = _colonized_year
	data["split_thresholds"]   = _split_thresholds
	data["body_removed"]       = _body_removed
	data["colony_news"]        = _colony_news
	data["world_stock"]        = _world_stock
	data["colony_stock"]       = colony_stock
	data["variant_parent"]     = _variant_parent
	data["active_launches"]    = active_launches
	data["next_launch_id"]     = _next_launch_id
	# Stored as a list of names: the values are all `true` and carry nothing.
	data["vn_seeds"]           = _vn_seeds.keys()
	# The swarm's two work queues.  Only the part of _vn_pending not yet worked through: the
	# consumed head is history, and _vn_head does not survive a load.
	data["vn_pending"]         = _vn_pending.slice(_vn_head)
	data["vn_freed"]           = _vn_freed.duplicate()
	# The setup screen's choices, so a restart after a load begins on the loaded run's terms.
	data["setup_choices"]      = GameSession.setup.duplicate()
	data["regions"]            = _regions
	data["star_factions"]      = star_factions
	data["alien_since"]        = _alien_since
	data["alien_fired"]        = _alien_fired
	data["next_impact_year"]   = _next_impact_year
	data["next_pandemic_year"] = _next_pandemic_year
	data["next_nuclear_year"]  = _next_nuclear_year
	data["next_ai_year"]       = _next_ai_year

	# Keys in the order the run holds them, not sorted.  A load rebuilds each map in the file's
	# order, and the order is part of the run: the year-keyed rolls pick a star by its index in
	# star_factions and star_polity, the sliced passes walk the worlds in it, and the evolution
	# tree lays its lineages out in the order they diverged.  Sorted, a load named a different
	# star for seven of nine picks and went on as a different game from the one saved.  Unsorted,
	# a load continues as the run would have, and a second save writes the same file.
	if not SaveSchema.write_file(path, JSON.stringify(data, "\t", false)):
		push_warning("Could not write save: %s" % path)
		return false
	print("Saved to %s" % path)
	return true

## Every building a loaded save names, under the name it has now (BuildingData.RENAMES): the
## rosters, what is under construction, and how many of each are switched on.
##
## Not only the rosters.  A structure renamed in the roster and left under its old name in the
## other two comes back wrong both ways: one queued under the old name completes as a building
## the catalogue does not know, and one the player had switched off comes back switched ON,
## because active_buildings is keyed by name and a name with no entry counts as all of it on.
##
## The switched-on counts go first, while the rosters still say which name each structure was
## saved under: where an old name and a new one meet, what is on is each one's own count — or all
## of it, for a name with no entry — added together.
func _rename_saved_buildings() -> void:
	for pname: String in active_buildings:
		var was: Dictionary = active_buildings[pname]
		var roster: Array = planet_buildings.get(pname, [])
		var now: Dictionary = {}
		for b: String in was:
			var nb: String = BuildingData.renamed_building(b)
			if now.has(nb):
				continue
			var names: Dictionary = {}
			for m: String in was:
				if BuildingData.renamed_building(m) == nb:
					names[m] = true
			for m in roster:
				if BuildingData.renamed_building(str(m)) == nb:
					names[str(m)] = true
			var on: int = 0
			for m: String in names:
				on += int(was[m]) if was.has(m) else roster.count(m)
			now[nb] = on
		active_buildings[pname] = now
	for pname: String in planet_buildings:
		var roster: Array = planet_buildings[pname]
		for i in range(roster.size()):
			roster[i] = BuildingData.renamed_building(str(roster[i]))
	for pname: String in build_queue:
		for job_v in (build_queue[pname] as Array):
			if job_v is Dictionary and (job_v as Dictionary).has("building"):
				job_v["building"] = BuildingData.renamed_building(str(job_v["building"]))
			# What a retrofit consumes is named too: left under the old name, completion found
			# nothing of that name in the renamed roster, removed nothing, and both tiers stood.
			if job_v is Dictionary and (job_v as Dictionary).has("upgrade_from"):
				job_v["upgrade_from"] = BuildingData.renamed_building(str(job_v["upgrade_from"]))

## Returns whether a save was actually loaded.  Every refusal comes before anything is touched,
## so false means the game is exactly as it was — which for _ready is a scene with no run in it.
func load_game(path: String = "") -> bool:
	if path == "":
		path = GameSession.current_save_path
	if path == "":
		return false
	if not FileAccess.file_exists(path):
		push_warning("Save file does not exist: %s" % path)
		return false

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("Could not read save: %s" % path)
		return false

	var text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if parsed is not Dictionary:
		push_warning("Not a save file: %s" % path)
		return false

	var data: Dictionary = parsed

	# A custom field's numbers and records below are read through SaveSchema.num, whole and flag,
	# or checked for a record before they are used as one, never converted or cast outright: JSON
	# writes a NaN as null, and float(null) or a number cast to a Dictionary is a script error that
	# abandoned this function halfway.  _ready then started a new run on top of what had been set,
	# and the save was lost for one figure.  A bad value takes its default; a bad entry is left out.

	# The galaxy this run was played in, restored before anything reads a star or a cluster:
	# every position, name and territory downstream is derived from it.  A save written before
	# seeds existed has no key and gets 0, which reproduces exactly the sky it was written in.
	galaxy_seed = SaveSchema.whole(data.get("galaxy_seed"), 0)
	# Which stars fill Sol's cell.  A save from before the real sky has no key: its colonies,
	# contacts and probes are at invented stars, and it keeps them.
	StarMapPanel.set_home_sky(str(data.get("home_sky", "procedural")) == "real")
	# How densely the clusters were packed.  A save from before they shrank has no key and keeps
	# the old density: its clusters, the home cell and the real stars inside that cell are where
	# its colonies and probes were named.
	StarMapPanel.set_cluster_count(
		SaveSchema.whole(data.get("cluster_count"), StarMapPanel.CLUSTER_COUNT_V1))
	StarMapPanel.set_galaxy_seed(galaxy_seed)
	# The star is an autoload and outlives the run that shaped it, so it goes back to a pristine
	# Sun before the saved one is applied.  Otherwise the last run's lifted total survived the
	# maxf below, and the next sliver lifted snapped the mass to that run's figure; and the
	# console's thrust multiplier, which is never saved, carried into a game that never set it.
	SolarSystem.reset_star()
	# A save from before stellar engineering has no star entry, and defaults to a pristine Sun.
	SolarSystem.set_star_mass(SaveSchema.num(data.get("star_mass_msun"), 1.0))
	# The running total carries the slivers the mass itself is too coarse to hold.
	SolarSystem.star_lifted_msun = maxf(SolarSystem.star_lifted_msun,
		SaveSchema.num(data.get("star_lifted_msun"), 0.0))
	_cluster_index_patch = -1

	# Every field that is only a value, restored from the same table save_game() writes from.
	# The clock comes first in that table, because the frontier and alien clocks below default
	# to "the year we have just loaded" when an older save has no entry for them.
	SaveSchema.decode(data, self, SolarSystem)
	# The calendar's range is not a codec's to know.  The first thing a load does with the date
	# is walk it into an absolute day (_respawn_launch_craft), and every tick after does again.
	var today: Array = _calendar_date(year, month, day)
	month = today[1]
	day = today[2]
	# A planet's switched-on counts are a { building -> count } and its build queue a list of
	# jobs.  Anything else a damaged file holds under a planet is dropped here rather than read as
	# one by production and construction for the rest of the run; no entry is what "all of it
	# switched on" and "nothing queued" already mean.  So is a count that is not a number.
	for pname: Variant in active_buildings.keys():
		if active_buildings[pname] is not Dictionary:
			active_buildings.erase(pname)
			continue
		var on: Dictionary = active_buildings[pname]
		for b: Variant in on.keys():
			if not SaveSchema.is_num(on[b]):
				on.erase(b)
	for pname: Variant in build_queue.keys():
		if build_queue[pname] is not Array:
			build_queue.erase(pname)
		else:
			build_queue[pname] = (build_queue[pname] as Array).filter(
				func(job: Variant) -> bool: return job is Dictionary)
	_invalidate_pop_parts()   # world_pop has just been replaced wholesale
	# The setup screen's choices go back to GameSession with the run, because a restart after it
	# ends begins on them (_on_restart_requested).  Left alone, they were whatever the setup screen
	# last chose in this session.  A save from before they were kept restarts on the defaults.
	GameSession.setup = {}
	if data.get("setup_choices") is Dictionary:
		for id: Variant in (data["setup_choices"] as Dictionary):
			var pick: Variant = (data["setup_choices"] as Dictionary)[id]
			if SaveSchema.is_num(pick):   # an option left out restarts on its default
				GameSession.setup[str(id)] = int(pick)

	_refresh_launch_endpoints()       # the launch panels stop offering worlds that are gone
	# The sky and the cluster patch go where the save's Sol is now, rather than waiting for the
	# first year tick: set_galaxy_seed above ran before Sol's drift was decoded, so it built them
	# about the origin, and a loaded run opens paused.
	StarMapPanel.set_sol_frame(SolarSystem.sol_position(), float(year))
	# And the stars that had formed by the save's year, which set_galaxy_seed has just dropped
	# with the rest of the last run's sky.  Admitted here, not on the first year tick: until then a
	# colony at a newborn star had no position, and that tick reported every one of them as newly
	# formed, so the swarm was woken at thousands of systems it had settled or passed long ago.
	# What the run itself still owed those stars is in the saved vn_freed.
	StarMapPanel.advance_star_formation(float(year))

	# A save written while Earth was one of its own colonies heals here.  The list is the
	# civilisation's OTHER worlds — _home_worlds puts Earth at the front of it — so Earth
	# appearing in it counts the home world twice everywhere the two are added together.
	while colonized_planets.has(HOME_WORLD):
		colonized_planets.erase(HOME_WORLD)

	# Dyson-swarm size.  Set the base value first so the Orbital Array migration in
	# the planet_buildings block below can add to it (older saves have no key → 0).
	#
	# Clamped to what the lanes can actually hold: the lane geometry is a constant, and when it
	# changes a save written under the old one can name more collectors than there are slots.
	# The renderer already clamps what it draws, so without this the count simply read as more
	# than the maximum for the rest of the run.
	solar_satellites_deployed = clampi(
		SaveSchema.whole(data.get("solar_satellites_deployed"), 0), 0, _swarm_max())

	ResearchTree.load_tree(ResearchTreeData.build())
	if data.has("research") and data["research"] is Dictionary:
		ResearchTree.load_state(data["research"])

	stats["current_population"] = SaveSchema.num(data.get("population"),
		float(stats.get("current_population", EARTH_NATURAL_K)))
	_people_ever_lived = SaveSchema.num(data.get("people_ever_lived"), PEOPLE_EVER_LIVED_1945)

	if data.has("planet_buildings") and data["planet_buildings"] is Dictionary:
		planet_buildings = _buildings_from_counts(data["planet_buildings"])
		# Migrate renamed buildings so older saves keep their structures — and what is queued
		# and switched off under the old name with them (_rename_saved_buildings).
		_rename_saved_buildings()
		# Retired "Orbital Array" infrastructure → deployed Solar Satellites.  Each old
		# array was 24 swarm collectors, so carry that forward, then drop the buildings.
		var _migrated_arrays: int = 0
		for _pname: String in planet_buildings:
			var _list: Array = planet_buildings[_pname]
			while _list.has("Orbital Array"):
				_list.erase("Orbital Array")
				_migrated_arrays += 1
		# Runs after the renames above, so a save still carrying the old "Storage Depot" name is
		# caught as well.  Matter Depots are ground infrastructure and are no longer buildable in solar orbit.  Any
		# an older save left around the Sun move to Earth rather than being destroyed: storage is
		# a global pool, so every unit of capacity they were bought for survives the move — they
		# simply end up standing somewhere they are allowed to stand.
		var _sun_depots: int = 0
		if planet_buildings.has("sun"):
			var _sun: Array = planet_buildings["sun"]
			var _kept: Array = []
			for _b: String in _sun:
				if _b == "Matter Depot":
					_sun_depots += 1
				else:
					_kept.append(_b)
			planet_buildings["sun"] = _kept
		if _sun_depots > 0:
			if not planet_buildings.has("earth"):
				planet_buildings["earth"] = []
			var _earth_list: Array = planet_buildings["earth"]
			for _i in range(_sun_depots):
				_earth_list.append("Matter Depot")

		# The Shkadov thruster used to be a FLEET of statite segments, each covering five
		# hundredths of a percent of the star's sky, and a save can hold hundreds of them.  It
		# is ONE mirror now (buildings.gd "max_count") at a hundred times the coverage per
		# structure — so the one kept is worth the hundred it replaces — and the biggest tier
		# standing is what is kept.  Nothing is refunded, which is what every other retirement
		# here does.
		#
		# Without this a loaded fleet would sit over its cap for ever: build_room refuses more
		# but nothing takes the extras away, and the coverage saturates at a full sky, which is
		# a thruster sixteen times stronger than anything buildable.
		#
		# The active-count entries for the mirror go with them, so the one kept comes back
		# SWITCHED ON.  A fleet left idle would otherwise restore as a single idle mirror, which
		# is the exact failure save_schema.gd's own header is about: a reloaded thruster that stops
		# working with nothing on screen to say why.
		if planet_buildings.has("sun"):
			var _mirror_tiers: Array = BuildingData.tiers("Shkadov Mirror")
			var _sun_roster: Array = planet_buildings["sun"]
			var _biggest: int = -1
			for _b: String in _sun_roster:
				_biggest = maxi(_biggest, _mirror_tiers.find(_b))
			if _biggest >= 0:
				var _without_mirrors: Array = []
				for _b: String in _sun_roster:
					if not _mirror_tiers.has(_b):
						_without_mirrors.append(_b)
				_without_mirrors.append(str(_mirror_tiers[_biggest]))
				planet_buildings["sun"] = _without_mirrors
				var _sun_active: Dictionary = active_buildings.get("sun", {})
				for _t: String in _mirror_tiers:
					_sun_active.erase(_t)

		if _migrated_arrays > 0:
			solar_satellites_deployed = clampi(
				solar_satellites_deployed + _migrated_arrays * 24, 0, _swarm_max())
		# Guarantee Earth keeps at least one Biomass Burner (soft-lock guard) — while there is an
		# Earth.  One the Sun has swallowed or that has been taken apart holds nothing, and a
		# burner put there powered a world that is not there.
		var _earth: Array = planet_buildings.get("earth", [])
		if not _earth.has("Biomass Burner") and not _world_gone(HOME_WORLD):
			_earth.append("Biomass Burner")
			planet_buildings["earth"] = _earth

	# Launched panels never outnumber the slots the built arrays leave: the invariant the launch
	# path keeps on every arrival.  A save written past it came back over-full, and since the sky
	# draws at most the cap, the surplus was panels nobody could take down — demolishing a built
	# array removed one from a pile the swarm never showed.  The sandbox wrote exactly that: a
	# full swarm of launched panels plus a lane of every array tier on top.  Built arrays keep
	# their slots because they are the ones the player can manage.
	solar_satellites_deployed = clampi(solar_satellites_deployed, 0,
		maxi(0, _swarm_max() - _swarm_built()))

	# Now that the Sun's roster is real, the shades can follow it.  This used to run two hundred
	# lines earlier, against whatever roster happened to be in memory from before the load.
	_sync_star_shades()

	# Standing storage limits.  Values are re-floated because JSON restores them as untyped
	# numbers, and _enforce_keep_limits compares them against gram floats every tick.
	var cd: Variant = data.get("contact_doctrine")
	contact_doctrine = str(cd) if cd is String else DoctrineData.DEFAULT_ID
	# Older saves predate the setting: one of each, which is what the launch dialog always began at.
	weapon_defaults = {"Missile": 1, "Berserker": 1, "Warship": 1}
	var wd: Variant = data.get("weapon_defaults")
	if wd is Dictionary:
		for item: String in weapon_defaults.keys():
			weapon_defaults[item] = clampi(SaveSchema.whole((wd as Dictionary).get(item), 1),
				1, WEAPON_DEFAULT_MAX)
	# _vn_resume_idx and _vn_resume_year are the table's, and decoded above.
	_vn_seeds = {}
	_vn_pending.clear()
	_vn_head = 0
	_vn_freed.clear()
	if data.has("vn_seeds") and data["vn_seeds"] is Array:
		for k in data["vn_seeds"]:
			_vn_seeds[str(k)] = true
	else:
		# Older save: it has no record of which arrivals actually replicated, so take every
		# lineage it does know about.  A handful will be arrivals that founded nothing, and
		# _vn_replicate simply finds them nothing to do.
		for k: String in _vn_orders:
			_vn_seeds[k] = true
	# Each sliced pass resumes where the save left it, inside the list it walks.  The lists are
	# the saved ones in the saved order, so this only moves a cursor a damaged or hand-edited file
	# put past the end.
	_vn_resume_idx = clampi(_vn_resume_idx, 0, maxi(_vn_seeds.size() - 1, 0))
	# The work queues: lineages waiting to send their next generation, and systems freed by our
	# weapons or newly formed that wait for the nearest colony.  Nothing rebuilds either.
	# _vn_resume brings back a few seeds a pass, and a freed system lies inside settled space
	# whose colonies left _vn_seeds when they ran out of targets, so one dropped here was never
	# taken.  An older save has neither, and starts with both empty.
	if data.get("vn_pending") is Array:
		for k in data["vn_pending"]:
			_vn_pending.append(str(k))
	if data.get("vn_freed") is Array:
		for k in data["vn_freed"]:
			_vn_freed.append(str(k))
	if sidebar and sidebar.automation_panel:
		sidebar.automation_panel.set_doctrine(contact_doctrine)
	_heat_alerted = false
	_labor_alerted = false

	if data.has("resources") and data["resources"] is Dictionary:
		for key in data["resources"]:
			# One that is not a number keeps what the research tree's own copy of the pool said.
			if SaveSchema.is_num(data["resources"][key]):
				ResearchTree.resources[key] = float(data["resources"][key])
	_laser_charge = 0.0       # saved inside the reserve; the first frame charges the array again
	_laser_charged_year = INF

	# Each flight's dates go back on the calendar as the clock's did: arrivals, the craft and the
	# launch board all turn them into absolute days.  A record that is not a record is dropped.
	active_launches = []
	if data.get("active_launches") is Array:
		for l: Variant in data["active_launches"]:
			if l is not Dictionary:
				continue
			var rec: Dictionary = l
			for side: String in ["start", "end"]:
				var mk: String = side + "_month"
				var dk: String = side + "_day"
				if not (rec.has(mk) or rec.has(dk)):
					continue
				var cal: Array = _calendar_date(SaveSchema.year_of(rec.get(side + "_year"), year),
					SaveSchema.whole(rec.get(mk), 0), SaveSchema.whole(rec.get(dk), 0))
				if rec.has(mk):
					rec[mk] = cal[1]
				if rec.has(dk):
					rec[dk] = cal[2]
			active_launches.append(rec)
	# Reserved swarm slots = Solar Deployment crafts still in flight.
	_pending_swarm = 0
	for _l in active_launches:
		if str(_l.get("status", "")) == "active" and SaveSchema.whole(_l.get("payload"), 0) > 0:
			_pending_swarm += SaveSchema.whole(_l.get("payload"), 0)

	_next_launch_id = SaveSchema.whole(data.get("next_launch_id"), active_launches.size() + 1)

	colonized_stars = []
	if data.has("colonized_stars") and data["colonized_stars"] is Array:
		for sname in data["colonized_stars"]:
			colonized_stars.append(str(sname))
	_resync_colonized_stars()
	_allegiance_cursor = clampi(_allegiance_cursor, 0, maxi(colonized_stars.size() - 1, 0))
	_econ_cursor = clampi(_econ_cursor, 0, maxi(colonized_stars.size() - 1, 0))
	_recheck_sol_cell()
	_migrate_compute_alloc()
	_migrate_star_drift()
	_migrate_faction_known()
	_migrate_first_hostile(data)
	_drop_unknown_clusters()
	# Per-world populations.  Older saves (no world_pop) fall back to attributing the whole
	# saved headcount to Earth plus a seed on each colony.
	world_pop = {}
	if data.has("world_pop") and data["world_pop"] is Dictionary:
		# A world whose figure is not a number (a NaN, written as null) gets the seed an older save
		# gives each colony below, rather than being left a colony with nobody on it.
		for k: String in data["world_pop"]:
			world_pop[k] = SaveSchema.num(data["world_pop"][k], COLONY_SEED_POP)
	else:
		world_pop["earth"] = float(stats.get("current_population", 2_300_000_000.0))
		for cp in colonized_planets:
			world_pop[str(cp)] = COLONY_SEED_POP
		for cs in colonized_stars:
			world_pop[str(cs)] = COLONY_SEED_POP
	# Earth always has someone on it — unless there is no Earth.
	if not world_pop.has("earth") and not _world_gone(HOME_WORLD):
		world_pop["earth"] = MIN_POPULATION
	stats["current_population"] = _total_population()
	_regions = {}
	if data.has("regions") and data["regions"] is Dictionary:
		for k: String in data["regions"]:
			if data["regions"][k] is not Dictionary:
				continue
			var rec: Dictionary = data["regions"][k]
			_regions[k] = {
				"colonized":   SaveSchema.num(rec.get("colonized"), 0.0),
				"pop":         SaveSchema.num(rec.get("pop"), 0.0),
				"colonizable": SaveSchema.num(rec.get("colonizable"), 0.0),
			}
	star_factions = {}
	if data.has("star_factions") and data["star_factions"] is Dictionary:
		for k: String in data["star_factions"]:
			star_factions[k] = str(data["star_factions"][k])
		_migrate_attitudes()
	else:
		_seed_star_factions()   # older save: assign fresh alien presence
	# Alien detection/expansion state.  Older saves (star_factions but no signature epochs)
	# fall back to fresh epochs so their signals are still en route.
	_alien_since = {}
	if data.has("alien_since") and data["alien_since"] is Dictionary:
		# A signature epoch that is not a number is worked out afresh, as an older save's are.
		for k: String in data["alien_since"]:
			var since: Variant = data["alien_since"][k]
			_alien_since[k] = float(since) if SaveSchema.is_num(since) else \
				float(year) - _star_distance_ly(k) - _roll_range("alien_epoch", 0.0, 800.0, k.hash())
	else:
		for k: String in star_factions:
			_alien_since[k] = float(year) - _star_distance_ly(k) - _roll_range("alien_epoch", 0.0, 800.0, k.hash())
	_alien_fired = {}
	if data.has("alien_fired") and data["alien_fired"] is Dictionary:
		for k: String in data["alien_fired"]:
			if data["alien_fired"][k] is not Dictionary:
				continue
			var rec: Dictionary = data["alien_fired"][k]
			_alien_fired[k] = {
				"missiles":   SaveSchema.whole(rec.get("missiles"), 0),
				"berserkers": SaveSchema.whole(rec.get("berserkers"), 0),
			}

	# An entry that is not a number is left out, as if the save predated it: Earth and the planets
	# are back-filled below as an older save's are.
	_colonized_year   = {}
	_split_thresholds = {}
	if data.has("colonized_year") and data["colonized_year"] is Dictionary:
		for k: String in data["colonized_year"]:
			if SaveSchema.is_num(data["colonized_year"][k]):
				_colonized_year[k] = Years.held(data["colonized_year"][k])
	if data.has("split_thresholds") and data["split_thresholds"] is Dictionary:
		for k: String in data["split_thresholds"]:
			if SaveSchema.is_num(data["split_thresholds"][k]):
				_split_thresholds[k] = int(data["split_thresholds"][k])
	# Earth's lineage clock starts at the 1945 game epoch.
	if not _colonized_year.has("earth"):
		_colonized_year["earth"]   = 1945
		_split_thresholds["earth"] = _roll_int("split_threshold", 500_000, 1_000_000, "earth".hash())
	# Back-fill colonies that pre-date this save format — treat them as
	# freshly colonised so the split will fire after a further 500k–1M years.
	for planet_name: String in colonized_planets:
		if not _colonized_year.has(planet_name):
			_colonized_year[planet_name]   = year
			_split_thresholds[planet_name] = _roll_int("split_threshold", 500_000, 1_000_000, planet_name.hash())

	# Restore which bodies have been surveyed (planet-bar unlocks).

	policies = PoliticsData.default_state()
	_pop_cap_mult_cache = -1.0
	if data.has("policies") and data["policies"] is Dictionary:
		for key: String in data["policies"]:
			# Only policies that still exist: older saves carry retired ones (the space policies).
			# A setting of the wrong sort keeps its default: the politics page reads each one as
			# the toggle or slider it is.
			if policies.has(key):
				var pv: Variant = data["policies"][key]
				policies[key] = SaveSchema.flag(pv, policies[key]) if policies[key] is bool \
					else SaveSchema.num(pv, float(policies[key]))
	_pop_cap_mult_cache = -1.0
	politics_page.load_policies(policies)

	# Same for achievements: `dont_go_extinct` was a slug of the old title and is `kardashev`
	# now, so a save from before the rename carries an id nothing can display, which would still
	# be counted in the "N of M" the run record prints.
	for id: String in achievements_earned.keys():
		if not AchievementData.exists(id):
			achievements_earned.erase(id)

	# Founding stocks, validated rather than trusted.  The schema copies the dictionaries
	# verbatim, so a hand-edited file, a stock id that has since been renamed, or a save from
	# before any of this existed all arrive here — and every one of them has to come out as a
	# stock the accessors can read.  Earth is the baseline if the file never said otherwise.
	_world_stock = {}
	# The post, validated rather than copied.  A record that does not parse is dropped, which
	# reads as never having heard from that colony — and believed_colonies() takes silence as
	# "nothing is being believed" rather than as "still ours", so a mangled file loses a ghost
	# rather than inventing one.
	_colony_news = {}
	if data.get("colony_news") is Dictionary:
		for star: String in (data["colony_news"] as Dictionary):
			var rv: Variant = (data["colony_news"] as Dictionary)[star]
			if not (rv is Dictionary):
				continue
			var r: Dictionary = rv
			_colony_news[star] = {
				"at": SaveSchema.num(r.get("at"), float(year)),
				"pop": maxf(SaveSchema.num(r.get("pop"), 0.0), 0.0),
				"loyalty": clampf(SaveSchema.num(r.get("loyalty"), 1.0), 0.0, 1.0),
				"gone": SaveSchema.flag(r.get("gone"), false),
				"tx": SaveSchema.num(r.get("tx"), -1.0),
				"tx_pop": maxf(SaveSchema.num(r.get("tx_pop"), 0.0), 0.0),
				"tx_loyalty": clampf(SaveSchema.num(r.get("tx_loyalty"), 1.0), 0.0, 1.0),
				"tx_gone": SaveSchema.flag(r.get("tx_gone"), false),
			}
	# The removal ledger, validated rather than copied: it is nested two deep and a hand-edited
	# or truncated file must not leave a layer holding a string where grams should be.
	_body_removed = {}
	if data.get("body_removed") is Dictionary:
		for body: String in (data["body_removed"] as Dictionary):
			var layers: Variant = (data["body_removed"] as Dictionary)[body]
			if not (layers is Dictionary):
				continue
			var clean: Dictionary = {}
			for layer: String in (layers as Dictionary):
				var compounds: Variant = (layers as Dictionary)[layer]
				if not (compounds is Dictionary):
					continue
				var m: Dictionary = {}
				for compound: String in (compounds as Dictionary):
					var g: float = SaveSchema.num((compounds as Dictionary)[compound], 0.0)
					if g > 0.0:
						m[compound] = g
				if not m.is_empty():
					clean[layer] = m
			if not clean.is_empty():
				_body_removed[body] = clean
	# A loaded world shows what has been taken out of it, and one taken apart entirely is gone, as
	# it was the moment its last layer came off (_finish_disassembly).  After the ledger above, not
	# before it: a real load runs on a fresh scene, where the ledger is empty until this point.
	_sync_all_disassembly_visuals()
	# So is one the Sun has swallowed.  The record is saved and the scene is not, and the yearly
	# check only walks the planets inside the photosphere as it is now: once the giant had shrunk
	# back, a load drew the swallowed worlds again, clickable, with nothing on them.
	var bodies := get_node_or_null("WorldRoot/Planets")
	for body: String in _disassembled.keys() + _engulfed_planets.keys():
		var bnode: Node = bodies.get_node_or_null(body) if bodies else null
		if bnode and bnode.has_method("engulf"):
			bnode.engulf()
	if data.has("world_stock") and data["world_stock"] is Dictionary:
		for w: String in (data["world_stock"] as Dictionary):
			_world_stock[w] = StockData.normalise((data["world_stock"] as Dictionary)[w])
	if not _world_stock.has(HOME_WORLD):
		_world_stock[HOME_WORLD] = StockData.baseline()
	_adapt_cursor = clampi(_adapt_cursor, 0, maxi(_world_stock.size() - 1, 0))
	var order: Dictionary = StockData.normalise(data.get("colony_stock", null))
	colony_stock = {"founders": str(order["founders"]),
		"traits": (order["traits"] as Array).duplicate()}
	# A save written before traits existed holds life histories in the archive, and those are
	# not traits — normalise drops them off the worlds, and they are dropped here too so an old
	# run does not carry three dead entries around for ever.
	#
	# By NAME and not by "anything that is not a trait": an id this build does not recognise may
	# be one a later build adds back, and silently eating unknown keys on every load would make
	# the archive lossy across versions.  Nothing downstream trusts the archive anyway —
	# splice_block_reason and _check_lineage_transfers both test is_trait — so a stale key is
	# untidy rather than dangerous, and that is the right trade for a save file.
	for k: String in LEGACY_LIFE_HISTORIES:
		lineage_archive.erase(k)
	# Rebuilt on the first population tick; until then _combine_production falls back to the
	# plain headcount rather than reading a zero.
	_pop_weighted_compute = 0.0
	_pop_weighted_compute_sol = 0.0
	_pop_weighted_life = 1.0
	# Rebuild the evolution tree from the saved lineage map, { world → the world it descends from,
	# or "" for the baseline }.  Kept in the file's order, which is the order the lineages diverged
	# in; the tree is replayed parents first whatever that order is (add_planet_variants), because
	# a file written with sorted keys does not keep it.
	_variant_parent = {}
	evolution_ui.reset_to_baseline()
	if data.has("variant_parent") and data["variant_parent"] is Dictionary:
		for world: String in data["variant_parent"]:
			var pv: Variant = data["variant_parent"][world]
			_variant_parent[world] = str(pv) if pv is String else ""
		evolution_ui.add_planet_variants(_variant_parent)
	_check_population_splits()

	if data.has("stats_history") and data["stats_history"] is Dictionary:
		statistics_page.load_save_data(data["stats_history"])

	# compound_inventory is per-planet { planet → { compound → grams } }.  Older
	# saves stored a flat { compound → grams } global pool — attribute that to Earth.
	compound_inventory = {}
	if data.has("compound_inventory") and data["compound_inventory"] is Dictionary:
		var saved_inv: Dictionary = data["compound_inventory"]
		# Per planet if any entry is a planet's store, not only the first: a damaged entry first in
		# the file read the whole inventory as the flat format, and every other world's store as a
		# compound.  A world whose store is not a record, and an amount that is not a number, are
		# left out.
		var is_per_planet: bool = saved_inv.values().any(func(v: Variant) -> bool: return v is Dictionary)
		if is_per_planet:
			for pname: String in saved_inv:
				if saved_inv[pname] is not Dictionary:
					continue
				var pinv: Dictionary = {}
				for compound in (saved_inv[pname] as Dictionary):
					if SaveSchema.is_num(saved_inv[pname][compound]):
						pinv[compound] = float(saved_inv[pname][compound])
				compound_inventory[pname] = pinv
		else:
			var earth_inv: Dictionary = {}
			for compound in saved_inv:
				if SaveSchema.is_num(saved_inv[compound]):
					earth_inv[compound] = float(saved_inv[compound])
			compound_inventory["earth"] = earth_inv
	# The Matter pool is what the solar system's stores hold, so it is taken from them and not
	# from the save.  A save from before the cap held the stores carried a pool clamped to the cap
	# over stores far past it, and one with colonies counted their stockpiles in as well.
	ResearchTree.resources["minerals"] = _solar_matter_total()

	if data.has("production_jobs") and data["production_jobs"] is Array:
		_production_jobs = data["production_jobs"].duplicate(true)
		production_panel.load_jobs(_production_jobs)
	else:
		_production_jobs = []
		production_panel.load_jobs([])

	if data.has("automation_rules") and data["automation_rules"] is Array:
		_automation_rules = (data["automation_rules"] as Array).duplicate(true)
		# A rule keeping N of a renamed building would otherwise look for it for ever, and
		# build nothing.
		for _rule_v in _automation_rules:
			if _rule_v is Dictionary and (_rule_v as Dictionary).has("building"):
				_rule_v["building"] = BuildingData.renamed_building(str(_rule_v["building"]))
	else:
		_automation_rules = []
	_supply_routes = _clean_supply_routes(data.get("supply_routes") if data.get("supply_routes") is Dictionary else {})
	for _route: Dictionary in _supply_routes.values():
		_pending_swarm += int(_route["units_out"])   # slots its arrays on the road hold
	if sidebar and sidebar.automation_panel:
		sidebar.automation_panel.load_rules(_automation_rules)

	# A world that is gone holds nothing.  Engulfment used to take a world's people and colony
	# status and leave its roster, build queue and switched-on counts, so a save from then holds a
	# dead Mercury whose farms and data centres produce for the rest of the run.  Such a world is
	# cleared here as it would be cleared now — after every holding has been loaded, so all of it
	# goes.
	var held: Dictionary = {}
	for d: Dictionary in [planet_buildings, build_queue, active_buildings, world_pop]:
		for b in d:
			held[str(b)] = true
	for cp in colonized_planets:
		held[str(cp)] = true
	for job in _production_jobs:
		if job is Dictionary:
			held[str((job as Dictionary).get("planet", ""))] = true
	var dead_cleared: bool = false
	for b: String in held:
		if b != "" and _world_gone(b):
			_clear_world_holdings(b)
			dead_cleared = true
	if dead_cleared:
		_invalidate_pop_parts()
		stats["current_population"] = _total_population()

	# Asteroid-impact schedule (old saves: schedule a fresh one from the current year).
	_next_impact_year = SaveSchema.year_of(data.get("next_impact_year"),
		Years.add(year, _roll_int("impact_schedule", _impact_gap_min(), _impact_gap_max(), year)))
	_impact_cooldown_ms = 0
	_next_pandemic_year = SaveSchema.year_of(data.get("next_pandemic_year"),
		Years.add(year, _roll_int("pandemic_schedule", PANDEMIC_GAP_MIN, PANDEMIC_GAP_MAX, year)))
	_pandemic_cooldown_ms = 0
	_next_nuclear_year = SaveSchema.year_of(data.get("next_nuclear_year"),
		Years.add(year, _roll_int("nuclear_schedule", NUCLEAR_GAP_MIN, NUCLEAR_GAP_MAX, year)))
	_nuclear_cooldown_ms = 0
	_next_ai_year = SaveSchema.year_of(data.get("next_ai_year"),
		Years.add(year, _roll_int("ai_schedule", AI_GAP_MIN, AI_GAP_MAX, year)))
	_ai_cooldown_ms = 0
	_pending_event_notifications = []

	_mark_prod_dirty()
	# Rebuild the roster-derived caches NOW rather than waiting for the first unpaused frame.
	# A load leaves the game paused, and _process returns early while paused, so anything that
	# only refreshes on the production pass stayed at its default until the player pressed play —
	# the star's shade and mirror coverage among them, which left a loaded thruster inert and its
	# aiming button hidden.
	_recompute_production_cache()
	# The rungs the loaded year has reached are where the run starts, not something it has just
	# earned.  _ready counted them at the scene's default year, so without this a far-future save
	# announced its top speed as new on every load.
	_speed_tiers_unlocked = unlocked_speed_tiers()
	# The speed is not saved.  It starts where the settings say a run starts, as in
	# start_new_game, clamped to the rungs this year has reached — so "fastest unlocked" resumes a
	# deep-time save at its fastest rather than at 1×, and the other settings resume at theirs.
	set_speed_tier(settings_menu.get_default_speed_tier() if settings_menu else 0)
	# The clock, and the bodies put at its date, before the craft are put back among them.  The
	# Sun's size and the swarm's lanes are read off SolarSystem.current_year, which until here is
	# whatever year the autoload last held: after a deep-time run a reloaded carrier aimed at a
	# Sun sixteen times the size.
	_update_timescale()
	_sync_bodies_to_date()
	_respawn_launch_craft()
	# Pre-compute storage caps from loaded buildings so the first _process tick
	# doesn't clamp resources below what the player's infrastructure supports.
	_cached_storage_caps = _compute_storage_caps()
	# The map's settled-tile cache is keyed on the year alone, and a load can land on the year it
	# was last built for with a different galaxy behind it.
	_tile_presence_year = -1
	# The telescopes' reach goes back with the sky (StarMapPanel._reset_run_sky drops it).  It is
	# otherwise pushed only while the star map is open, so which stars a loaded run could resolve
	# hung on whether the player had opened the map yet.  What the run had already seen comes
	# back first: today's telescopes and colonies may reach less far than they once did.
	var seen_ly: Variant = data.get("observation_range_ly", 0.0)
	if seen_ly is float or seen_ly is int:
		StarMapPanel.set_observation_range(float(seen_ly))
	# The colony reach is kept between pushes, and the colonies it was counted over were the last
	# run's: a load into a scene that had held another run went on seeing as far as that one did.
	_obs_sol = Vector3(INF, INF, INF)
	_push_observation_range()
	_sync_human_intel()
	# Start paused so the player can orient before time begins running.
	SolarSystem.paused = true
	# The sandbox slot is regenerated every time the start menu opens, so a run loaded from it is
	# not that slot: it saves under a name of its own, like a new run.
	if path == SandboxSave.SAVE_PATH:
		GameSession.current_save_path = ""
	print("Loaded from %s" % path)
	return true

## Refresh the stats dict with the latest live values so set_stats() and
## push_snapshot() always see current resource totals.
# ── Population model ────────────────────────────────────────────────────────────

## Carrying capacity from currently available resources.  Earth's biosphere is a
## fixed floor; off-world population needs both habitat (colonies) and life
## support (energy + minerals output), limited by whichever resource is scarcer.
## Total carrying capacity = sum of every inhabited world's own capacity.
func _population_capacity() -> float:
	var total: float = 0.0
	for w: String in _inhabited_worlds():
		total += _world_capacity(w)
	return total

## Earth's carrying-capacity multiplier from atmospheric CO₂: 1.0 when pristine,
## falling smoothly toward 0 as CO₂ builds (no random roll — a deterministic ceiling).
func _climate_capacity_factor() -> float:
	var co2: float = float(atmospheric_co2.get("earth", 0.0))
	# setup_climate widens or narrows the CO2 a biosphere absorbs before its ceiling falls.
	var warming: float = co2 / (CO2_K_HALF * setup_climate)
	# The other side of the same balance is the light Earth never receives — whether the shades
	# took it or the star stopped making it.  Dimming Sol is not a free way to buy time: lift a
	# quarter of it away and the biosphere is working with a third of its sunlight.
	#
	# The penalty is on the NET, so shading a warmed Earth back to neutral restores the ceiling,
	# and cooling past neutral drops it again — an iced world is as hostile as a cooked one.  A
	# pristine Sun with no shades sits at exactly 1.0 of the epoch's light, which leaves this the
	# expression it has always been.
	var dimming: float = clampf(1.0 - SolarSystem.insolation_at_earth(float(year)), 0.0, 1.0)
	var cooling: float = dimming * StarModel.SHADE_OFFSET_PER_FRACTION
	return maxf(0.05, 1.0 / (1.0 + absf(warming - cooling)))

## Everyone eats.  A world draws from its own larder in proportion to what it holds, so no
## single foodstuff is exhausted while others sit full.  What it cannot cover is hunger, and
## hunger kills: the unfed fraction dies off at STARVATION_RATE, which is slow enough to be
## a crisis the player can still answer and fast enough that ignoring it ends the run.
func _consume_food(delta_days: float) -> void:
	if delta_days <= 0.0:
		return
	# Walked over world_pop itself, and the interstellar colonies — which is nearly all of them
	# in a late run — turned away FIRST.  Reading a population and clearing a famine record for
	# tens of thousands of worlds that were about to be skipped anyway was most of what this
	# cost; `famine` is almost always empty, so even the erase is guarded.
	var starved: float = 0.0
	# Driven from the worlds that are actually FED rather than from every world there is.
	#
	# Interstellar colonies are modelled as self-sufficient (see _world_capacity): they have no
	# roster and no inventory here, so they grow their own and are never fed from a stockpile —
	# and they never acquire a famine record either, which is why none has to be cleared. At
	# fifteen thousand of them, walking the lot to reject all but ten cost as much as the work.
	for world: String in _system_pop_worlds():
		var pop: float = float(world_pop.get(world, 0.0))
		if pop <= 0.0:
			_famine.erase(world)
			continue
		var need: float = pop * FOOD_PER_CAPITA * delta_days
		if need <= 0.0:
			continue
		var inv: Dictionary = _planet_inv(world)
		var have: float = 0.0
		for fk: String in FOOD_TYPES:
			have += maxf(0.0, float(inv.get(fk, 0.0)))
		var eaten: float = minf(have, need)
		# Draw proportionally across whatever is in store.
		if eaten > 0.0 and have > 0.0:
			var share: float = eaten / have
			for fk: String in FOOD_TYPES:
				var held: float = maxf(0.0, float(inv.get(fk, 0.0)))
				if held > 0.0:
					_deduct_stockpile(fk, held * share, world)
		var unfed: float = clampf(1.0 - eaten / need, 0.0, 1.0)
		if unfed <= 0.0:
			_famine.erase(world)
			continue
		_famine[world] = unfed
		# The people the food did not reach die off at STARVATION_RATE, and nobody it did reach:
		# the hungry share decays exponentially, so a frame's deaths approach that share and never
		# pass it.  Exact when the food arrives evenly over the frame, so a year of one-day ticks
		# and a single year-long step lose the same people.  It was pop × (1 − e^(−rate × unfed ×
		# t)), a hazard on EVERYONE scaled by the shortfall, which over a long enough frame kills
		# the whole world for any shortfall at all: one 1B× frame at 99.9 % of the need emptied it,
		# and stepping from 1k× to 10k× turned a 3 % shortfall into a third of the world dead.
		var deaths: float = pop * unfed * (1.0 - exp(-STARVATION_RATE * delta_days / 365.25))
		# Not rounded to whole people: see _update_population.
		var left: float = maxf(0.0, pop - deaths)
		if left < 1.0:
			left = 0.0
		starved += pop - left
		world_pop[world] = left
	# Adjusted, not re-summed.  _update_population set this figure moments ago off a pass over
	# every world; starvation only ever takes people, and only from the handful of worlds that
	# are fed from a stockpile at all, so the difference is known without counting again.
	if starved > 0.0:
		stats["current_population"] = maxf(
			float(stats.get("current_population", 0.0)) - starved, 0.0)

# ── The population worklist ───────────────────────────────────────────────────
#
# world_pop split the way _update_population walks it: the solar-system worlds, which are grown
# every tick because what they hold moves as things are built on them, and the interstellar
# colonies dealt into POP_SLICES hands, one per tick.
#
# Prepared rather than filtered.  The loop used to iterate world_pop and skip seven entries in
# eight, which is a full traversal of the roster to do an eighth of its work — 15.7 ms a frame
# at fifteen thousand colonies, linear in the roster, and nearly all of it spent getting to the
# `continue`.
var _pop_parts: Array = []        # POP_SLICES arrays of interstellar colony names
var _pop_system: Array = []       # solar-system worlds, every tick
var _pop_parts_n: int = -1        # world_pop.size() when the split was last dealt

## Deal world_pop into the slices, if the split is missing or out of date.
##
## Rebuilt ONCE A CYCLE rather than once a frame — a full traversal every eight frames instead
## of every one — and immediately whenever the roster changes size, which is what a colony
## arriving or a world dying looks like. A membership change that keeps the size the same (one
## world settled in the same tick another is lost) is therefore picked up at the end of the
## cycle rather than at once, and a colony can miss a single cycle's growth that way. That is
## the same imprecision the slice already had and for the same reason: three percent a year
## over an eight-day step is nothing, and it corrects itself next cycle.
func _ensure_pop_parts(closing: bool) -> void:
	if _pop_parts.size() == POP_SLICES and not closing and world_pop.size() == _pop_parts_n:
		return
	_pop_parts = []
	for _i in range(POP_SLICES):
		_pop_parts.append([])
	_pop_system = []
	var i: int = 0
	for world: String in world_pop:
		if _col_star_set.has(world):
			(_pop_parts[i % POP_SLICES] as Array).append(world)
			i += 1
		else:
			_pop_system.append(world)
	_pop_parts_n = world_pop.size()


## Throw the split away, so the next population tick deals a fresh one.  For the callers that
## change the roster and should not wait for the cycle to come round — a load, a new game.
func _invalidate_pop_parts() -> void:
	_pop_parts = []
	_pop_parts_n = -1


## Advance population one logistic step over `delta_days` game-days toward the
## resource-driven capacity.  Uses the closed-form logistic solution, which is
## exact for a constant K and numerically stable for any step size — essential
## when a single frame can span millions of years at the fastest timescale.
func _update_population(delta_days: float) -> void:
	if delta_days <= 0.0:
		return
	var r: float = POP_GROWTH_PER_YEAR / 365.25 * PoliticsData.pop_growth_mult(policies)
	# One exponential per DISTINCT stock, not per world.
	#
	# Growth is a property of the founding stock now, so the decay factor is per world — and this
	# loop runs over thousands of them every tick, which is thousands of exp() calls for a figure
	# that only takes as many values as there are stocks.  Stocks are a small discrete set by
	# design (three founder groups x three life histories, see StockData), so the factor is
	# memoised on the stock's own growth multiplier and the loop below pays a dictionary probe.
	var decay_for: Dictionary = {}
	var decay: float = exp(-r * delta_days)        # the unselected baseline, and the fallback
	# Last tick's headcount, not this one's, for two questions: whether the species exists at
	# all, and what the running total is being carried from.  A figure one tick old answers
	# both, because this loop is the only thing that would have changed it.
	#
	# Worked out ONCE, and with the fallback branched rather than passed.
	#
	#   stats.get("current_population", _total_population())
	#
	# is what this used to say, and the comment above it noted that re-summing the roster for a
	# bool had cost four milliseconds a tick.  It still did: GDScript evaluates a call in the
	# DEFAULT ARGUMENT POSITION EAGERLY, whether the key is present or not, so the sum ran every
	# frame and the optimisation the comment described never happened.  At fifteen thousand
	# colonies it was 15 ms a frame — most of the cost of the whole tick — to compute a figure
	# that was then thrown away.
	# Grow each world's population logistically toward its OWN capacity (closed-form, exact at
	# any timescale).  An empty-but-habitable world is re-settled by migrants — but only while
	# the species survives somewhere; if nowhere is left, populations stay at zero (extinction).
	# Same fast path _world_capacity documents, taken here rather than through it: a colony with
	# nothing built on it has the one capacity every such colony has, and at this scale the two
	# function calls that would fetch it cost more than the arithmetic they do.
	var colony_k: float = COLONY_HABITAT_K * _pop_cap_mult()
	# Thinking and living are properties of a POPULATION, so both are accumulated here, weighted
	# by the people who actually hold them.  _combine_production and _life_expectancy read the
	# results O(1) rather than walking every world themselves.
	# Carried, not rebuilt: head starts from what the civilisation was last known to be and is
	# moved by the deltas of the worlds this tick actually touched.
	var head: float = float(stats.get("current_population", -1.0))
	if head < 0.0:
		head = _total_population()
	var species_alive: bool = head > 1.0
	# Walked over world_pop ITSELF rather than over _inhabited_worlds().
	#
	# They are the same set — a world gets its world_pop entry the moment it is settled, and the
	# prune folded in below is what keeps it that way — but _inhabited_worlds() builds a fresh
	# Array and a fresh Dictionary of every world each time it is asked, which at twenty thousand
	# colonies is ten milliseconds a tick spent restating what world_pop already says.
	#
	# Entries are only ever REASSIGNED in here, never added, so iterating while writing is safe;
	# anything to drop is collected and erased afterwards.
	# Hoisted out of the loop: a static call and a constant read on another class are not free
	# in GDScript, and this body runs tens of thousands of times a day.
	var mult_tbl: Dictionary = StockData.mult_table()
	var mult_base: Dictionary = StockData.mults_for("")
	var dfloor: float = StockData.DIVERSITY_FLOOR
	var dspan: float = 1.0 - dfloor
	_pop_slice = (_pop_slice + 1) % POP_SLICES
	var closing: bool = _pop_slice == 0
	_seat_habitat_worlds()   # before the split, which re-deals when world_pop changes size
	_ensure_pop_parts(closing)
	var stale: Array = []
	# This tick's worklist: every solar-system world, plus ONE SLICE of the colonies.
	#
	# The point of the split.  This loop used to walk world_pop itself and `continue` past seven
	# entries in eight, which meant a fifteen-thousand-colony roster cost a full dictionary
	# traversal every frame to do an eighth of a frame's work — measured at 15.7 ms, dead linear
	# in the roster and almost all of it spent reaching the skip.  Walking a prepared list of
	# the worlds this tick actually owes is the same work without the other seven eighths.
	var todo: Array = _pop_system + (_pop_parts[_pop_slice] as Array)
	for world: String in todo:
		# A colony erased from world_pop elsewhere (a strike, an uncolonise) is still named in
		# the partition until it is next rebuilt, so membership is checked rather than assumed.
		if not world_pop.has(world):
			continue
		var is_star: bool = _col_star_set.has(world)
		# The prune, still folded in here.  It only ever applies to solar-system worlds — an
		# interstellar colony is inhabited by definition and cannot be engulfed by Sol — and
		# those are in _pop_system, which is walked every tick, so nothing is pruned later than
		# it used to be.
		if not is_star and not _is_inhabited(world):
			stale.append(world)
			continue
		var span_days: float = delta_days if not is_star else delta_days * float(POP_SLICES)
		# Indexed, not .get(): the key is the one being iterated, so it is there by definition.
		var pop: float = float(world_pop[world])
		var pop_was: float = pop
		var stock: Dictionary = stock_of(world)
		# The multipliers worked out HERE rather than through the accessors.
		#
		# This loop runs over every inhabited world every day — tens of thousands of them in a
		# late run — and the accessors are written for callers that want one figure and do not
		# care what it costs: each re-derives the whole record and the bundled version allocates
		# a dictionary to hand several floats back. Inline it is one hash lookup, one multiply
		# apiece and nothing allocated at all.  realisation_of() would re-validate the whole
		# record to read one float out of it, and this loop already knows the record is good —
		# stock_of only ever returns a well-formed one.
		#
		# One lookup for a SET of traits, not one per trait: the record carries the cache key
		# for its own set and StockData has already worked the product out for all 42 legal
		# sets, so a stock holding three traits costs exactly what a stock holding none does.
		var srow: Dictionary = mult_tbl.get(stock.get("tkey", ""), mult_base)
		var real: float = dfloor + dspan \
			* clampf(float(stock.get("diversity", 1.0)), 0.0, 1.0)
		# What a world HOLDS is a property of its people as well as its ground: a population
		# spliced to run cold or to tolerate vacuum fits more of itself onto the same rock.
		#
		# Applied here as well as inside _world_capacity, because the common case never goes
		# near that function — an interstellar colony with nothing built on it reads the shared
		# colony_k instead, and that is most of the roster.
		var capm: float = maxf(1.0 + (float(srow.get("capacity", 1.0)) - 1.0) * real, 0.01)
		var k: float = colony_k * capm
		if not is_star or _cached_planet_hab.has(world):
			k = _world_capacity(world)
		if pop <= 0.0:
			if k > 1.0 and species_alive:
				# Migrants re-found the colony, and they come as the stock that is already
				# there — a world's lineage survives its population going to zero, which is
				# what makes a re-settled world still that world's people.
				pop = minf(k, StockData.pop_of(stock))
			else:
				world_pop[world] = 0.0
				continue
		var g: float = maxf(1.0 + (float(srow.get("growth", 1.0)) - 1.0) * real, 0.01)
		# Keyed on the growth multiplier AND which span it is for, because the two kinds of
		# world are advanced by different amounts in the same pass.
		var dkey: float = g if not is_star else -g
		var d: float = float(decay_for.get(dkey, -1.0))
		if d < 0.0:
			d = exp(-r * g * span_days)
			decay_for[dkey] = d
		var new_pop: float = k / (1.0 + (k / pop - 1.0) * d) if k > 0.0 else 0.0
		# Capacity is a CEILING, not merely something growth tends towards: a world that is
		# over its cap (because the cap fell — climate, a lost grid) sheds people down to it
		# rather than sitting above it.
		#
		# Kept with its fraction.  This runs every frame, and at 1x a frame is a fifteenth of a day,
		# in which a hundred thousand people grow by less than one: rounded down to whole people
		# each time, a minimal colony never grew at all, and a faster frame rate cost any small
		# world more.  Less than one person is nobody, so a dying world still empties.
		var held: float = clampf(new_pop, 0.0, k)
		if held < 1.0:
			held = 0.0
		world_pop[world] = held
		# head carries the DELTA of what changed this tick; the worlds not visited are
		# unchanged, so the running figure stays right without re-summing them.
		head += held - pop_was
		# The weighted sums accumulate across the cycle so that every world contributes ONCE.
		# A colony is visited once a cycle, on its own tick, so its visit is its contribution;
		# a solar-system world is visited every tick and would otherwise be counted eight
		# times, so it contributes on the tick the cycle closes.
		if is_star or closing:
			_pop_part_head += held
			var cw: float = maxf(1.0 + (float(srow.get("compute", 1.0)) - 1.0) * real, 0.01)
			_pop_part_compute += held * cw
			# `is_star` is already in hand and is exactly the distinction: the solar system is
			# the civilisation the player can act with this year.
			if not is_star:
				_pop_part_compute_sol += held * cw
			_pop_part_life += held \
				* maxf(1.0 + (float(srow.get("life", 1.0)) - 1.0) * real, 0.01)
	for s: String in stale:
		world_pop.erase(s)
	if closing:
		# A cycle has just covered every world, so the partials ARE a complete pass — published
		# whole, and the headcount with them, which also wipes any drift the per-tick deltas
		# picked up from populations changed outside this loop.
		#
		# Per-head averages, so a civilisation of one stock gets exactly that stock's figure and
		# nothing is scaled by how many people happen to be alive.
		_pop_weighted_compute = _pop_part_compute
		_pop_weighted_compute_sol = _pop_part_compute_sol
		_pop_weighted_life = _pop_part_life / _pop_part_head if _pop_part_head > 0.0 else 1.0
		head = _pop_part_head
		_pop_part_head = 0.0
		_pop_part_compute = 0.0
		_pop_part_compute_sol = 0.0
		_pop_part_life = 0.0
	# Mirror the total into stats for everywhere that reads a single global headcount.
	stats["current_population"] = maxf(head, 0.0)
	# No people left anywhere → extinction.  Humanity also survives in the statistical galaxy
	# regions, so a full collapse only ends the run once THOSE are empty too.
	if not game_over and stats["current_population"] + _region_population() < 1.0:
		var ending: Array = _collapse_ending()
		trigger_game_over(str(ending[0]), str(ending[1]))

func _refresh_stats() -> void:
	stats["year"]             = year
	stats["compute_rate"]     = _get_compute_rate()
	stats["science"]          = ResearchTree.resources.get("science",  0.0)
	stats["minerals"]         = ResearchTree.resources.get("minerals", 0.0)
	stats["energy"]           = ResearchTree.resources.get("energy",   0.0)
	stats["colony_count"]     = colonized_planets.size()
	# Galaxy-wide figures: the detailed worlds plus the statistical-region population/spread.
	stats["region_count"]     = _regions.size()
	stats["region_population"] = _region_population()
	# current_population IS that sum, written by whichever pass last moved a population — a
	# second walk over every world here was counting the same people twice a tick.  Recomputed
	# only before anything has set it, which is the first call of a run.
	var head: float = float(stats.get("current_population", -1.0))
	if head < 0.0:
		head = _total_population()
		stats["current_population"] = head
	stats["galaxy_population"] = head + _region_population()
	stats["life_expectancy"]  = _life_expectancy()
	stats["ai_autonomy"]      = _ai_capability
	stats["existential_risk"] = ai_exposure()
	stats["radiator_capacity"] = _cached_radiator_cap
	stats["grid_ratio"]        = _grid_ratio
	stats["link_capacity"]     = _link_capacity()
	stats["link_offered"]      = _link_offered
	stats["link_delivered"]    = _link_delivered
	stats["waste_heat"]        = _thermal_ratio * _cached_radiator_cap   # raw power draw (W)
	stats["thermal_ratio"]     = _thermal_ratio
	stats["entropy_exported"]  = entropy_exported
	stats["labor_staffing"]    = _mc_staffing()

func _fmt_year_hud() -> String:
	if SolarSystem.seconds_per_day < FAST_THRESHOLD:
		# Fast mode — months/days are meaningless, show compact year
		if float(year) >= 1.0e12:
			return TimelineCanvas.fmt_year(float(year))
		if year >= 1_000_000_000:
			return "%.3f B" % (float(year) / 1_000_000_000.0)
		if year >= 1_000_000:
			return "%.2f M" % (float(year) / 1_000_000.0)
		if year >= 10_000:
			# Thousands of years, rounded down: "%d K" is a truncated label, not a measurement.
			@warning_ignore("integer_division")
			var millennia: int = year / 1000
			return "%d K" % millennia
		return str(year)
	else:
		return "%s : %02d : %02d" % [year_text(year), month + 1, day + 1]

func _update_hud() -> void:
	# The star map's thruster controls, refreshed with the rest of the HUD.  This used to sit in
	# advance_day(), which meant the button only appeared while the clock was running day by day
	# — not while paused, and not in fast mode, which is most of when a thruster exists at all.
	if sidebar and sidebar.star_map and sidebar.star_map.visible:
		sidebar.star_map.set_thruster_state(SolarSystem.star_mirror_coverage > 0.0,
			SolarSystem.star_drift_dist_ly, SolarSystem.star_thrust_target)
	if time_label:
		time_label.text = _fmt_year_hud()

	var prod         := _get_total_production()
	var compute_rate := _get_compute_rate()
	# Each stored unit:  1 science = 1 FLOP  |  1 mineral = 1 Gram  |  1 energy = 1 Joule
	# Each rate unit:    compute → FLOP/s  |  minerals → Grams/day  |  energy → Watts
	var min_cap: float = _cached_storage_caps.get("minerals", 0.0)
	var en_cap:  float = _cached_storage_caps.get("energy",   0.0)
	var raw_load: float = _thermal_ratio * _cached_radiator_cap   # power drawn before curtailment
	# One box per resource: current amount on top, accumulation underneath (blank when there is
	# no accumulation — Compute is itself a rate, Heat is instantaneous).
	_set_res_box("compute", Units.format_si(compute_rate, "FLOP/s"), "")
	# A full store keeps nothing more the mines dig (_enforce_matter_cap), so the rate under it
	# is what they lift, not what the stores gain — and the bar says so.
	var matter_rate: String = "+%s" % Units.format_si(prod.get("minerals", 0.0), "g/day")
	if float(ResearchTree.resources.get("minerals", 0.0)) >= min_cap and min_cap > 0.0:
		matter_rate += "  · full"
	_set_res_box("minerals",
		"%s / %s" % [Units.format_si(ResearchTree.resources.get("minerals", 0.0), "g"),
			Units.format_si(min_cap, "g")],
		matter_rate)
	# Net of what the star lifters are burning, and say so: an enormous drain with no line item
	# would just look like the reserve leaking.  Net, too, of what the habitats, domes and powered
	# farms draw and of the disassemblers (net_energy_w): the reserve pays both, and left off,
	# the bar showed a surplus the reserve never saw.
	var stellar_draw: float = _star_lift_rate_w + _husbandry_rate_w
	var net_energy: float = net_energy_w()
	var energy_rate: String = "%s%s" % ["+" if net_energy >= 0.0 else "−",
		Units.format_si(absf(net_energy), "W")]
	if stellar_draw > 0.0:
		energy_rate += "  · star work %s" % Units.format_si(stellar_draw, "W")
	if _disasm_rate_w > 0.0:
		energy_rate += "  · disassembly %s" % Units.format_si(_disasm_rate_w, "W")
	_set_res_box("energy",
		"%s / %s" % [Units.format_si(ResearchTree.resources.get("energy", 0.0), "J"),
			Units.format_si(en_cap, "J")],
		energy_rate)
	_set_res_box("heat",
		"%s / %s" % [Units.format_si(raw_load, "W"), Units.format_si(_cached_radiator_cap, "W")], "")
	# Amber the Heat box when the grid is radiating-limited (draw over capacity).
	if _res_boxes.has("heat"):
		(_res_boxes["heat"]["value"] as Label).modulate = UIPalette.WARN \
			if _thermal_ratio > 1.02 else UIPalette.VALUE
	# Science lives on the research panel now, not the top bar.
	if research_ui and research_ui.has_method("set_science"):
		research_ui.set_science(
			ResearchTree.resources.get("science", 0.0), prod.get("science", 0.0))

## The pause menu's Save button.  Asks for a name rather than writing over default.json.
func _on_save_pressed() -> void:
	_ensure_save_dialog()
	_save_dialog.open(_default_save_name())


## What the name field starts as: the slot this run was loaded from if there is one, otherwise
## the year it has reached, which is the one fact that tells two saves of the same run apart.
func _default_save_name() -> String:
	var cur: String = str(GameSession.current_save_path)
	if cur != "":
		return cur.get_file().get_basename()
	return "Humanity %s" % Years.digits(year)


var _save_dialog: SaveDialog = null

func _ensure_save_dialog() -> void:
	if _save_dialog != null and is_instance_valid(_save_dialog):
		return
	_save_dialog = SaveDialog.new()
	_save_dialog.name = "SaveDialog"
	_save_dialog.save_requested.connect(_on_save_requested)
	add_child(_save_dialog)


## The dialog asked for a name.  Game decides where that goes and whether it worked, and the
## dialog shows whatever comes back — so what the player is told and what is on disk agree.
func _on_save_requested(slot: String) -> void:
	var path: String = SaveDialog.slot_path(slot)
	if path == "":
		if _save_dialog:
			_save_dialog.set_result(false, "That is not a usable name.")
		return
	# The start menu writes the sandbox slot afresh every time it opens, so a run saved there —
	# and every autosave after it, since saving names the run — would be replaced unannounced.
	if SaveDialog.is_reserved(slot):
		if _save_dialog:
			_save_dialog.set_result(false,
				"\"%s\" is the generated sandbox and is rewritten at every start. Choose another name." \
					% SaveDialog.sanitise(slot))
		return
	var ok: bool = save_game(path)
	if ok:
		# Saving NAMES the run: a later quick save, and the next load, go to this slot.
		GameSession.current_save_path = path
	if _save_dialog:
		_save_dialog.set_result(ok,
			"Saved as \"%s\"." % SaveDialog.sanitise(slot) if ok \
				else "Could not write that file.")

func _on_settings_pressed() -> void:
	settings_menu.visible = true

func _on_settings_closed() -> void:
	# Settings saved itself; nothing extra needed — game remains in its current pause state.
	pass

# ── Game event system ─────────────────────────────────────────────────────────


## Catch-up steps _next_on_schedule takes before it gives up on the chain and restarts it.
const SCHEDULE_CATCHUP_MAX: int = 256

## The entry after `due` on a catastrophe's schedule that the clock has not yet passed.
##
## The schedule is a chain: each entry rolls the gap to the next, salted with its own year, and
## forecast_events walks exactly that chain.  So a check takes its rolls from the entry it is
## handling and steps on from there, never from the year it happens to run in — which depends on
## frame timing, since a fast-mode frame crosses years and the real-time cooldown or a warning
## on screen holds a check back.  Restarting from the running year made the forecast wrong and
## let a reload re-roll the rock by landing the check on a different frame.
##
## Entries the clock has already outrun are passed over rather than banked: the cooldown is
## there to thin catastrophes at speed, and a bank would empty at one every five seconds long
## after the player slowed down.  Past SCHEDULE_CATCHUP_MAX of them the chain restarts from the
## present, which only a speed far beyond anything a forecast can be read at reaches.
##
## Past Years.FLOAT_AT a gap of decades can be smaller than the year can tell apart, and adding it
## leaves the date where it was; the chain restarts from the present at once rather than spinning
## through the catch-up on the spot.
func _next_on_schedule(due, tag: String, gap_min: int, gap_max: int):
	var nxt = Years.add(due, _roll_int(tag, gap_min, gap_max, due))
	var steps: int = 0
	while nxt < year:
		steps += 1
		var after = Years.add(nxt, _roll_int(tag, gap_min, gap_max, nxt))
		if steps > SCHEDULE_CATCHUP_MAX or after == nxt:
			return Years.add(year, _roll_int(tag, gap_min, gap_max, year))
		nxt = after
	return nxt

## What is left of a belt by mass, 0 to 1 — the main belt unless another is named.  The whole
## belt is one mineable layer.
func belt_remaining_fraction(body: String = AsteroidBelt.BODY_NAME) -> float:
	var base: Dictionary = (_body_composition(body) as Dictionary).get("crust", {})
	var total: float = 0.0
	for compound: String in base:
		total += float(base[compound])
	if total <= 0.0:
		return 0.0
	return clampf(_layer_mass_left(body, "crust") / total, 0.0, 1.0)


## How often major impacts come against untouched belts: the Oort cloud's comets at their full
## share, the Kuiper belt's scaled by what is left of it, and the asteroids' by what is left of
## the main belt.  1.0 until either is mined, so a run that never mines them keeps the schedule it
## always had.
func impact_rate_mult() -> float:
	return (IMPACT_COMET_SHARE - IMPACT_KUIPER_SHARE) \
		+ IMPACT_KUIPER_SHARE * belt_remaining_fraction(KuiperBelt.BODY_ID) \
		+ (1.0 - IMPACT_COMET_SHARE) * belt_remaining_fraction()


## The span the gap to the next impact is rolled in, lengthened as the belt is mined.  Every roll of
## the impact schedule goes through these — the strike, the forecast, a new run and a load — so the
## forecast keeps predicting the year the rock actually comes.
func _impact_gap_min() -> int:
	return int(round(float(IMPACT_GAP_MIN) / impact_rate_mult()))

func _impact_gap_max() -> int:
	return int(round(float(IMPACT_GAP_MAX) / impact_rate_mult()))


## Fire a major asteroid impact when the scheduled year arrives.  Rate-limited in
## real time so skipping through eons in fast mode can't trigger a flood of them.
func _check_asteroid_impact() -> void:
	if game_over or year < _next_impact_year:
		return
	# A warning is already on screen — hold this one.  Checked BEFORE the schedule below is
	# advanced, so the rock is postponed to the next tick rather than skipped: _raise_strike_threat
	# runs four lines earlier in the same tick body, and a second warning raised on top of the
	# first used to replace it and record the pause the first one took as the state to restore.
	if not _pending_threat.is_empty():
		return
	if Time.get_ticks_msec() < _impact_cooldown_ms:
		return   # too soon since the last strike (deep fast-forward guard)
	# The rock scheduled for this entry, however late the check reaches it (_next_on_schedule).
	var due = _next_impact_year
	_next_impact_year   = _next_on_schedule(due, "impact_schedule", _impact_gap_min(), _impact_gap_max())
	_impact_cooldown_ms = Time.get_ticks_msec() + IMPACT_REAL_COOLDOWN_MS
	_raise_asteroid_threat(due)

# ── Shelters ──────────────────────────────────────────────────────────────────

## How many people a world's Bunkers can carry through a catastrophe.
##
## The switched-on ones: a Bunker idled with the Active slider is not stocked or staffed, and it
## had shed its upkeep while still sheltering its full complement.
func _shelter_capacity(planet_name: String) -> float:
	var cap: float = 0.0
	for b_name: String in _planet_tally(planet_name):
		var per: float = float((_bdef_cache.get(b_name, {}) as Dictionary).get("shelter", 0.0))
		if per > 0.0:
			cap += per * float(active_count(planet_name, b_name))
	return cap

## The structures on a world that fly in orbit rather than stand on it, every level of them: what
## a rock that reaches the ground leaves alone.  Planet.INFRA_LANES is the list, less the ones it
## marks as standing on the ground of a world that has one.
func _orbiting_structures(planet_name: String) -> Array:
	var rocky: bool = str(PLANET_TYPES.get(planet_name, "rocky")) == "rocky"
	var orbital: Dictionary = {}
	for spec: Dictionary in Planet.INFRA_LANES:
		if not (rocky and bool(spec.get("ground", false))):
			orbital[str(spec["type"])] = true
	var out: Array = []
	for b_name: String in planet_buildings.get(planet_name, []):
		if orbital.has(Planet.lane_type_of(b_name)):
			out.append(b_name)
	return out

## The shelter structures standing on a world.  They are built to outlast the surface, so a
## catastrophe that levels everything else leaves these — and the people inside them.
func _surviving_shelters(planet_name: String) -> Array:
	var out: Array = []
	for b_name: String in planet_buildings.get(planet_name, []):
		if float((_bdef_cache.get(b_name, {}) as Dictionary).get("shelter", 0.0)) > 0.0:
			out.append(b_name)
	return out

## Survivors of a catastrophe on `planet_name`: whatever the death toll leaves, or everyone the
## world's shelters can hold — whichever is larger.  Shelters can't save people who were never
## there, so capacity is capped at the living population — and so is the MIN_POPULATION floor,
## which must never conjure survivors on a world smaller than it.
func _sheltered_survivors(planet_name: String, pop: float, kill_frac: float) -> float:
	var exposed: float = pop * (1.0 - kill_frac)
	var sheltered: float = minf(_shelter_capacity(planet_name), pop)
	return floorf(minf(pop, maxf(MIN_POPULATION, maxf(exposed, sheltered))))

## Whether a standing order covers this threat: the right world, and the right kind of thing
## coming at it.
##
## A defence rule answers the question the warning would otherwise stop the clock to ask. That
## is what makes it worth having — an interception is a decision with one sensible answer
## whenever the shot is affordable, and being asked it every time across a million years is the
## opposite of automation.
func _defence_covers(body: String, kind: String) -> bool:
	for rule_v in _automation_rules:
		var rule: Dictionary = rule_v
		if str(rule.get("type", "")) != "defend" or not bool(rule.get("enabled", true)):
			continue
		var where: String = str(rule.get("planet", ""))
		if where != AutomationPanel.DEFEND_ANY and where != body:
			continue
		if kind == "asteroid" and bool(rule.get("asteroids", false)):
			return true
		if kind != "asteroid" and bool(rule.get("weapons", false)):
			return true
	return false


## Take the shot without asking, when a standing order says to and it can be afforded.
##
## Returns false when there is no rule, no array or no energy — and then the warning goes up as
## it always did. A rule is an answer to the question, not a promise that the answer is yes:
## told to defend a world it cannot reach, the game still stops and says so.
func _auto_defend(body: String, kind: String) -> bool:
	if not _strike_target_stands(body) or not _defence_covers(body, kind):
		return false
	var cost: float = StarMapPanel.laser_energy(0.0)
	if not _has_orbital_laser() or _defence_energy() < cost:
		return false
	_spend_defence_energy(cost)
	return true


## Whether an arriving projectile can be shot down.  A relativistic missile or a berserker swarm
## crosses at some fraction of c, so the defence array has a window on it as it comes in — but a
## LASER strike arrives at exactly the speed of the light that announces it, and there is nothing
## to intercept between learning of it and being hit by it.
func _can_intercept(a: Dictionary) -> bool:
	if bool(a.get("no_intercept", false)):
		return false               # already offered and declined; it lands
	if not _strike_target_stands(str(a.get("target", HOME_WORLD))):
		return false               # nothing left there to save; it strikes empty space
	var kind: String = str(a.get("kind", "missile"))
	if kind != "missile" and kind != "berserker":
		return false
	if not _has_orbital_laser():
		return false
	return _defence_energy() >= StarMapPanel.laser_energy(0.0)

## Stop the clock and offer the shot at an arriving projectile.  Unlike the asteroid warning this
## is only raised when the shot is genuinely available: an inbound salvo is already announced when
## it launches, and pausing on every impact the player can do nothing about would be a nuisance
## rather than a decision.
##
## Returns true when a standing order destroyed it on the spot.  The caller then drops it from
## incoming_attacks; this does not, because the caller is walking that list.
func _raise_strike_threat(a: Dictionary) -> bool:
	# One warning at a time.  The attack is left in incoming_attacks, so it is offered again on
	# the next pass; raising it on top of a warning already showing would replace that one and
	# save ITS pause as "what the clock was doing before", which no answer could then undo.
	if not _pending_threat.is_empty():
		return false
	var sbody: String = str(a.get("target", HOME_WORLD))
	# A world already gone has nothing to defend: no warning, no shot paid for.  Flagged the way
	# a declined offer is, so the arrival pass takes it next time as a strike on empty space.
	if not _strike_target_stands(sbody):
		a["no_intercept"] = true
		return false
	# A standing order answers this without stopping the clock.
	if _auto_defend(sbody, str(a.get("kind", "missile"))):
		_announce("Projectile destroyed",
			"Standing orders hold the array on the inbound %s until it comes apart short of %s." % [
				"impactor" if str(a.get("kind", "missile")) == "missile" else "berserker swarm",
				_body_display_name(sbody)],
			"auto_intercept_%s_%s" % [sbody, year])
		_star_map_changed()
		return true
	_pending_threat = {"kind": "strike", "attack": a}
	_impact_prev_ui_pause = SolarSystem.ui_paused
	if not SolarSystem.ui_paused:
		_prepare_snap_year()
		SolarSystem.ui_paused = true
		SolarSystem.paused_changed.emit()
		get_tree().paused = true
	_show_strike_dialog(a)
	return false

## Whether the world a projectile or a rock is aimed at is still there to be hit: Earth unless
## it has been taken apart or swallowed, and a colony while it is still one of ours.  The same
## three cases _check_incoming_attacks resolves a strike against; anything else is empty space.
## A second missile behind the one that destroyed a colony used to stop the clock to offer a
## shot at it, and a standing order paid for that shot.
func _strike_target_stands(target: String) -> bool:
	if target == HOME_WORLD:
		return not _world_gone(HOME_WORLD)
	if _world_gone(target):
		return false
	return colonized_planets.has(target) or _col_star_set.has(target)

func _show_strike_dialog(a: Dictionary) -> void:
	_ensure_threat_dialog()
	var kind: String = str(a.get("kind", "missile"))
	var src: String = str(a.get("source", ""))
	var tgt: String = str(a.get("target", "earth"))
	var cost: float = StarMapPanel.laser_energy(0.0)
	var energy: float = _defence_energy()
	var what: String = "A relativistic kinetic impactor" if kind == "missile" \
		else "A von Neumann berserker swarm"
	var lines: Array = [
		"%s is on terminal approach to %s%s." % [
			what, _body_display_name(tgt), "" if src == "" else ", fired from %s" % src],
		"",
	]
	if tgt == "earth":
		lines.append("An impact sterilises Earth. The species survives only where it has already gone.")
	else:
		lines.append("An impact annihilates the colony and everyone on it.")
	lines.append("")
	lines.append("The orbital array can burn it down on approach. The shot needs %s of the %s the array and the reserve hold." % [
		Units.format_si(cost, ""), Units.format_si(energy, "")])
	_threat_body.text = "\n".join(lines)
	_threat_dialog.title = "Inbound projectile"
	_threat_dialog.ok_button_text = "Let it through"
	_rebuild_fire_button(cost)
	_rebuild_divert_button(false)
	_threat_dialog.popup_centered(THREAT_DIALOG_SIZE)

## An impact is no longer something the player reads about afterwards.  When one is detected the
## simulation stops and asks: the rock is on its way, here is where it lands and roughly what it
## costs, and here is the one thing that can be done about it.  Until now a strike arrived as a
## notification card describing a world that had already been levelled, which is the least
## interesting moment to be told.
##
## The answer, if there is one, is the Orbital Laser — the same weapon that shoots at other
## stars, aimed at something a few light-minutes away instead.  It costs what a minimum-power
## shot costs, so the price comes from the laser's own model rather than a number invented here.
## Worlds an asteroid impact can strike: Earth and the in-system colonies, except the belt —
## it IS the asteroids, a scattered field of rubble with no surface for one body to sterilise.
func _impact_targets() -> Array:
	var out: Array = []
	# Driven off _home_worlds for the de-duplication: listed twice, a world is twice as likely
	# to be hit and the toll is divided by a roster one longer than it really is.
	# A world that has gone is skipped here as well as wherever the home list is built: a rock
	# cannot land on it, and a toll divided by a roster that counts it is too small.  The list
	# can be empty — Earth gone and no colony left in the system — and every caller checks.
	for w: String in _home_worlds():
		if str(PLANET_TYPES.get(w, "rocky")) != "belt" and not _world_gone(w):
			out.append(w)
	return out

## `at` is the year the rock was scheduled for; left out, it is the present.
func _raise_asteroid_threat(at = -1) -> void:
	if not _pending_threat.is_empty():
		return                        # see _check_asteroid_impact: one warning at a time
	var inhabited: Array = _impact_targets()
	if inhabited.is_empty():
		return
	# Repeatable in the year it was scheduled for: reloading to dodge the rock, or to be told a
	# smaller number, gives the same rock and the same number — and so does the forecast, which
	# rolls with the same year.
	var occasion = year if at < 0 else at
	var target: String = str(inhabited[_roll_pick("impact_target", inhabited.size(), occasion)])
	# Rolled now, not at impact, so the warning and the aftermath agree about the toll.
	var kill_frac: float = _roll_range("impact_kill", 0.50, 0.85, occasion) / float(inhabited.size())
	_charge_to_year(float(occasion))
	var t: Dictionary = _new_impact_engagement(target, kill_frac, occasion)
	if _auto_engage_asteroid(t):
		_announce("Impactor destroyed",
			"Standing orders hold the array on the incoming body until it comes apart%s. %s takes a meteor shower instead of a crater." % [
				_shot_count_text(int(t["shots"])), _body_display_name(target)],
			"auto_impact_%s" % year)
		_refresh_stats()
		return
	_pending_threat = t
	_impact_prev_ui_pause = SolarSystem.ui_paused
	if not SolarSystem.ui_paused:
		_prepare_snap_year()
		SolarSystem.ui_paused = true
		SolarSystem.paused_changed.emit()
		get_tree().paused = true
	_show_asteroid_dialog(target, kill_frac)

## A rock found and not yet answered: where it lands and what it costs (fixed when it is found),
## and the state of the fight over its approach.  "occasion" is the year it was scheduled for,
## which every roll of the fight is keyed to, so reloading to try again meets the same misses.
## "laser_ready" holds the day each Orbital Laser can fire next; "early" is true until anything
## has been done, and is the only time diverting it is offered; "news" is what the last attempt
## came to, shown at the top of the warning.
##
## "grid_rate" is the grid's output per day when it was found, which recharges the array over the
## days of the approach; "charged_day" is the day the array's charge has been brought up to.
func _new_impact_engagement(target: String, kill_frac: float, occasion) -> Dictionary:
	var ready: Array = []
	for _i in range(_orbital_laser_count()):
		ready.append(0.0)
	return {"kind": "asteroid", "target": target, "kill_frac": kill_frac, "occasion": occasion,
		"day": 0.0, "shots": 0, "laser_ready": ready, "early": true, "news": "",
		"grid_rate": maxf(float(_get_total_production().get("energy", 0.0)), 0.0), "charged_day": 0.0}

## Orbital Lasers standing, across every world.  Each is a shot of its own with a cooldown of its
## own, which is what makes building a second one worth it.  The same worlds _has_orbital_laser
## looks at, so the two never disagree about whether there is one.
func _orbital_laser_count() -> int:
	var n: int = 0
	for p: String in planet_buildings:
		n += _count_building(p, "Orbital Laser")
	return n

## The most charge the array can hold: one shot per laser standing.
func laser_charge_cap() -> float:
	return float(_cached_laser_count) * StarMapPanel.laser_energy(0.0)

## Bring the array's charge up from the reserve, once a frame, after the frame's output has been
## added and before anything after it can spend the reserve.  A laser lost takes its charge with
## it.  At 1x this moves a shot's worth once and then nothing; in deep time it is what keeps the
## array able to fire when a frame's sinks would otherwise have spent the grid's whole output.
func _charge_lasers() -> void:
	var cap: float = laser_charge_cap()
	if _laser_charge > cap:
		_laser_charge = cap
	var have: float = maxf(float(ResearchTree.resources.get("energy", 0.0)), 0.0)
	var take: float = minf(cap - _laser_charge, have)
	if take > 0.0:
		_laser_charge += take
		ResearchTree.resources["energy"] = have - take
	# Stamped with the date, not the year.  The year alone stood a whole year behind by 31 December,
	# so a rock found on New Year's Day was met by an array credited with a year of the grid's
	# output it had already been charged from, day by day.  In fast mode the date is 1 January and
	# this is the year, as before.
	_laser_charged_year = year_continuous()

## Bring the array's charge up to year `y` from the grid's output over the years since it last
## stood, up to a shot per laser.  What a fast-mode frame resolves at once happened years apart,
## and the grid ran in between.
func _charge_to_year(y: float) -> void:
	if y <= _laser_charged_year:
		return
	var cap: float = float(_orbital_laser_count()) * StarMapPanel.laser_energy(0.0)
	var made: float = maxf(float(_get_total_production().get("energy", 0.0)), 0.0) \
		* (y - _laser_charged_year) * 365.25
	_laser_charge = minf(cap, _laser_charge + made)
	_laser_charged_year = y

## Energy a shot can be paid from now: the array's own charge, then the reserve.
func _defence_energy() -> float:
	return _laser_charge + maxf(float(ResearchTree.resources.get("energy", 0.0)), 0.0)

## Pay for a shot: out of the array's charge first, the rest from the reserve.
func _spend_defence_energy(cost: float) -> void:
	var from_charge: float = minf(cost, _laser_charge)
	_laser_charge -= from_charge
	ResearchTree.resources["energy"] = maxf(0.0,
		float(ResearchTree.resources.get("energy", 0.0)) - (cost - from_charge))

## Over the days of an approach the grid goes on running, and its output recharges the array,
## up to a shot per laser.  Brings the charge up to day `day` of the warning.
func _charge_over_approach(t: Dictionary, day: float) -> void:
	var from: float = float(t.get("charged_day", 0.0))
	if day <= from:
		return
	var cap: float = float(_orbital_laser_count()) * StarMapPanel.laser_energy(0.0)
	_laser_charge = minf(cap, _laser_charge + float(t.get("grid_rate", 0.0)) * (day - from))
	t["charged_day"] = day

## The day the next shot can be taken, or -1 when none can before the body arrives: the first day
## a laser is off its cooldown AND the array's charge, the grid's output since and the reserve
## add up to a shot.
func _next_shot_day(t: Dictionary) -> float:
	var at: float = _next_laser_day(t)
	if at < 0.0:
		return -1.0
	var cost: float = StarMapPanel.laser_energy(0.0)
	var cap: float = float(_orbital_laser_count()) * cost
	var rate: float = float(t.get("grid_rate", 0.0))
	var from: float = maxf(float(t.get("charged_day", 0.0)), 0.0)
	var reserve: float = maxf(float(ResearchTree.resources.get("energy", 0.0)), 0.0)
	var charge_at: float = minf(cap, _laser_charge + rate * maxf(at - from, 0.0))
	if charge_at + reserve >= cost:
		return at
	if rate <= 0.0:
		return -1.0
	# The charge grows to cap, and cap is a shot per laser, so the shot comes.  Whether in time:
	var when: float = from + (cost - reserve - _laser_charge) / rate
	return when if when < IMPACT_WARNING_DAYS else -1.0

## The day the next laser is off its cooldown, or -1 when none is before the body arrives.  A
## warning raised by hand with no engagement behind it counts the lasers standing now.
func _next_laser_day(t: Dictionary) -> float:
	if not t.has("laser_ready"):
		var fresh: Dictionary = _new_impact_engagement("", 0.0, year)
		t["laser_ready"] = fresh["laser_ready"]
	var day: float = float(t.get("day", 0.0))
	var best: float = INF
	for d in (t["laser_ready"] as Array):
		best = minf(best, maxf(float(d), day))
	return best if best < IMPACT_WARNING_DAYS else -1.0

## One Orbital Laser shot at the approaching body, from the laser that is ready first, once the
## array has the charge for it; the clock inside the warning moves on to when that is.  "hit" or
## "miss", or "" when no shot can be taken before it arrives, and then nothing is spent.
func _asteroid_shot(t: Dictionary) -> String:
	var at: float = _next_shot_day(t)
	if at < 0.0:
		return ""
	_charge_over_approach(t, at)
	_spend_defence_energy(StarMapPanel.laser_energy(0.0))
	var ready: Array = t["laser_ready"]
	var which: int = 0
	for i in range(ready.size()):
		if float(ready[i]) < float(ready[which]):
			which = i
	ready[which] = at + LASER_COOLDOWN_DAYS
	t["day"] = at
	t["early"] = false
	var shot: int = int(t.get("shots", 0))
	t["shots"] = shot + 1
	return "hit" if _roll("impact_laser", t.get("occasion", year), shot) < LASER_HIT_CHANCE else "miss"

## " on shot 3", or nothing for the first: how the destruction is reported.
func _shot_count_text(shots: int) -> String:
	return "" if shots <= 1 else " on shot %d" % shots

## A standing order fights the approach for the player: every laser fires as soon as it is
## ready, until the body comes apart or no laser can recharge before it arrives.  It never
## diverts, which spends a rocket fleet and its propellant the rule did not ask for.  True when
## the body was destroyed.  Otherwise the warning goes up as it always did, saying what was tried,
## and with the shots spent the diversion is no longer offered: it had to start early.
func _auto_engage_asteroid(t: Dictionary) -> bool:
	var target: String = str(t.get("target", ""))
	if not _strike_target_stands(target) or not _defence_covers(target, "asteroid"):
		return false
	while true:
		var r: String = _asteroid_shot(t)
		if r == "hit":
			return true
		if r == "":
			break
	if int(t["shots"]) > 0:
		t["news"] = "Standing orders held the array on it for %d shot%s. None broke it up." % [
			int(t["shots"]), "" if int(t["shots"]) == 1 else "s"]
	return false

## What diverting the body takes: DIVERT_ROCKETS rockets and the propellant to fly them out and
## push, in the densest researched propellant there is enough of in store.  "ok" says whether it
## can be done now; "fuel_name"/"fuel_g" name the propellant it would burn or, when none is
## enough, the one it would need least of, so the warning can say what is missing.
func _divert_plan() -> Dictionary:
	var rocket_g: float = float(DIVERT_ROCKETS) * MissionData.ROCKET_UNIT_MASS_G
	var energy: float = rocket_g * MissionData.LAUNCH_ENERGY_PER_GRAM * DIVERT_ENERGY_FACTOR
	var plan: Dictionary = {"ok": false, "rocket_g": rocket_g,
		"rockets_held": _player_item_count("Rocket") / MissionData.ROCKET_UNIT_MASS_G,
		"fuel": "", "fuel_name": "", "fuel_g": 0.0, "fuel_held": 0.0}
	var fuels: Array = MissionData.FUELS.duplicate()
	fuels.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["energy_density"]) > float(b["energy_density"]))
	for f: Dictionary in fuels:
		if not ResearchTree.is_unlocked(str(f["requires"])):
			continue
		var need: float = energy / float(f["energy_density"])
		var held: float = _player_item_count(str(f["id"]))
		if str(plan["fuel"]) == "" or held >= need:
			plan["fuel"] = str(f["id"])
			plan["fuel_name"] = str(f["name"])
			plan["fuel_g"] = need
			plan["fuel_held"] = held
		if held >= need:
			break
	plan["ok"] = str(plan["fuel"]) != "" and float(plan["fuel_held"]) >= float(plan["fuel_g"]) \
		and _player_item_count("Rocket") >= rocket_g
	return plan

## Send the fleet.  Rockets and propellant are spent either way; the push is known to have worked
## or not when the burn ends, DIVERT_DAYS later, and only then can the lasers take over.
func _on_threat_divert() -> void:
	var t: Dictionary = _pending_threat
	if t.is_empty() or str(t.get("kind", "")) != "asteroid" or not bool(t.get("early", false)):
		return
	var plan: Dictionary = _divert_plan()
	if not bool(plan["ok"]):
		_show_asteroid_dialog(str(t["target"]), float(t["kill_frac"]))
		return
	_consume_player_item("Rocket", float(plan["rocket_g"]))
	_consume_player_item(str(plan["fuel"]), float(plan["fuel_g"]))
	t["early"] = false
	t["day"] = float(t.get("day", 0.0)) + DIVERT_DAYS
	var target: String = str(t["target"])
	if _roll("impact_divert", t.get("occasion", year)) < DIVERT_SUCCESS:
		_pending_threat = {}
		_resume_after_threat()
		_announce("Impactor diverted",
			"%d rockets burned %s of %s against the incoming body for %d days and pushed it off course. It will pass %s by." % [
				DIVERT_ROCKETS, Units.format_si(float(plan["fuel_g"]), "g"), str(plan["fuel_name"]),
				int(DIVERT_DAYS), _body_display_name(target)],
			"impact_divert_%s" % year)
		_refresh_stats()
		return
	t["news"] = "The diversion failed. The fleet burned for %d days and the body is still on course." % int(DIVERT_DAYS)
	_show_asteroid_dialog(target, float(t["kill_frac"]))

## Build the warning once and reuse it.  PROCESS_MODE_ALWAYS because the tree is paused by the
## time it is shown, and a dialog that cannot be clicked would be a soft-lock.
func _ensure_threat_dialog() -> void:
	if _threat_dialog != null:
		return
	_threat_dialog = AcceptDialog.new()
	_threat_dialog.exclusive = true
	_threat_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_threat_body = Label.new()
	_threat_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_threat_body.custom_minimum_size = Vector2(THREAT_DIALOG_SIZE.x - 32, 0)
	_threat_dialog.add_child(_threat_body)
	# Every way out of this window is a decision.  Closing it, pressing escape and confirming all
	# mean the same thing — the rock arrives — so none of them can leave the game paused with the
	# impact still pending.
	_threat_dialog.confirmed.connect(_on_threat_accept)
	_threat_dialog.canceled.connect(_on_threat_accept)
	_threat_dialog.close_requested.connect(_on_threat_accept)
	_threat_dialog.custom_action.connect(func(which: StringName) -> void:
		if str(which) == "fire":
			_threat_dialog.hide()
			_on_threat_fire()
		elif str(which) == "divert":
			_threat_dialog.hide()
			_on_threat_divert())
	$main_ui.add_child(_threat_dialog)

func _show_asteroid_dialog(target: String, kill_frac: float) -> void:
	_ensure_threat_dialog()
	# The fight in progress, or, shown with none behind it, a fresh one: what the first warning
	# for this rock would say.
	var t: Dictionary = _pending_threat
	if str(t.get("kind", "")) != "asteroid" or str(t.get("target", "")) != target:
		t = _new_impact_engagement(target, kill_frac, year)
	# The struck world's own population — the one _trigger_asteroid_impact will actually reduce.
	var pop: float = float(world_pop.get(target, 0.0))
	var survivors: float = _sheltered_survivors(target, pop, kill_frac)
	var lost: float = maxf(0.0, pop - survivors)
	var shelter: float = minf(_shelter_capacity(target), pop)
	var cost: float = StarMapPanel.laser_energy(0.0)
	var day: float = float(t.get("day", 0.0))
	var lines: Array = []
	if str(t.get("news", "")) != "":
		lines.append(str(t["news"]))
		lines.append("")
	lines.append("A mountain-sized body is on an intercept course with %s. Impact in %d days." % [
		_body_display_name(target), int(round(IMPACT_WARNING_DAYS - day))])
	lines.append("")
	lines.append("Projected loss: %s of %s (%d%%). Surface structures: none expected to survive; what is in orbit is out of its reach." % [
		Units.format_si_verbose(lost, ""),
		Units.format_si_verbose(pop, ""), int(round(lost / maxf(pop, 1.0) * 100.0))])
	if shelter > 0.0:
		lines.append("Shelters on %s can hold %s below ground." % [
			_body_display_name(target), Units.format_si_verbose(shelter, "")])
	lines.append("")
	# Rebuilt every time: what can be done depends on what is standing, what is in store and how
	# far the fight has got, and all three change between one warning and the next.
	var plan: Dictionary = _divert_plan()
	var early: bool = bool(t.get("early", false))
	if early:
		if str(plan["fuel"]) == "":
			lines.append("Diverting it takes a rocket fleet and propellant; rocketry is not yet researched.")
		elif bool(plan["ok"]):
			lines.append("Rockets can push it off course: %d of them and %s of %s fly out and burn against it for %d days. It works about %d%% of the time, and only now, while it is far out." % [
				DIVERT_ROCKETS, Units.format_si(float(plan["fuel_g"]), "g"), str(plan["fuel_name"]),
				int(DIVERT_DAYS), int(round(DIVERT_SUCCESS * 100.0))])
		else:
			lines.append("Diverting it takes %d rockets (%s in store) and %s of %s (%s in store)." % [
				DIVERT_ROCKETS, Units.format_si(floorf(float(plan["rockets_held"])), ""),
				Units.format_si(float(plan["fuel_g"]), "g"), str(plan["fuel_name"]),
				Units.format_si(float(plan["fuel_held"]), "g")])
		lines.append("")
	var lasers: int = _orbital_laser_count()
	var next_day: float = _next_shot_day(t)
	var fire_label: String = ""
	if lasers == 0:
		lines.append("Orbital Lasers built: 0. No interception is available.")
	else:
		var ready_now: int = 0
		for d in (t["laser_ready"] as Array):
			if float(d) <= day:
				ready_now += 1
		lines.append("Orbital Lasers: %d built, %d ready. A shot breaks it up about %d%% of the time, and the laser that fired needs %d days to recharge." % [
			lasers, ready_now, int(round(LASER_HIT_CHANCE * 100.0)), int(LASER_COOLDOWN_DAYS)])
		if _next_laser_day(t) < 0.0:
			lines.append("No laser can recharge before it arrives.")
		elif next_day < 0.0:
			lines.append("The grid cannot charge another shot before it arrives: a shot needs %s, the array holds %s and the reserve %s." % [
				Units.format_si(cost, ""), Units.format_si(_laser_charge, ""),
				Units.format_si(maxf(float(ResearchTree.resources.get("energy", 0.0)), 0.0), "")])
		else:
			lines.append("A shot needs %s; the array holds %s charged, the reserve %s, and the grid recharges it as the body comes in." % [
				Units.format_si(cost, ""), Units.format_si(_laser_charge, ""),
				Units.format_si(maxf(float(ResearchTree.resources.get("energy", 0.0)), 0.0), "")])
			var wait: int = int(round(next_day - day))
			fire_label = "Fire orbital laser (%s)" % Units.format_si(cost, "") if wait <= 0 \
				else "Wait %d days, fire laser (%s)" % [wait, Units.format_si(cost, "")]
	_threat_body.text = "\n".join(lines)
	_threat_dialog.title = "Impact warning"
	_threat_dialog.ok_button_text = "Brace for impact"
	_rebuild_fire_button(cost if fire_label != "" else -1.0, fire_label)
	_rebuild_divert_button(early and bool(plan["ok"]))
	_threat_dialog.popup_centered(THREAT_DIALOG_SIZE)

## Put the fire button back with the current price on it, or leave it off when `cost` is
## negative.  Rebuilt rather than kept because AcceptDialog has no way to remove one, and the
## label carries a number that moves between one threat and the next.
func _rebuild_fire_button(cost: float, label: String = "") -> void:
	if _threat_fire_btn != null and is_instance_valid(_threat_fire_btn):
		_drop_threat_button(_threat_fire_btn)
		_threat_fire_btn = null
	if cost >= 0.0:
		_threat_fire_btn = _threat_dialog.add_button(
			label if label != "" else "Fire orbital laser (%s)" % Units.format_si(cost, ""), true, "fire")

## The same for the diversion, which is only ever offered on an impact's first warning.
func _rebuild_divert_button(offered: bool) -> void:
	if _threat_divert_btn != null and is_instance_valid(_threat_divert_btn):
		_drop_threat_button(_threat_divert_btn)
		_threat_divert_btn = null
	if offered:
		_threat_divert_btn = _threat_dialog.add_button(
			"Divert with rockets (%d)" % DIVERT_ROCKETS, true, "divert")

## Take a button out of the warning now, not at the end of the frame.  The warning comes straight
## back after a miss, and a button only queued for deletion still sat in the row it was measured
## by, so the window grew wider with every attempt.
func _drop_threat_button(b: Button) -> void:
	_threat_dialog.remove_button(b)
	b.queue_free()

## Take the hit.  Also the answer for every way of dismissing the window, so the simulation can
## never resume with an impact still hanging over it.
func _on_threat_accept() -> void:
	if _pending_threat.is_empty():
		return
	var t: Dictionary = _pending_threat
	_pending_threat = {}
	_resume_after_threat()
	if str(t.get("kind", "asteroid")) == "strike":
		# Flagged rather than resolved here: it is still sitting in incoming_attacks with its
		# arrival year already past, so the ordinary path takes it on the next tick — with the
		# flag stopping the offer from coming round again.
		(t["attack"] as Dictionary)["no_intercept"] = true
		return
	_trigger_asteroid_impact(str(t.get("target", "")), float(t.get("kill_frac", -1.0)))

## Spend the shot.  The energy is deducted here rather than inside the laser's interstellar path
## because nothing is in flight: at a few light-minutes the beam and the result are the same
## instant.  At a projectile it always lands; at a rock it is one try of several (_asteroid_shot).
func _on_threat_fire() -> void:
	if _pending_threat.is_empty():
		return
	if str(_pending_threat.get("kind", "asteroid")) == "asteroid":
		_fire_at_asteroid()
		return
	var cost: float = StarMapPanel.laser_energy(0.0)
	if not _has_orbital_laser() or _defence_energy() < cost:
		_on_threat_accept()   # it stopped being possible between the offer and the click
		return
	var t: Dictionary = _pending_threat
	_pending_threat = {}
	_spend_defence_energy(cost)
	_resume_after_threat()
	var a: Dictionary = t["attack"]
	_spend_strike_shot(floorf(float(a.get("end_year", 0.0))))
	incoming_attacks.erase(a)
	var kind: String = str(a.get("kind", "missile"))
	_announce("Projectile destroyed",
		"The orbital array burns down the inbound %s short of %s." % [
			"impactor" if kind == "missile" else "berserker swarm",
			_body_display_name(str(a.get("target", "earth")))],
		"intercept_%s_%s" % [str(a.get("target", "")), year])
	refresh_star_map()

## One shot from the next laser.  A hit ends it; a miss brings the warning back with the clock
## moved on and that laser cooling, to try the next one or brace.  With nothing left that can
## fire, the warning comes back too, so the answer is still the player's.
func _fire_at_asteroid() -> void:
	var t: Dictionary = _pending_threat
	var target: String = str(t.get("target", ""))
	var r: String = _asteroid_shot(t)
	if r == "hit":
		_pending_threat = {}
		_resume_after_threat()
		_announce("Impactor destroyed",
			"The orbital array holds on the incoming body until it comes apart%s, %d days out. %s takes a meteor shower instead of a crater." % [
				_shot_count_text(int(t["shots"])), int(round(IMPACT_WARNING_DAYS - float(t["day"]))),
				_body_display_name(target)],
			"impact_deflect_%s" % year)
		_refresh_stats()
		return
	if r == "miss":
		t["news"] = "Laser shot %d struck it and it held together." % int(t["shots"])
	_show_asteroid_dialog(target, float(t.get("kill_frac", -1.0)))

## Hand the pause back to whoever had it.  If the player was already in the escape menu when the
## warning came up, leaving it paused is the correct outcome.
func _resume_after_threat() -> void:
	if _impact_prev_ui_pause:
		return
	SolarSystem.ui_paused = false
	SolarSystem.paused_changed.emit()
	get_tree().paused = false

## A mountain-sized asteroid strikes one inhabited world: it levels every structure
## there and kills much of the population (softened when humanity is spread across
## several worlds).  Survivable by design — one emergency Biomass Burner is left so
## the grid can recover, and the population floor prevents outright extinction.
## `target` and `kill_frac` default to a fresh roll, which is what the dev console wants; the
## warning dialog passes the ones the player was actually shown.
func _trigger_asteroid_impact(target: String = "", kill_frac: float = -1.0) -> void:
	var inhabited: Array = _impact_targets()
	# Nowhere in the system left to strike, so nothing happens — and nothing is recorded, or a
	# collapse elsewhere within the blame window would be put down to a rock that hit nobody.
	if inhabited.is_empty():
		return
	if target == "" or not inhabited.has(target):
		target = str(inhabited[_roll_pick("impact_target", inhabited.size(), year)])
	_last_catastrophe = {"kind": "asteroid", "year": year}

	# Kill much of the struck WORLD's population.  The toll is still divided across inhabited
	# worlds, so a species with colonies loses a smaller share of the target too.  Anyone the
	# struck world's bunkers can hold comes back out regardless of the toll.
	#
	# Written to world_pop, which is the population record.  Writing only the stats mirror (as
	# this used to) was undone on the next frame when _update_population re-summed world_pop,
	# so impacts reported deaths that never happened.
	var pop: float = float(world_pop.get(target, 0.0))
	if kill_frac < 0.0:
		kill_frac = _roll_range("impact_kill", 0.50, 0.85, year) / float(inhabited.size())
	var shelter: float = minf(_shelter_capacity(target), pop)
	var survivors: float = _sheltered_survivors(target, pop, kill_frac)
	var lost: float = maxf(0.0, pop - survivors)

	# Raze the struck world's infrastructure, leaving one lone Biomass Burner running so energy
	# production (and thus the ability to rebuild anything) never hits zero — plus the bunkers,
	# which are built to outlast the surface, and everything in orbit, which the rock never comes
	# near.  Done after the toll so the shelters still count.  The orbital structures used to go
	# too, Orbital Lasers with them, so one rock that got through left the next with nothing to
	# shoot at it.
	var in_orbit: Array = _orbiting_structures(target)
	planet_buildings[target] = (["Biomass Burner"] as Array) + _surviving_shelters(target) + in_orbit
	_mark_prod_dirty(target)
	if world_pop.has(target):
		world_pop[target] = survivors
	stats["current_population"] = _total_population()
	_refresh_stats()

	var notif: Dictionary = {
		"id":       "impact_%s" % year,
		"year":     year,
		"title":    "Asteroid Impact",
		"desc":     "Impact event recorded on %s. Surface structures: 0 remaining.%s Population change: −%s (−%d%%).%s" % [
			_body_display_name(target),
			"" if in_orbit.is_empty() else " Orbital structures: %d, untouched." % in_orbit.size(),
			Units.format_si_verbose(lost, ""), int(round(lost / maxf(pop, 1.0) * 100.0)),
			"" if shelter <= 0.0 else " Shelters held %s below ground." \
				% Units.format_si_verbose(shelter, "")
		],
		"category": "warning",
	}
	_pending_event_notifications.append(notif)
	if timeline_panel:
		timeline_panel.add_live_event(notif)
	print("[Game] Asteroid impact on %s: %s killed, all infrastructure destroyed." % [
		target.capitalize(), Units.format_si_verbose(lost, "")])

## Scheduled engineered-pandemic roll.  Probability compounds with the factors that
## make a deliberate plague more likely and more lethal; rate-limited like impacts so
## deep fast-forward can't spam it.
func _check_pandemic() -> void:
	if game_over or year < _next_pandemic_year:
		return
	if Time.get_ticks_msec() < _pandemic_cooldown_ms:
		return
	# The entry this check is handling, however late it reaches it (_next_on_schedule).
	var due = _next_pandemic_year
	_next_pandemic_year   = _next_on_schedule(due, "pandemic_schedule", PANDEMIC_GAP_MIN, PANDEMIC_GAP_MAX)
	_pandemic_cooldown_ms = Time.get_ticks_msec() + IMPACT_REAL_COOLDOWN_MS

	# Whether the plague comes is fixed for the year it was scheduled for.  The ODDS still move
	# with what the player has done — bioengineering, AI autonomy, how many worlds they hold — so
	# the decision is theirs; what they cannot do is ask the same year twice for a kinder answer.
	if _roll("pandemic_fires", due) < pandemic_probability():
		_trigger_pandemic(due)


## How many stars one relativistic missile sterilises when it arrives in a cluster.
## A missile is one rock at one system; a handful of systems is what a salvo of them reaches.
const MISSILE_CLUSTER_STARS_MIN: float = 1.0
const MISSILE_CLUSTER_STARS_MAX: float = 4.0
## Share of a cluster ONE berserker seed takes, before the cluster's own population scales it.
## Applied with diminishing returns, so a bigger swarm always takes more but never all.
const BERSERKER_CLUSTER_BASE: float = 0.06


## A weapon arrives in a cluster.  Clusters are settled and inhabited a share at a time, so this
## is where a strike stops being "the system is destroyed" and becomes a fraction of thousands.
func _resolve_cluster_strike(cluster_name: String, kind: String, count: int) -> void:
	var rec: Dictionary = _star_lookup(cluster_name)
	var total_stars: float = maxf(float(rec.get("stars", 0.0)), 1.0)
	var held: float = cluster_alien_stars(cluster_name)

	if kind == "missile":
		# Relativistic kinetics are aimed, and at this range aimed badly: each one picks a system
		# out of thousands.  Which ones is a roll — that is what "a random system in the cluster"
		# means — and hitting an EMPTY one is the likeliest outcome by far, because most of them
		# are.  Only strikes that land on an inhabited system take anything off the cluster.
		var struck: float = 0.0
		var killed: float = 0.0
		var occupied: float = cluster_alien_share(cluster_name)
		for i in range(count):
			var s: float = _roll_range("missile_cluster_n", MISSILE_CLUSTER_STARS_MIN,
				MISSILE_CLUSTER_STARS_MAX, year, i)
			struck += s
			if _roll("missile_cluster_hit", year, i) < occupied:
				killed += s
		if killed > 0.0:
			_cluster_lose_aliens(cluster_name, minf(killed / maxf(held, 1.0), 1.0))
		_announce("Relativistic Impact",
			"%s into %s. %s struck; %s." % [
				("%d relativistic missiles" % count) if count > 1 else "One relativistic missile",
				cluster_name, Units.format_si(struck, " systems"),
				("%s of them held somebody" % Units.format_si(killed, "")) if killed > 0.0
					else "all of them empty rock"],
			"pmissile_hit_%s_%s" % [cluster_name, year])
		_star_map_changed()
		return

	if kind == "berserker":
		# A berserker swarm does not strike, it SPREADS: it eats a system, builds copies of
		# itself out of it, and moves on.  So what it takes depends on how much there is to eat —
		# a cluster thick with settled systems feeds the swarm and burns, an empty one starves it
		# — and on how many seeds were sent, with diminishing returns because they compete for
		# the same systems.
		var populated: float = clampf(cluster_alien_share(cluster_name)
			+ float(cluster_colonized.get(cluster_name, 0.0)), 0.0, 1.0)
		var luck: float = _roll_range("berserker_cluster", 0.6, 1.5, year, cluster_name.hash())
		var per_seed: float = clampf(BERSERKER_CLUSTER_BASE * populated * luck, 0.0, 0.95)
		var share: float = 1.0 - pow(1.0 - per_seed, float(maxi(count, 1)))
		var lost: float = _cluster_lose_aliens(cluster_name, share)
		# Indiscriminate: anything of the player's in the same cluster burns with the rest.
		var ours_before: float = float(cluster_colonized.get(cluster_name, 0.0))
		if ours_before > 0.0:
			cluster_colonized[cluster_name] = clampf(ours_before * (1.0 - share), 0.0, 1.0)
		_announce("Berserker Strike",
			"%s reach %s and begin replicating. %d%% of its stars are sterilised — %s systems, %s" % [
				("%d berserker swarms" % count) if count > 1 else "A berserker swarm",
				cluster_name, int(round(share * 100.0)),
				Units.format_si(share * total_stars, ""),
				("including %s of our own." % Units.format_si(
					(ours_before - float(cluster_colonized.get(cluster_name, 0.0))) * total_stars, ""))
					if ours_before > 0.0 else "none of them ours."],
			"berserker_hit_%s_%s" % [cluster_name, year])
		if lost > 0.0 or ours_before > 0.0:
			_mark_prod_dirty()
		_star_map_changed()
		return

	# A laser pulse is a single beam at a single point: against thousands of stars it is a
	# gesture.  Said plainly rather than pretending otherwise.
	_announce("Laser Strike",
		"The pulse crosses into %s and burns out against one of its thousands of stars." % cluster_name,
		"laser_hit_%s_%s" % [cluster_name, year])
	_star_map_changed()


## Chance an engineered plague breaks out in a year it is scheduled for, under CURRENT
## conditions.  Zero before the bioengineering capability exists at all.
##
## Read by the check above and by the forecast, which is the point of it being a function: a
## forecast computed from its own copy of this arithmetic would quietly start lying the first
## time the real one was tuned.
## The odds of an engineered plague this year.
##
## Measured over the SOLAR SYSTEM, because that is where one spreads: _trigger_pandemic reaches
## Earth and the in-system colonies, which trade and travel with one another, and leaves the
## interstellar colonies alone — they are years of light away.
##
## ── What this replaced ──
##
## base x (1 + 0.4 x biotech_nodes) x (1 + 2 x ai) x (2 / (1 + worlds)) x (BASE_LE / le)
##
## Four problems, one of them a double count:
##
##   - `2 / (1 + worlds)` divided the ODDS by the colony count, and _trigger_pandemic already
##     divides the TOLL by it. At five worlds that is 0.33 x 0.2 — expected losses fell about
##     fifteenfold for settling the system. And the direction was wrong to begin with: more
##     settled worlds, trading and travelling, is more coupling between reservoirs and so a
##     better chance of something getting out, not a worse one. Colonies blunt the toll. They
##     do not make the outbreak less likely.
##   - Population did not appear at all. Two billion and twenty billion gave identical odds, in
##     a game that tracks people one at a time and models what a world can hold.
##   - Life expectancy stood in for public health, but in this game `le` is driven by the
##     LONGEVITY SPLICE — so engineering people to live longer made them less likely to catch a
##     plague. Engineered longevity is not sanitation. Dropped.
##   - A count of unlocked research nodes never falls. A civilisation that learned
##     bioengineering a thousand years ago and stopped was as exposed as one editing genomes
##     this year.
##
## ── What it is now ──
##
## Every term is something the game already simulates, and three of them are things the player
## is doing rather than things they once learned.
func pandemic_probability() -> float:
	var biotech: int = 0
	for node_id: String in PANDEMIC_BIOTECH:
		if ResearchTree.is_unlocked(node_id):
			biotech += 1
	if biotech == 0:
		return 0.0        # no engineered-pandemic risk before the capability exists

	var worlds: Array = _home_worlds()
	var pop: float = 0.0
	var cap: float = 0.0
	var div_pop: float = 0.0      # population-weighted genetic diversity
	var splices: int = 0
	for w: String in worlds:
		var wp: float = float(world_pop.get(w, 0.0))
		if wp <= 0.0:
			continue
		pop += wp
		cap += maxf(_world_capacity(w), 1.0)
		var st: Dictionary = stock_of(w)
		div_pop += wp * StockData.diversity_of(st)
		if str(st.get("splice", "")) != "":
			splices += 1
	if pop <= 0.0:
		return 0.0

	# ── What is being done to the genome right now ──
	# A splice in progress is a laboratory working on a live human genome. The capability gate
	# above says it is possible; this says it is happening.
	var editing: float = 1.0 + PANDEMIC_SPLICE_WEIGHT * float(splices)

	# ── How alike everyone is ──
	# The strongest term, and the one the rest of the game has been building toward: a
	# population spliced into one optimised genome is a monoculture, and a monoculture is what
	# a pathogen is for. diversity_of is 1.0 for a broad founding and 0.45 for a minimal one,
	# and narrows further as a lineage drifts.
	var diversity: float = clampf(div_pop / pop, StockData.DIVERSITY_FLOOR, 1.0)
	var uniformity: float = 1.0 + PANDEMIC_UNIFORMITY_WEIGHT * (1.0 - diversity)

	# ── How many hosts, and how close together ──
	# Crowding against what the worlds can actually hold, not a raw headcount: ten billion on a
	# world built for ten billion is a different place from ten billion on one built for fifty.
	var crowding: float = 1.0 + PANDEMIC_CROWDING_WEIGHT * clampf(pop / maxf(cap, 1.0), 0.0, 1.5)

	# ── How much the worlds touch each other ──
	# Replaces the inverted dilution. Flights in the air are the actual coupling between
	# otherwise separate reservoirs, and it is traffic rather than world count that carries
	# something from one to the next.
	var traffic: float = 1.0 + PANDEMIC_TRAFFIC_WEIGHT \
		* clampf(float(active_launches.size()) / PANDEMIC_TRAFFIC_FULL, 0.0, 1.0)

	# ── What is watching for it ──
	# The compute slider labelled "Epidemiological modelling" bought foresight and nothing else:
	# the player could see an outbreak coming and do nothing about it. Surveillance now reduces
	# the odds as well, saturating, so pointing everything at it never reaches zero.
	var watch: float = track_compute("pandemic")
	var caught: float = watch / (watch + PANDEMIC_SURVEILLANCE_HALF)
	var surveillance: float = 1.0 - PANDEMIC_SURVEILLANCE_MAX * caught

	var ai: float = _ai_capability
	var prob: float = PANDEMIC_BASE \
		* (1.0 + 0.4 * float(biotech)) \
		* (1.0 + 2.0 * ai) \
		* editing * uniformity * crowding * traffic * surveillance
	return clampf(prob, 0.0, 0.95)

## Per world actively running a splice. A handful of worlds editing at once is a civilisation
## with its hands in the genome; the weight is what makes that a decision rather than a detail.
const PANDEMIC_SPLICE_WEIGHT: float = 0.35
## At zero diversity the odds roughly triple. The largest single term, deliberately: it is the
## one the player chooses outright when they pick a founding stock and keep splicing it.
const PANDEMIC_UNIFORMITY_WEIGHT: float = 2.0
## At capacity, half again. Above it (the clamp allows 1.5) more still.
const PANDEMIC_CROWDING_WEIGHT: float = 0.5
## Flights in the air at which the coupling term is fully on.
const PANDEMIC_TRAFFIC_FULL: float = 40.0
const PANDEMIC_TRAFFIC_WEIGHT: float = 0.6
## Compute at which surveillance is half as good as it will ever get. Earth in 1945 thinks at
## about 3e26 FLOP/s, so a serious allocation is needed before this bites.
const PANDEMIC_SURVEILLANCE_HALF: float = 2.0e26
## The most surveillance can ever take off. Never zero: something always gets out.
const PANDEMIC_SURVEILLANCE_MAX: float = 0.65

## A synthetic plague kills much of the population — divided across inhabited worlds,
## so colonies blunt it.  Survivable by design unless the species is already fragile.
##
## It spreads through the Sol system (Earth and the in-system colonies, which trade and travel
## with one another); interstellar colonies are years of light away and are untouched.  Each
## affected world loses the same fraction, written to world_pop — the population record — so
## the loss persists instead of being re-summed away on the next frame.
## `at` is the year the outbreak was scheduled for, which the toll is rolled with; left out, the
## present.
func _trigger_pandemic(at = -1) -> void:
	var inhabited: int = 1 + colonized_planets.size()
	var affected: Array = []
	var pop: float = 0.0
	for w in (["earth"] as Array) + colonized_planets:
		if world_pop.has(str(w)):
			affected.append(str(w))
			pop += float(world_pop[str(w)])
	if pop <= 0.0:
		return
	# Recorded only once there is somebody for it to reach (see _trigger_nuclear_war).
	_last_catastrophe = {"kind": "pandemic", "year": year}
	var kill_frac: float = _roll_range("pandemic_kill", 0.70, 0.95,
		year if at < 0 else at) / float(inhabited)
	# Same MIN_POPULATION floor as before, applied to the affected population as a whole.
	var keep: float = clampf(maxf(1.0 - kill_frac, MIN_POPULATION / pop), 0.0, 1.0)
	var after: float = 0.0
	for w: String in affected:
		world_pop[w] = floorf(float(world_pop[w]) * keep)
		after += float(world_pop[w])
	var lost: float = maxf(0.0, pop - after)
	stats["current_population"] = _total_population()
	_refresh_stats()

	var notif: Dictionary = {
		"id":       "pandemic_%s" % year,
		"year":     year,
		"title":    "Engineered Pandemic",
		"desc":     "Engineered-pathogen outbreak recorded. Population change: −%s (−%d%%)." % [
			Units.format_si_verbose(lost, ""), int(round(lost / pop * 100.0))],
		"category": "warning",
	}
	_pending_event_notifications.append(notif)
	if timeline_panel:
		timeline_panel.add_live_event(notif)
	print("[Game] Engineered pandemic: %s killed." % Units.format_si_verbose(lost, ""))

## Geopolitical tension [0,1].  Highest when humanity is packed onto one world under
## resource scarcity and an arms buildup; falls toward zero as it spreads off-world and
## reaches abundance.  Drives nuclear-war risk — and is what the player defuses by
## escaping the cradle rather than merely disarming.
func _geopolitical_tension() -> float:
	# Each colonised planet AND each interstellar colony dilutes single-world rivalry;
	# spreading to the stars is the strongest defuser of geopolitical tension.
	var worlds: float = 1.0 + float(colonized_planets.size()) + 2.0 * float(colonized_stars.size())
	var concentration: float = 1.0 / worlds                       # one world = maximal rivalry
	var pop: float = float(stats.get("current_population", 0))
	var scarcity: float = clampf(pop / maxf(_population_capacity(), 1.0), 0.0, 1.0)
	var arms: float = clampf(float(policies.get("military_spending", 10.0)) / 50.0, 0.0, 1.0)
	return clampf(concentration * (0.4 + 0.6 * scarcity) * (0.6 + 0.8 * arms), 0.0, 1.0)

## Total Nuclear Plants standing across every world.
func _nuclear_plant_count() -> int:
	if _prod_dirty:
		_recompute_production_cache()
	return int(_cached_nuclear)

## Latent weapons capability from the civilian fission fleet (0..1): more reactors mean
## more fissile material and know-how a tense world can turn to arms.  Saturating, so
## the first reactors add the most risk and a vast fleet can't push it past 1.0.
func _nuclear_proliferation() -> float:
	var n: float = float(_nuclear_plant_count())
	return n / (n + NUCLEAR_PROLIF_HALF)

## The means to wage a strategic exchange [0,1]: declared military spending, plus whatever of the
## reactor fleet's latent arsenal is not under safeguards.  A nuclear-heavy grid therefore raises
## the risk at any budget — the real downside to that clean, dense energy — and Arms Control is
## what answers for it without tearing the fleet down.
##
## One function because there are two callers — the check and the forecast — and a forecast that
## computes the odds from different arithmetic than the simulation is an instrument that lies.
## The term was written out twice, which is one copy too many for something two functions have to
## agree about.
##
## Note what the clamp does: military spending alone saturates this at a full budget, so
## safeguards on the fuel cycle are worth most to a civilisation that is not itself armed. That
## is the shape of the decision rather than a defect in it — a treaty regime covers the fuel
## cycle, and the policy says so.
func _nuclear_means() -> float:
	var military: float = clampf(float(policies.get("military_spending", 10.0)) / 50.0, 0.0, 1.0)
	var latent: float = _nuclear_proliferation() \
		* (1.0 - ARMS_SAFEGUARD_CUT * PoliticsData.arms_safeguards(policies))
	return clampf(military + latent, 0.0, 1.0)

## Scheduled nuclear-war roll.  Probability compounds with a sustained military/tension
## standoff (_arms_strain) and is rate-limited like the other catastrophes.  No means at all, or
## near-zero tension, means no exchange — so spreading off-world (which collapses tension) is the
## real escape, not merely cutting spending, reactors or signing for safeguards.
func _check_nuclear_war() -> void:
	if game_over or year < _next_nuclear_year:
		return
	if Time.get_ticks_msec() < _nuclear_cooldown_ms:
		return
	# The entry this check is handling, however late it reaches it (_next_on_schedule).
	var due = _next_nuclear_year
	_next_nuclear_year   = _next_on_schedule(due, "nuclear_schedule", NUCLEAR_GAP_MIN, NUCLEAR_GAP_MAX)
	_nuclear_cooldown_ms = Time.get_ticks_msec() + IMPACT_REAL_COOLDOWN_MS

	var tension: float = _geopolitical_tension()
	var means: float = _nuclear_means()
	var pressure: float = tension * means
	# Compounding: a sustained standoff ratchets the danger; calm/de-escalation relaxes it. Arms
	# Control is the only thing that reaches this line: a smaller budget lowers the pressure a
	# check ADDS, while a treaty regime unwinds what the last ones left behind.
	var carry: float = NUCLEAR_STRAIN_DECAY \
		* (1.0 - ARMS_STRAIN_RELIEF * PoliticsData.arms_safeguards(policies))
	_arms_strain = clampf(_arms_strain * carry + pressure, 0.0, 5.0)
	if means <= 0.0 or tension < 0.05:
		return   # no arsenal at all, or nothing left to fight over

	if _roll("nuclear_fires", due) < nuclear_probability():
		_trigger_nuclear_war(due)


## Chance a strategic exchange happens in a year it is scheduled for, under CURRENT conditions.
##
## Deliberately does NOT touch _arms_strain: the standoff ratchets in _check_nuclear_war, which
## is the simulation.  Asking the forecast what the odds are must not make them worse.
func nuclear_probability() -> float:
	var tension: float = _geopolitical_tension()
	var means: float = _nuclear_means()
	if means <= 0.0 or tension < 0.05:
		return 0.0
	return clampf(NUCLEAR_BASE * tension * means * (1.0 + _arms_strain), 0.0, 0.9)

## ── Runaway AI ───────────────────────────────────────────────────────────────

## Capability nobody understands.  This is the live figure; PoliticsData.existential_risk is
## where the current settings SETTLE, which the politics page shows beside it so the lag between
## moving a slider and the stock answering is visible rather than inferred.
func ai_exposure() -> float:
	return clampf(_ai_capability - _ai_understood, 0.0, 1.0)


## Chance a run-away happens in a year it is scheduled for, under CURRENT conditions.
##
## Squared, so the curve is flat where a civilisation is roughly keeping up and steep where it
## is not: the odds barely move between an exposure of 0.4 and 0.5, and move five times as much
## again between 0.8 and 0.9.  Deliberately does NOT move either stock — the ratchets turn in
## _check_ai_runaway, which is the simulation, and asking what the odds are must not make them
## worse.
func ai_runaway_probability() -> float:
	var e: float = ai_exposure()
	if e <= AI_EXPOSURE_FLOOR:
		return 0.0
	var over: float = (e - AI_EXPOSURE_FLOOR) / (1.0 - AI_EXPOSURE_FLOOR)
	return clampf(AI_RUNAWAY_BASE * over * over, 0.0, 0.9)


## Scheduled run-away roll, and the place both stocks turn.
##
## The ratchets are here rather than on the year clock because that is where every other
## catastrophe keeps its state (see _check_nuclear_war and _arms_strain): a fast-mode frame can
## cross a million years, so anything integrated per year would either be skipped or applied a
## million times.  A scheduled check is the same arithmetic at any timescale.
func _check_ai_runaway() -> void:
	if game_over or year < _next_ai_year:
		return
	if Time.get_ticks_msec() < _ai_cooldown_ms:
		return
	# Rolled on the scheduled year rather than the one the check happens to run in, as the other
	# catastrophes are (_next_on_schedule): a late frame must not re-roll the outcome on reload.
	var due = _next_ai_year
	_next_ai_year   = _next_on_schedule(due, "ai_schedule", AI_GAP_MIN, AI_GAP_MAX)
	_ai_cooldown_ms = Time.get_ticks_msec() + IMPACT_REAL_COOLDOWN_MS

	# Capability closes on what the policy is asking for, and never falls back.  maxf is what
	# makes it a ratchet: cutting the budget stops the climb, it does not undo it.
	var want: float = PoliticsData.ai_autonomy(policies)
	_ai_capability = clampf(maxf(_ai_capability,
		_ai_capability + (want - _ai_capability) * AI_CLOSE_RATE), 0.0, 1.0)
	# Understanding accumulates at whatever is being spent on it, and is likewise kept.
	_ai_understood = clampf(_ai_understood
		+ PoliticsData.ai_alignment_level(policies) * AI_ALIGN_GAIN, 0.0, 1.0)

	var p: float = ai_runaway_probability()
	if p <= 0.0:
		return                                   # understanding is level with capability
	if _roll("ai_runaway", due) < p:
		_trigger_ai_runaway()


## Something the civilisation built to think stops taking instruction, and the run ends.
##
## This is the one ending that holdings do not blunt.  A war is fought between Earth powers, an
## impactor hits one world and a plague crosses on traffic, so each is survived by being
## somewhere else; a system that improves itself has no blast radius to be outside of, and the
## places the species has reached are reachable by what it built.  Saying so is the point of
## having the threat at all — otherwise the answer to every risk in the game is the same answer.
##
## The roster is emptied rather than left standing, because the extinction screen reads the live
## state for its final figures and a headcount of two trillion under that header is a
## contradiction.  _last_catastrophe is recorded on the way out so the run record names it.
func _trigger_ai_runaway() -> void:
	_last_catastrophe = {"kind": "ai", "year": year}
	# Counted off the roster rather than as "Earth plus the colonies": a run that has already
	# lost Earth to something else still holds whatever it holds, and saying one more world than
	# there is would be the only false figure on the screen.
	var worlds: int = 0
	for w: String in world_pop:
		if float(world_pop[w]) > 0.0:
			worlds += 1
	var stars: int = colonized_stars.size()
	world_pop = {}
	_regions = {}
	colonized_planets = []
	colonized_stars = []
	_col_star_set = {}
	stats["current_population"] = 0.0
	_mark_prod_dirty()
	trigger_game_over("Loss of control",
		("Autonomous systems passed out of the civilisation's control. "
		+ "Capability: %d%%. Understood: %d%%. "
		+ "Settled worlds at the threshold: %d. Settled stars: %d. "
		+ "Inhabited worlds: 0.") % [
			int(round(_ai_capability * 100.0)), int(round(_ai_understood * 100.0)),
			worlds, stars])


## A strategic exchange devastates Earth's population and industry.  Off-world colonies
## are spared (the conflict is between Earth powers), so spreading out blunts it.
##
## The toll lands on Earth's own entry in world_pop — the population record.  Writing only the
## stats mirror (as this used to) was re-summed away on the next frame, and it also charged
## the colonies' people to a war they took no part in.
## `at` is the year the exchange was scheduled for, which the toll is rolled with; left out, the
## present.
func _trigger_nuclear_war(at = -1) -> void:
	var pop: float = float(world_pop.get("earth", 0.0))
	if pop <= 0.0:
		return   # nobody left on Earth to fight it
	# Recorded only once there is a war: a check that found Earth empty left a record behind, and
	# a collapse in the colonies within the blame window then ended as "Nuclear war".
	_last_catastrophe = {"kind": "nuclear", "year": year}
	# Every roll below is salted with the year the exchange was scheduled for, so a check that
	# reaches it late — a fast-mode frame crossing years — gives the same war it would have on time.
	var occasion = year if at < 0 else at
	var inhabited: int = 1 + colonized_planets.size()
	var kill_frac: float = _roll_range("nuclear_kill", 0.55, 0.90, occasion) / float(inhabited)
	# Whoever Earth's bunkers can hold survives the exchange no matter how bad it gets.
	var shelter: float = minf(_shelter_capacity("earth"), pop)
	var survivors: float = _sheltered_survivors("earth", pop, kill_frac)
	var lost: float = maxf(0.0, pop - survivors)
	world_pop["earth"] = survivors
	stats["current_population"] = _total_population()

	# Roughly half of Earth's surface industry is destroyed; one Biomass Burner is left
	# so power production (and recovery) can't collapse to zero.  Bunkers are hardened
	# against exactly this, so they always come through, and what is in orbit is untouched.
	if planet_buildings.has("earth"):
		var kept: Array = []
		var slot: int = 0
		# What is in orbit is out of the war's reach; it used to lose half of it too, Orbital
		# Lasers with it, so a war left the next rock less to shoot it with.
		var orbiting: Dictionary = {}
		for b: String in _orbiting_structures("earth"):
			orbiting[b] = true
		for b: String in planet_buildings["earth"]:
			slot += 1
			if _roll("nuclear_razing", occasion, slot) > 0.5 \
					or float((_bdef_cache.get(b, {}) as Dictionary).get("shelter", 0.0)) > 0.0 \
					or orbiting.has(b):
				kept.append(b)
		if not kept.has("Biomass Burner"):
			kept.append("Biomass Burner")
		planet_buildings["earth"] = kept
	_arms_strain = 0.0      # the standoff broke
	_mark_prod_dirty("earth")
	_refresh_stats()

	var notif: Dictionary = {
		"id":       "nuclear_%s" % year,
		"year":     year,
		"title":    "Nuclear War",
		"desc":     "Strategic nuclear exchange recorded on Earth. Population change: −%s (−%d%%). Surface industry: heavily degraded.%s" % [
			Units.format_si_verbose(lost, ""), int(round(lost / pop * 100.0)),
			"" if shelter <= 0.0 else " Shelters held %s below ground." \
				% Units.format_si_verbose(shelter, "")],
		"category": "warning",
	}
	_pending_event_notifications.append(notif)
	if timeline_panel:
		timeline_panel.add_live_event(notif)
	print("[Game] Nuclear war: %s killed." % Units.format_si_verbose(lost, ""))

## Build the CanvasLayer and VBoxContainer used for event notification cards.
func _setup_event_notifications() -> void:
	_event_notif_layer = CanvasLayer.new()
	_event_notif_layer.layer = 50
	_event_notif_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_event_notif_layer)

	var anchor := Control.new()
	anchor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_notif_layer.add_child(anchor)

	_event_notif_vbox = VBoxContainer.new()
	_event_notif_vbox.set_anchor(SIDE_TOP,    0.0)
	_event_notif_vbox.set_anchor(SIDE_RIGHT,  1.0)
	_event_notif_vbox.set_anchor(SIDE_BOTTOM, 0.0)
	_event_notif_vbox.set_anchor(SIDE_LEFT,   1.0)
	_event_notif_vbox.offset_top    = 12
	_event_notif_vbox.offset_right  = -12
	_event_notif_vbox.offset_left   = -12 - 320
	_event_notif_vbox.size_flags_horizontal = Control.SIZE_SHRINK_END
	_event_notif_vbox.add_theme_constant_override("separation", 6)
	anchor.add_child(_event_notif_vbox)

## Spawn a single notification card for the given event dict.
## Cards auto-dismiss after 10 seconds or when the × button is pressed.
func _show_event_card(ev: Dictionary) -> void:
	if not _event_notif_vbox:
		return
	var cat: String      = ev.get("category", "civilization")
	var cat_col: Color   = GameEvents.CATEGORY_COLORS.get(cat, Color.WHITE)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(320, 0)
	var style := UIPalette.inset()
	style.border_color = cat_col
	style.set_border_width_all(2)
	style.border_width_left = 4
	card.add_theme_stylebox_override("panel", style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	card.add_child(hbox)

	# Left accent bar color block
	var bar := ColorRect.new()
	bar.color = cat_col
	bar.custom_minimum_size = Vector2(4, 0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(bar)

	# Text area
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   8)
	margin.add_theme_constant_override("margin_right",  4)
	margin.add_theme_constant_override("margin_top",    6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(margin)

	var txt_vbox := VBoxContainer.new()
	txt_vbox.add_theme_constant_override("separation", 2)
	margin.add_child(txt_vbox)

	# The year the event happened, which every notification carries.  Cards drain one a frame,
	# so in fast mode the clock can be thousands of years past the event by the time its card
	# is drawn; the present year only stands in for one that somehow lacks a date.
	var year_lbl := Label.new()
	year_lbl.text = year_text(Years.held(ev.get("year", year)))
	year_lbl.add_theme_font_size_override("font_size", 10)
	year_lbl.add_theme_color_override("font_color", cat_col)
	txt_vbox.add_child(year_lbl)

	var title_lbl := Label.new()
	title_lbl.text = ev.get("title", "")
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", UIPalette.TITLE)
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt_vbox.add_child(title_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = ev.get("desc", "")
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", UIPalette.DIM)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt_vbox.add_child(desc_lbl)

	# Dismiss button
	var dismiss := Button.new()
	dismiss.text = "×"
	dismiss.flat = true
	dismiss.add_theme_font_size_override("font_size", 16)
	dismiss.add_theme_color_override("font_color", UIPalette.DISABLED)
	dismiss.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	dismiss.pressed.connect(card.queue_free)
	UISound.mark(dismiss, UISound.BACK)
	hbox.add_child(dismiss)

	_event_notif_vbox.add_child(card)

	# Slide in from right
	card.modulate.a = 0.0
	var tween := card.create_tween()
	tween.tween_property(card, "modulate:a", 1.0, 0.35)
	# Auto-dismiss after 10 seconds
	tween.tween_interval(10.0)
	tween.tween_property(card, "modulate:a", 0.0, 0.5)
	tween.tween_callback(card.queue_free)
