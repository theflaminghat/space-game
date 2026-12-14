class_name BuildingData

## Real-world calibration basis (all numbers scaled to game units):
##   Game unit: minerals = grams (g), energy cost = Joules (J), power = Watts (W),
##              compute = FLOP/s (c/s in shorthand below)
##
## COMPUTE SCALE.  A civilisation's compute is population x COMPUTE_PER_INDIVIDUAL (1e17 FLOP/s
## a head, the brain-as-computer estimate), so even a modest world thinks at ~1e26 FLOP/s.  The
## compute entries below were authored at the scale of ONE server room — a Data Center at 20
## FLOP/s — which put them twenty-four orders of magnitude under the people using them: ten
## thousand of the densest of them moved the civilisation's compute by 0.0000000007%, so the
## entire category was unbuildable in any sense that mattered.
##
## They are now authored at the scale everything else here is: one entry is the planetary
## NETWORK, not the building, the same way one swarm panel is 2e10 collectors.  The anchor is
## that a determined build-out should roughly MATCH the population's own thinking rather than
## dwarf it — twenty-two Orbital Compute Cores against ten billion people comes out at about 0.9x, so
## machines are a real second source of compute and never a replacement for being numerous.
##
## Building costs are *bills of materials*: instead of a generic "minerals" lump,
## each structure consumes the specific crafted goods it is really made of
## (produced by the manufacturing recipes in recipes.gd) plus an energy cost.
##
## Power-plant balance: build cost is traded against fuel.  The plants used to cost the same
## ~2.0e-6 g per watt to build, which left the Solar Farm — no fuel, no CO₂, no research —
## better than every one of them.  Now the fewer grams a plant burns, the more it costs to
## stand up, per watt of its level-1 bill:
##     Biomass Burner  0.2 W/g   the floor under the grid, never the cheap choice
##     Solar Farm      0.4 W/g   at 1 AU, falling with the square of the distance from the Sun
##     Nuclear Plant   0.8 W/g   a kilogram-scale fuel load, and the weapons risk
##     Coal / Oil      1.2 W/g   quick to raise, and they burn several times their own mass a day
##     Natural Gas     1.5 W/g
##     Fusion Reactor  1.6 W/g   the endgame; its fuel exists only on moons and gas giants
## All of it from abundant crust-derived materials (Concrete, Steel, Ceramic) — copper is
## avoided in power plants because at 0.02 % of the crust it would bottleneck construction.
## Mine output (below) is sized so a few mines can feed that bill of materials in reasonable
## game-time.
##
## Gating note: try_build only requires that you *hold* a material, so a building
## whose material's recipe you haven't unlocked is never impossible — it simply
## prompts you to research that recipe and craft it.  The one exception is the
## basic Mine, which must stay buildable from the very start: it uses only
## Concrete (abundant, coal-free, craftable with no research) so mine expansion
## can never dead-lock the economy.

# ── Building levels ───────────────────────────────────────────────────────────
## Most infrastructure comes in tiers: the same structure built bigger.  Each level costs
## LEVEL_COST_MULT× more and yields LEVEL_OUTPUT_MULT× more, so a higher tier is the efficient
## choice once you can afford the capital outlay — while level 1 stays buildable forever, and
## stays the only thing a young colony can actually pay for.
##
## Tiers are GENERATED rather than authored (see all()), so every building gains them
## automatically and there is no duplicated data to keep in step.  A building opts out with
## "levels": 1 — used for the Biomass Burner (its min_count floor under the grid belongs to a
## single fixed size) and the Space Elevator (its value is launch multipliers, which don't
## scale).  Coal and oil DO tier: their fuel draw scales with output, so grams-per-watt — and
## therefore the whole fuel/climate balance — is identical at every level.
##
## A tier is 3.5× the output for 3× the bill, only 17 % more per tonne, and it opens on a node
## every building shares.  Where a successor is unlocked by then that does the same job far
## better per tonne, the tier is a row nobody should build.  "build_levels": N stops new
## construction above level N: the higher tiers are still generated, marked "retired" and
## "buildable": false, so a copy standing in an old save keeps its definition and keeps working,
## but none can be built, upgraded into, or put on an automation rule.  It is set where
## verify_no_dominated_buildings found the top tier beaten by something always available beside
## it — the Mine, Workshop, Research Lab, Observatory and Battery Bank, all at tier III.
##
## A tier needs BOTH its level research and the base building's own unlock (Game._unmet_requirement).
##
## A building whose job spans more than three tiers at 3.5x reach can carry its own ladder.
## "levels": N (up to LEVEL_SUFFIX's five) sets how many tiers it has, "level_output_mult" what
## each one yields over the one below in place of LEVEL_OUTPUT_MULT, and "tier_research" the node
## each level needs, indexed by level - 1, in place of LEVEL_RESEARCH.  The bill still grows by
## LEVEL_COST_MULT.  The Orbital Radiator Array is the one that does: the heat it has to shed runs
## from a fusion grid to a whole Dyson swarm, nine orders of magnitude, and one building covers it.
const LEVEL_COUNT:       int   = 3
const LEVEL_COST_MULT:   float = 3.0
const LEVEL_OUTPUT_MULT: float = 3.5
const LEVEL_SUFFIX:      Array = ["", " II", " III", " IV", " V"]
## One research node per tier, shared by every building — a single breakthrough scales the
## whole industrial base rather than gating each structure separately.
const LEVEL_RESEARCH: Array = ["", "precision_manufacturing", "autonomous_factories"]
## Authored keys that shape the ladder and mean nothing on a generated tier: all() strips them.
const LADDER_KEYS: Array = ["levels", "build_levels", "level_output_mult", "tier_research"]

## What each level of `b` yields over the one below: its own "level_output_mult", or the shared one.
static func level_output_mult(b: Dictionary) -> float:
	return float(b.get("level_output_mult", LEVEL_OUTPUT_MULT))

## The authored entries that climb their own ladder rather than the shared one.
static func own_ladders() -> Array:
	var out: Array = []
	for b: Dictionary in BUILDINGS:
		if b.has("tier_research") or b.has("level_output_mult"):
			out.append(b)
	return out

## The tiers that `research_id` opens through a building's own ladder, by catalogue name — what
## the shared LEVEL_RESEARCH line on a research node does not cover.  "megastructure_materials" →
## ["Orbital Radiator Array IV"].
static func tiers_opened_by(research_id: String) -> Array:
	var out: Array = []
	for b: Dictionary in all():
		if int(b.get("level", 1)) <= 1 or not bool(b.get("buildable", true)):
			continue
		if str(b.get("level_research", "")) != research_id:
			continue
		if LEVEL_RESEARCH.has(research_id):
			continue   # the shared line, which the node already describes as "every structure"
		out.append(str(b["name"]))
	return out

## The microchip grade each tier is built from.  A structure whose level-1 cost lists "Microchip"
## has that entry SUBSTITUTED for the chip of its tier, so levelling the industrial base means
## standing up a fabrication line for the better chip first — the research that unlocks the chip
## is not enough on its own, because the chip is a different item that has to be produced.
##
## Only buildings that already needed chips are affected; a concrete mine still needs concrete.
const LEVEL_CHIP: Array = ["Microchip", "AdiabaticChip", "ReversibleChip"]
## The key in an authored cost that the table above replaces.
const CHIP_COST_KEY: String = "Microchip"
## Dictionary blocks scaled by output.  "consumption" is included deliberately: a bigger plant
## burns proportionally more fuel, so tiers don't quietly become free energy.
const LEVEL_OUTPUT_KEYS: Array = ["production", "storage", "consumption"]
## Bare numeric keys scaled the same way.
const LEVEL_SCALAR_KEYS: Array = ["mc_capacity", "farm_capacity", "ranch_capacity", "habitat",
	"atmo_rate", "radiator_capacity", "detection", "shelter",
	"beam_send", "beam_recv", "star_lift_power", "shade_fraction", "husbandry_power",
	"mirror_coverage", "disassembly_rate"]

# ── Renamed and replaced structures ──────────────────────────────────────────
## Old name → the name a save written before the change should load it as.  A base name takes
## every tier with it (renamed_building), so "AI Research Hub II" comes back as "Orbital Compute
## Core II" and keeps the output it was built at.  A full tier name is looked up first and wins,
## for a line whose levels do not map one for one.
const RENAMES: Dictionary = {
	"Compute Core":  "Data Center",
	"Biomass Grid":  "Biomass Burner",   # 1945 grids → real power plants
	"Biomass Plant": "Biomass Burner",
	"Coal Grid":     "Coal Plant",
	"Oil Grid":      "Oil Plant",
	"Storage Depot": "Matter Depot",     # storage split into matter + energy
	"Orbital Cache": "Orbital Vault",
	# Replaced by its orbital successor one for one, at the same compute: a save keeps every
	# FLOP it had, now flying overhead instead of standing on the ground.
	"AI Research Hub": "Orbital Compute Core",
	# Folded into the Orbital Radiator Array's ladder.  Every tier by its FULL name, because the
	# base-name rule would carry the suffix across ("Radiator Swarm II" → "... Array II", a
	# hundred-thousandth of it).  Level V sheds 4e22 W, at least what each swarm tier did (2e21,
	# 7e21, 2.45e22), so a save loses none of the heat it could radiate.
	"Radiator Swarm":     "Orbital Radiator Array V",
	"Radiator Swarm II":  "Orbital Radiator Array V",
	"Radiator Swarm III": "Orbital Radiator Array V",
}

## What a building an older save names is called now: itself when nothing renamed it.
static func renamed_building(building_name: String) -> String:
	if RENAMES.has(building_name):
		return str(RENAMES[building_name])
	for suffix: String in LEVEL_SUFFIX:
		if suffix == "" or not building_name.ends_with(suffix):
			continue
		var base: String = building_name.left(building_name.length() - suffix.length())
		if RENAMES.has(base):
			return str(RENAMES[base]) + suffix
	return building_name

# ── Structures there can only be one of ───────────────────────────────────────
## "max_count": n caps how many of a structure may stand on ONE BODY — used by the Shkadov
## Mirror, which is one mirror and not a fleet of them.  Levelling it up is then the only way to
## make it do more, which is what a megastructure should be: the thing gets bigger rather than
## more numerous.
##
## Counted per BASE NAME, across every tier together.  The tiers are separate catalogue entries
## (see all()), so a cap read per entry would let the player stand three mirrors by building one
## of each size.  Game.build_room() is the enforcement and counts what is queued as well;
## everything without the key has no cap at all.
##
## Deliberately not erased by _scaled() the way "min_count" is: a floor under the grid belongs to
## the base tier alone, but a ceiling on the family has to be carried by every tier of it or the
## higher ones would be uncapped.

## Every tier of `base_name` by catalogue name, in level order — "Mine" → ["Mine", "Mine II",
## "Mine III"].  Built once over all(), because the callers that need it (the per-family count a
## cap is measured against) would otherwise rescan the whole catalogue per structure.
static var _tier_names: Dictionary = {}
static func tiers(base_name: String) -> Array:
	if _tier_names.is_empty():
		for b: Dictionary in all():
			var base: String = str(b.get("base_name", b["name"]))
			if not _tier_names.has(base):
				_tier_names[base] = []
			(_tier_names[base] as Array).append(str(b["name"]))
	return _tier_names.get(base_name, [])

## The coverage the biggest mirror in the catalogue gives — what "the thruster at full size"
## means.  Read rather than written down, so the achievement for it cannot drift out of step with
## the numbers below.
static func max_mirror_coverage() -> float:
	var best: float = 0.0
	for b: Dictionary in all():
		best = maxf(best, float(b.get("mirror_coverage", 0.0)))
	return best

# ── Single buildings, not complexes ───────────────────────────────────────────
## Entries were originally authored at REGIONAL FLEET scale — one "Coal Plant" meant 132 GW of
## national generating capacity, not a power station.  "units" is how many real buildings an
## authored entry lumped together; all() divides its cost AND every output by that number, so
## each catalogue entry is one actual structure with a plausible real-world rating.
##
## Dividing output and cost by the same factor leaves the economy mathematically identical —
## K buildings at 1/K the size and 1/K the price is exactly the old entry.  Game.start_new_game
## multiplies the 1945 fleet counts by the same factor, so a fresh game has the same grid it
## always had, now expressed as thousands of real stations instead of dozens of abstractions.
## Blocks divided by "units" and lifted by Units.MASS_SCALE.  "consumption" is deliberately
## absent: fuel burn is authored directly in real grams per day per building (see the plants
## below), so it must skip both transforms.  It still rides the LEVEL scaling, because a plant
## with 3.5× the output really does burn 3.5× the fuel.
const UNIT_KEYS: Array = ["cost", "production", "storage"]

## base name → how many real buildings the authored entry represented.
const UNITS: Dictionary = {
	"Biomass Burner":   200,     # 132 GW fleet → 660 MW station
	"Coal Plant":       200,     # 132 GW fleet → 660 MW unit
	"Oil Plant":        300,     # 132 GW fleet → 440 MW unit
	"Natural Gas Burner": 264,   # 132 GW fleet → 500 MW combined-cycle unit
	"Solar Farm":       1000,    # 50 GW fleet  → 50 MW utility farm
	"Nuclear Plant":    300,     # 300 GW fleet → 1 GW reactor
	"Fusion Reactor":   1000,    # 1.5 TW fleet → 1.5 GW plant
	"Thermal Radiator": 1000,    # 4 TW fleet   → 4 GW radiator array
	"Bunker":           1000,    # 200 M sheltered → 200 k per shelter
	"Ground Rectenna":  1000,    # 5 TW fleet    -> 5 GW station
	"Microwave Uplink": 1000,    # 5 TW fleet    -> 5 GW station
	"Orbital Rectenna": 1000,    # 20 TW fleet   -> 20 GW platform
	"Power Relay Satellite": 1000,  # 25 TW fleet -> 25 GW relay
}

## How many real buildings the authored entry for `base_name` represented (1 when unlisted).
static func units(base_name: String) -> int:
	return maxi(1, int(UNITS.get(base_name, 1)))

## Divide an authored entry down to one real building.
static func _to_single_unit(b: Dictionary) -> Dictionary:
	var k: int = units(str(b["name"]))
	if k <= 1:
		return b
	var f: float = 1.0 / float(k)
	for key: String in UNIT_KEYS:
		var blk: Dictionary = b.get(key, {})
		for res: String in blk:
			blk[res] = float(blk[res]) * f
	for key: String in LEVEL_SCALAR_KEYS:
		if b.has(key):
			b[key] = float(b[key]) * f
	return b

## Lift every MASS in an entry onto realistic footing (see Units.MASS_SCALE).  Energy, science,
## compute, shelter, capacity and detection figures are left alone — they are not masses.
static func _to_real_mass(b: Dictionary) -> Dictionary:
	var m: float = Units.MASS_SCALE
	for key: String in UNIT_KEYS:   # cost, production, storage
		var blk: Dictionary = b.get(key, {})
		for res: String in blk:
			if res not in Units.NON_MASS_KEYS:
				blk[res] = float(blk[res]) * m
	if b.has("atmo_rate"):          # grams pulled from the atmosphere per day
		b["atmo_rate"] = float(b["atmo_rate"]) * m
	# Work units are material throughput — a mass-like quantity — for factory floor space
	# and for arable land alike.
	for wk: String in ["mc_capacity", "farm_capacity", "ranch_capacity"]:
		if b.has(wk):
			b[wk] = float(b[wk]) * m
	# Stored energy is not a mass, but it was authored at a token scale — lift it to the real
	# capacity of the installation (see Units.ENERGY_STORAGE_SCALE).
	var stor: Dictionary = b.get("storage", {})
	if stor.has("energy"):
		stor["energy"] = float(stor["energy"]) * Units.ENERGY_STORAGE_SCALE
	return b

static var _expanded: Array = []

## The full catalogue: every authored building plus its generated higher tiers.  Use this
## everywhere instead of BUILDINGS, which holds level 1 only.
static func all() -> Array:
	if _expanded.is_empty():
		for authored: Dictionary in BUILDINGS:
			# Reduce the authored fleet entry to ONE building, put its masses in real units,
			# then tier the result.
			var b: Dictionary = _to_real_mass(_to_single_unit(authored.duplicate(true)))
			var lv1: Dictionary = b.duplicate(true)
			lv1["level"] = 1
			lv1["base_name"] = str(b["name"])
			lv1["level_research"] = ""
			for k: String in LADDER_KEYS:
				lv1.erase(k)
			_expanded.append(lv1)
			# Every tier it has, unless it says otherwise.  This was LEVEL_COUNT, which retired
			# levels IV and V of a building authored with five.
			var buildable_to: int = int(b.get("build_levels", _levels_for(b)))
			for lv in range(2, _levels_for(b) + 1):
				var tier: Dictionary = _scaled(b, lv)
				if lv > buildable_to:
					tier["retired"] = true
					tier["buildable"] = false
				_expanded.append(tier)
	return _expanded

## How many tiers a building has: its explicit "levels", or LEVEL_COUNT when it has any scalar
## output worth scaling.  A structure that only carries special effects gets no tiers.
## One catalogue entry by name (any tier), or {} if there is no such building.  Game keeps its
## own O(1) cache for the hot path; this is for the panels, which ask rarely.
static func find(building_name: String) -> Dictionary:
	for b: Dictionary in all():
		if str(b.get("name", "")) == building_name:
			return b
	return {}


static func _levels_for(b: Dictionary) -> int:
	if b.has("levels"):
		return maxi(1, int(b["levels"]))
	if not (b.get("production", {}) as Dictionary).is_empty():
		return LEVEL_COUNT
	for k: String in LEVEL_OUTPUT_KEYS + LEVEL_SCALAR_KEYS:
		if b.has(k):
			return LEVEL_COUNT
	return 1

## One generated tier: the authored building with its costs and outputs scaled.
static func _scaled(base: Dictionary, level: int) -> Dictionary:
	var d: Dictionary = base.duplicate(true)
	var cost_f: float = pow(LEVEL_COST_MULT,   float(level - 1))
	var out_f:  float = pow(level_output_mult(base), float(level - 1))
	d["name"] = str(base["name"]) + str(LEVEL_SUFFIX[mini(level - 1, LEVEL_SUFFIX.size() - 1)])
	d["base_name"] = str(base["name"])
	d["level"] = level
	var ladder: Array = base.get("tier_research", LEVEL_RESEARCH)
	d["level_research"] = str(ladder[mini(level - 1, ladder.size() - 1)])
	for k: String in LADDER_KEYS:
		d.erase(k)
	d.erase("min_count")   # the "always keep one running" floor belongs to the base tier only
	var costs: Dictionary = d.get("cost", {})
	for k: String in costs:
		costs[k] = float(costs[k]) * cost_f
	# A higher tier is built from a better chip.  Substituted rather than added, so the bill is
	# the same shape it always was — this tier simply cannot be built out of the old generation's
	# electronics.
	var chip: String = str(LEVEL_CHIP[mini(level - 1, LEVEL_CHIP.size() - 1)])
	if chip != CHIP_COST_KEY and costs.has(CHIP_COST_KEY):
		costs[chip] = costs[CHIP_COST_KEY]
		costs.erase(CHIP_COST_KEY)
	for key: String in LEVEL_OUTPUT_KEYS:
		var blk: Dictionary = d.get(key, {})
		for k: String in blk:
			blk[k] = float(blk[k]) * out_f
	for k: String in LEVEL_SCALAR_KEYS:
		if d.has(k):
			d[k] = float(d[k]) * out_f
	return d

## Build-panel grouping.  Every entry carries a "category"; these give the section order and
## their display names, so the list reads as an organised catalogue rather than one long roll.
const CATEGORY_ORDER: Array = [
	"power", "storage", "extraction", "industry",
	"science", "observation", "habitation", "support", "defense",
]
const CATEGORY_LABELS: Dictionary = {
	"power":       "Power",
	"storage":     "Storage",
	"extraction":  "Extraction",
	"industry":    "Industry",
	"science":     "Science",
	"observation": "Observation",
	"habitation":  "Habitation",
	"support":     "Support",
	"defense":     "Defence",
}
const CATEGORY_COLORS: Dictionary = {
	"power":       Color(1.00, 0.82, 0.40),
	"storage":     Color(0.55, 0.90, 0.65),
	"extraction":  Color(0.80, 0.68, 0.50),
	"industry":    Color(0.70, 0.78, 0.92),
	"science":     Color(0.60, 0.80, 1.00),
	"observation": Color(0.75, 0.70, 1.00),
	"habitation":  Color(0.95, 0.72, 0.80),
	"support":     Color(0.60, 0.85, 0.88),
	"defense":     Color(0.95, 0.55, 0.50),
}

## "allowed_types" names the kinds of body a structure can stand on:
##   rocky      planets and moons with a surface
##   gas_giant  built in the envelope or in orbit; no ground
##   star       solar orbit (opened by Space Power Infrastructure)
##   belt       the main asteroid belt and the Kuiper belt: microgravity rubble with no air,
##              weather, water cycle or gravity well.  So nothing that burns fuel in air, farms
##              open ground, runs water downhill, condenses an atmosphere, climbs a tether, catches
##              a beam through air, or shelters a population from events that never reach a belt.

## Encyclopedia text, by base name: what the structure is and any behaviour its stats don't show.
## Numbers live in BUILDINGS (the encyclopedia prints them from there), so none are repeated here.
const DESCRIPTIONS: Dictionary = {
	"Biomass Burner": "Power station fired on wood and crop residue. It regrows its own feedstock, so it burns nothing from inventory. The last one on a world cannot be demolished, and an asteroid impact, nuclear exchange or relativistic strike always leaves one standing, so a world's grid never falls to zero. That is what it is for: it is the dearest power there is to build.",
	"Coal Plant": "Pulverised-coal steam station. Cheap and quick to build for its output, and it burns several times its own mass in coal every day. Burns coal from its world's inventory; when supply falls short, output and CO₂ emissions fall in proportion, and only the plants burning that fuel are affected.",
	"Natural Gas Burner": "Combined-cycle gas turbine. Emits about half the CO₂ of a coal station per watt generated. Burns natural gas (CH₄) from its world's inventory.",
	"Oil Plant": "Oil-fired steam station. Burns refined fuel oil, not crude: crude must first pass through Oil Refining. Crude oil is scarce in Earth's crust, so mining alone cannot sustain a large oil fleet.",
	"Matter Depot": "Steel silos and concrete bunkers. Raises the civilisation-wide matter storage cap. Ground only.",
	"Orbital Construction Station": "Docks, gantries and a foundry flying free. The only manufacturing capacity that needs no ground under it, and the difference between a stellar build site that raises a megastructure in a human lifetime and one that takes an age. Solar orbit starts with nothing but its baseline industry, and the first station cannot be built where there is no industry, so it is flown out prefabricated from a world that has some.",
	"Battery Bank": "Racks of sodium-ion cells. Raises the civilisation-wide energy storage cap, holding twice what a Flywheel Array does per tonne. Built from cells, so it needs a Battery Production line.",
	"Flywheel Array": "Rotors spun in vacuum housings, storing energy kinetically. Raises the energy storage cap; can stand on gas giants.",
	"Pumped Hydro Storage": "Water pumped uphill behind a dam. The only grid-scale energy store of 1945. Needs terrain and gravity, so rocky bodies only.",
	"Solar Farm": "Utility-scale photovoltaic plant. Burns nothing and emits nothing. Output is proportional to the Sun's current luminosity: it rises as Sol brightens, peaks on the giant branches and falls to almost nothing once only a white dwarf remains. It also falls with the square of the distance from the Sun: a farm on Mars collects under half what one on Earth does, one in the belt an eighth and one over Jupiter a twenty-seventh.",
	"Mine": "Surface excavation. Yield is divided across the crust of the body it stands on, following the Extraction tab's allocation if one is set and crustal abundance otherwise. Mines on a moon deliver to their parent planet's inventory. Requires only concrete and no research, so mining can always be expanded.",
	"Atmospheric Condenser": "Refrigerated intake towers that liquefy and fractionate the air. Yield is divided across the atmosphere of the body it stands on, following the Extraction allocation for any atmospheric compound it names and atmospheric abundance otherwise. The only source of volatiles the crust does not hold, and the only extraction possible on a gas giant. A body with no atmosphere yields nothing.",
	"Workshop": "Assembly halls and machine tools. Adds factory capacity to its world: the manufacturing work that recipes and construction draw on each day.",
	"Nuclear Plant": "Pressurised-water reactor. Burns enriched uranium from Uranium Enrichment or Thorium Activation and emits no CO₂. Each reactor counts toward latent weapons capability, which raises the probability of nuclear war while humanity is concentrated on few worlds. The Arms Control policy puts most of that capability under safeguards.",
	"Research Lab": "A world's instrumented laboratories. Adds fixed compute on top of the population's own thinking.",
	"Swarm Collector Array": "One Dyson swarm collector array, assembled in solar orbit rather than launched from a surface. At level I it is a deployed Solar Satellite: it takes the next free slot on the swarm's rings, and the power it beams back is set by that ring's distance from the Sun and by the Sun's current output. Each level is a larger array, collecting as much more as every structure's next level makes, and the top level fills its slot, so a ring of them is closed and a swarm of them encloses the star. The swarm's total capacity is fixed by its rings, so arrays built here and satellites flown here compete for the same slots.",
	"Observatory": "Optical survey telescope. Adds signature-detection power, which sets how quickly alien civilisations are resolved once their light has reached Sol. Detection power is zero until Radio Astronomy is researched.",
	"Radio Telescope Array": "Radio dishes and a correlator. Adds signature-detection power.",
	"Space Telescope": "Observatory in orbit, above atmospheric absorption and noise. Adds signature-detection power.",
	"Automated Mine": "Robotic excavators and conveyors. Yield is divided across the crust exactly as a Mine's is.",
	"Factory": "Production lines with automated tooling. Adds factory capacity to its world.",
	"Data Center": "A planetary network of liquid-cooled server halls. Adds fixed compute — about twice a Research Lab.",
	"Orbital Habitat": "Spun cylinder holding its own air, gravity and farmland. Houses people independently of the body it orbits and adds farm capacity. The only habitation that can be built in solar orbit. Draws power from the energy reserve every day.",
	"Colony Dome": "Pressurised surface habitation. No world but Earth has a biosphere, so a colony's population ceiling is the habitat built for it; on a colony in the Sol system that ceiling is further scaled by how much power the world's own grid generates. Every colony ship lands with one. Draws power from the energy reserve every day.",
	"Bunker": "Deep, hardened, stocked shelter network. In an asteroid impact or nuclear exchange on its world, at least this many people survive. Bunkers are the only structures that come through those events standing.",
	"Fusion Reactor": "Superconducting tokamak plant. Burns helium-3, which cannot be manufactured: it is condensed from gas-giant atmospheres or mined from moon regolith. Emits no CO₂, and runs whatever the Sun is doing.",
	"Automated Factory": "Lights-out robotic plant; the densest source of factory capacity.",
	"Orbital Laser": "Directed-energy array. With one standing on any world, the star map can fire light-speed pulses at other star systems, and inbound relativistic missiles and berserker swarms can be destroyed on approach at the cost of one shot. Each laser holds a shot's charge of its own, filled from the energy reserve before anything else draws on it, and the grid recharges it between shots. In orbit, it comes through what razes the surface. An inbound asteroid takes luck: a shot breaks it up some of the time, and each laser needs time to recharge before the next, so more lasers are more shots before it arrives. Laser strikes against human worlds cannot be intercepted.",
	"Orbital Compute Core": "Server modules flown in orbit, each cooled by its own radiators straight to the cold of space. The densest compute a civilisation can put up; enough of them rival the population's own thinking. Built in orbit, so it stands over any world, out in the belt or in solar orbit.",
	"Thermal Radiator": "Field of high-emissivity panels on the ground of a rocky world that sheds waste heat to space. Raises radiating capacity; power drawn beyond radiating capacity is curtailed.",
	"Farm": "Open fields. Adds farm capacity; the crop is chosen as a recipe in the Production tab. Requires weather, so rocky bodies only.",
	"Ranch": "Pens, pasture and handling. Adds ranch capacity, which livestock recipes draw on; the animal is chosen as a recipe.",
	"Hydroponics Bay": "Sealed growing racks under lamps. Farm capacity without soil or sky. Draws power from the energy reserve every day.",
	"Climate-Controlled Farm": "Pressurised, temperature-regulated field under glass. Close to open-field farm capacity, plus ranch capacity, on worlds with no biosphere. Draws power from the reserve and CO₂ and ammonia from its world's inventory every day.",
	"Ground Rectenna": "Rectifying antenna farm. Adds receiving capacity to the power-beam network. The figure is delivered power, after atmospheric losses.",
	"Microwave Uplink": "Phased-array transmitter. Adds sending capacity to the power-beam network.",
	"Orbital Rectenna": "Receiving aperture in orbit, where no atmosphere scatters the beam. Adds receiving capacity.",
	"Power Relay Satellite": "Mirror-and-array platform with superconducting busbars. Adds sending capacity.",
	"Orbital Radiator Array": "Free-flying radiator panels in high orbit. Each level sheds a hundred times the heat of the one below, from a fusion grid at level I to a finished Dyson swarm at level V.",
	"Orbital Power Grid": "Receiving and relaying constellation around one world. Adds both sending and receiving capacity.",
	"Stellar Rectenna Grid": "Receiving aperture at planetary-orbit scale, sized to land a Dyson swarm's output.",
	"Swarm Relay Network": "Phased transmitting apertures strung between the swarm's collectors and the worlds that use the power.",
	"Orbital Ring Store": "Superconducting loop of orbital diameter, holding current indefinitely. Stellar-scale energy storage.",
	"Sunshade Constellation": "Light sails flown sunward of the inner worlds, held in place by the pressure of the light they block. They do nothing to the star — they stand between it and the planets. Shading offsets greenhouse warming directly, so a cooked Earth recovers, but every solar collector on a shaded world makes proportionally less, and shading past what the CO₂ is doing cools the world below its ceiling again.",
	"Shkadov Mirror": "A statite sail flown to one side of the Sun: it reflects the star's light back, and the star feels the recoil. It burns nothing and needs no crew — the engine is the star itself, and the mirror only has to stand. There is one of it, hanging over the photosphere; retrofitting it to the next level makes it wider, and the share of the star's sky it covers is the thrust. Thrust is a fraction of the star's light-momentum against its whole mass, so the answer comes in millimetres per second per century; left standing for geological time it moves the solar system light-years. A brighter star pushes harder and a lighter one is easier to push, so lifting cuts both ways. Aim it from the star map.",
	"Core Mixing Array": "Driven circulation reaching from the Sun's envelope into its core, feeding it unburnt hydrogen it would never otherwise meet. Costs energy and returns time: the star's clock runs backwards while the array works, though never past the year the run began. Unlike lifting it removes no mass, so the Sun keeps its light — and yields nothing but the extra years.",
	"Planetary Disassembler": "Mass drivers, orbital catchers and autonomous excavation that lift a world into orbit a layer at a time — atmosphere, then crust, then mantle, then core, because you cannot reach a core through a mantle. Draws energy at the binding energy of what it removes, which for a planet is four to five orders of magnitude cheaper per kilogram than lifting the same mass off the Sun. What comes up lands in the body's own inventory; what is left when the last layer goes is nothing at all, and anything still held there is carried home. A world shrinks as it is eaten: its carrying capacity falls with its mass, and the people on it go with it.",
	"Star Lifter": "Magnetic nozzles standing off the photosphere, driving a controlled wind off the Sun and collecting it as hydrogen. Draws its rated power from the civilisation's reserve and converts it into lifted mass at the binding energy of the material removed. Every kilogram taken off Sol dims it slightly and lengthens its life: the red-giant date moves further away for as long as the lifters run. The hydrogen lands in the Sun's own inventory.",
	"Space Elevator": "Carbon-composite tether from the surface to beyond geostationary altitude. Launches departing its world need fewer vehicles and less propellant and arrive sooner. Also generates power.",
	"Orbital Vault": "Sealed orbital storage domes. Raises the matter storage cap; unlike the Matter Depot, it can be built in solar orbit and on gas giants.",
	"Orbital Battery": "Orbital battery farm. Raises the energy storage cap.",
	"Superconducting Storage Ring": "Current circulating in a chilled superconducting loop. Dense energy storage.",
}

const BUILDINGS := [
	# ── 1945 fossil power infrastructure (a starting fleet AND buildable) ──────
	# The 1945 global energy supply is a FLEET of regional power stations rated
	# 132 GW each.  Game.start_new_game() grants 10 biomass + 10 coal + 5 oil = 25
	# stations → 1.32e12 + 1.32e12 + 6.6e11 = 3.3e12 W (a 40/40/20 split, ≈ the real
	# 1945 supply of ~100 EJ/yr).  At default policy this is exactly the 3.3 TW the
	# grid shows on a fresh game.
	# These are the cheap, dirty workhorse of the early grid: buildable from the
	# start (no research gate) with a modest bill of materials — but every one vents
	# CO₂ while it runs, so leaning on them warms the planet.  The Biomass Burner's
	# "min_count": 1 keeps at least one running so energy production can never
	# collapse (which would soft-lock the economy, since building anything costs
	# energy).  Solar/nuclear/fusion cost more (or are gated) but emit nothing.
	# "co2_per_energy" = grams of CO₂ vented to the atmosphere per unit of energy
	# generated (per game-day of running).  Combustion intensities differ by fuel:
	# coal is dirtiest, oil cleanest, biomass in between.
	# "consumption" = grams of fuel drawn from THIS WORLD's inventory per game-day, per
	# building (same time base as mine output and recipe inputs).  A plant that can't be
	# fed throttles in proportion to the fuel it does get — producing less power and
	# venting proportionally less CO₂ — so fossil power is finite and competes with
	# manufacturing for the same coal.  The Biomass Burner deliberately has NO fuel line:
	# it regrows its own feedstock, which keeps it a fuel-free floor under the grid so
	# its "min_count": 1 can still guarantee power never collapses.
	# Energy costs stay under the base energy storage cap (1e5) so these are
	# buildable from the start without first raising the cap with storage; the
	# real investment is the (uncapped) Concrete/Steel bill of materials.
	# What that bill is per watt is set by the fuel (see "Power-plant balance" at the top):
	# a fossil station is cheap to raise and burns several times its own mass a day.
	# Biomass Burner — twice the old 2.0e-6 g/W.  It is the plant that can never be lost,
	# and that is all it is for: at 0.2 W/g it is the dearest power there is to build, so
	# nobody puts one up as a cheap fuel-free coal plant.
	{"name": "Biomass Burner",
		"levels": 1,
		"category": "power",
		"min_count": 1,
		"allowed_types": ["rocky"],
		"cost": {"Concrete": 320_000, "Steel": 208_000, "energy": 40_000},
		"production": {"energy": 1.32e11},   # 132 GW
		"co2_per_energy": 38.0},
	# Coal is ~0.05 % of Earth's crust, so a handful of mines can just about feed the
	# starting coal fleet — but every gram burned is a gram the smelters don't get.
	{"name": "Coal Plant",
		"category": "power",
		"allowed_types": ["rocky"],
		"cost": {"Concrete": 53_000, "Steel": 35_000, "energy": 50_000},
		"production": {"energy": 1.32e11},   # 132 GW fleet → 660 MW unit
		# 660 MW at ~38 % thermal efficiency on 24 MJ/kg coal = 72 kg/s = 6.25e9 g/day.
		# Authored per BUILDING in real grams/day (skips the units + MASS_SCALE transforms).
		"consumption": {"Coal": 6.25e9},
		"co2_per_energy": 45.0},
	# Burns FUEL OIL, not crude — the barrel goes through the Oil Refining still first.
	# Natural Gas Burner — combined-cycle gas turbine.  The cleanest thing that burns: ~50 g of
	# CO2 per MJ against coal's ~95, so it emits a little over half what a coal station does for
	# the same power.  500 MW at ~60 % efficiency on 55 MJ/kg methane = 15 kg/s = 1.31e9 g/day,
	# authored per BUILDING in real grams/day like the other fuelled plants.
	{"name": "Natural Gas Burner",
		"category": "power",
		"allowed_types": ["rocky"],
		"cost": {"Concrete": 40_000, "Steel": 29_000, "energy": 45_000},
		"production": {"energy": 1.32e11},   # 132 GW fleet → 500 MW unit
		"consumption": {"CH4": 1.31e9},
		"co2_per_energy": 24.0},

	# Oil is ~5000× rarer than coal in the crust, so oil plants can never be sustained by
	# mining alone: they burn down the inherited reserve and then starve.  Peak oil, modelled.
	{"name": "Oil Plant",
		"category": "power",
		"allowed_types": ["rocky"],
		"cost": {"Concrete": 53_000, "Steel": 35_000, "energy": 50_000},
		"production": {"energy": 1.32e11},   # 132 GW fleet → 440 MW unit
		# 440 MW at ~40 % efficiency on 42 MJ/kg fuel oil = 26 kg/s = 2.26e9 g/day.
		"consumption": {"FuelOil": 2.26e9},
		"co2_per_energy": 32.0},

	# ── Always available ──────────────────────────────────────────────────────
	# Matter Depot — steel silos + concrete bunkers.  Raises the matter cap only.  Ground only:
	# silos and bunkers need ground to stand on, and solar orbit has the Orbital Vault for the
	# same job.
	{"name": "Matter Depot",
		"category": "storage",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Steel": 16_000, "Concrete": 8_000, "energy": 15_000},
		"production": {},
		"storage": {"minerals": 1_000_000.0}},

	# ── Energy storage ─────────────────────────────────────────────────────────
	# Several distinct kinds, each raising the energy cap only.  They trade off the
	# same way real grid storage does: cheap-but-bulky mechanical stores (pumped hydro,
	# flywheels) using abundant materials, vs. dense tech-gated stores (superconducting
	# rings) that hold far more per build but need advanced materials/research.  Build
	# costs stay under the base energy cap (1e5) where they're meant to be reachable
	# from the start; later ones assume you've already raised the cap with earlier ones.

	# Battery Bank — racks of sodium-ion cells on the ground.  It used to be steel and copper
	# and the worst store per tonne there was, beaten by the flywheels unlocked beside it.  It
	# is built from cells now — the Battery Production line — which is what lets it hold twice
	# what a flywheel does per tonne: the first dense store, half an Orbital Battery, and
	# gated by the research that makes the cells.
	{"name": "Battery Bank",
		"build_levels": 2,   # III loses to the Orbital Battery, open by then
		"category": "storage",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Battery": 6_000, "Steel": 4_000, "Cu": 2_000, "energy": 15_000},
		"production": {},
		"storage": {"energy": 2_000_000.0}},

	# Flywheel Array — kinetic storage in vacuum-spun rotors.  Cheap, copper-light,
	# works anywhere; modest capacity.
	{"name": "Flywheel Array",
		"category": "storage",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 30_000, "Cu": 6_000, "energy": 25_000},
		"production": {},
		"storage": {"energy": 3_000_000.0}},

	# Pumped Hydro Storage — water pumped uphill behind a dam.  Bulk storage from
	# abundant materials (concrete + steel), but needs a gravity well + terrain, so
	# rocky worlds only.  The cheapest energy per unit stored early on: a tenth more per tonne
	# than a Flywheel Array and no copper, which is what it trades for needing a rocky world.
	{"name": "Pumped Hydro Storage",
		"category": "storage",
		"allowed_types": ["rocky"],
		"cost": {"Concrete": 50_000, "Steel": 15_000, "energy": 40_000},
		"production": {},
		"storage": {"energy": 6_000_000.0}},

	# Solar Farm — utility-scale photovoltaic plant, 50 GW.  The early, clean,
	# fuel-free option: three times a coal station's bill per watt, and nothing to burn
	# afterwards.  Rated at 1 AU: Game._insolation_at scales it by the inverse square of
	# its world's distance from the Sun, so it is worth most close in and next to nothing
	# past the belt, where the colonies run on reactors.
	{"name": "Solar Farm",
		"category": "power",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"SolarPanel": 80_000, "Steel": 20_000, "energy": 50_000},
		"production": {"energy": 5.0e10},   # 50 GW (50e9 × 2.0e-6 = 100 000 g)
		# Output follows the Sun.  A panel is not a generator, it is a collector, so its yield
		# rises with the ageing main sequence, spikes absurdly on the red-giant branch, and goes
		# effectively dark once nothing is left but a white dwarf.  Everything that makes power
		# in this game runs out eventually; this is how the solar fleet does it.  Distance
		# dims it as well: a farm over Jupiter collects a twenty-seventh of one on Earth.
		"solar": true},

	# Mine — surface excavator on a concrete pad.  Concrete is coal-free and needs
	# no research, so the first mines are always buildable (no bootstrap lock).
	# Output is sized so a handful of mines can actually feed power-plant construction:
	# extracted mass is split across the crust by composition, then refined, so at
	# 8 000 g/day the abundant ores (Fe₂O₃ for steel, CaO/SiO₂ for concrete) supply a
	# 132 GW fossil station in roughly two months of game-time with the 6 starting mines.
	{"name": "Mine",
		"build_levels": 2,   # III loses to the Automated Mine, open by then
		"category": "extraction",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Concrete": 10_000, "energy": 1_500},
		"production": {"minerals": 8_000.0}},

	# Atmospheric Condenser — refrigerated intake towers that liquefy the air and fractionate
	# it.  The companion to the Mine: where a mine splits its yield across the CRUST, this
	# splits across the ATMOSPHERE ("atmo_rate", grams/game-day), so it is the only way to reach
	# volatiles the ground doesn't hold — N₂, O₂, and water on Earth; CO₂ on Venus and Mars.
	# Yield therefore depends entirely on where it stands, and a body with no atmosphere gives
	# nothing.  Costlier than a mine (refrigeration plant, not an excavator), but like a mine it
	# has no running cost once built.
	{"name": "Atmospheric Condenser",
		"category": "extraction",
		"allowed_types": ["rocky", "gas_giant"],
		"cost": {"Steel": 24_000, "Cu": 6_000, "Concrete": 12_000, "energy": 20_000},
		"production": {},
		"atmo_rate": 6_000.0},

	# Workshop — light assembly halls + machine tools.  Raises a world's Manufacturing
	# Capacity: how much it can run in the recipe panel at once.  "mc_capacity" is in
	# work-units/day, on top of the manual base every inhabited world has (Game.BASE_MC).
	# Buildable from the start so a young economy can scale industry before research lands.
	{"name": "Workshop",
		"build_levels": 2,   # III loses to the Factory and the Automated Factory
		"category": "industry",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 8_000, "Concrete": 6_000, "energy": 10_000},
		"production": {},
		"mc_capacity": 15_000.0},

	# ── Tier 1 (research-gated) ───────────────────────────────────────────────
	# Nuclear Plant — multi-unit PWR complex, 300 GW.  Dearer to build than a fossil
	# station (0.8 W/g against coal's 1.2) and a hundred thousand times lighter to fuel, with
	# no CO₂: the workhorse once nuclear_power is researched, and the power of every colony
	# too far out for sunlight.
	# Burns ENRICHED uranium, not ore — the Uranium Enrichment cascade has to run first.
	# A 1 GW PWR loads ~27 t of fresh fuel a year, so ~75 kg/day per reactor.  Authored per
	# BUILDING in real grams/day, like the other fuelled plants.
	{"name": "Nuclear Plant",
		"category": "power",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Concrete": 200_000, "Steel": 90_000, "Ceramic": 10_000, "energy": 80_000},
		"production": {"energy": 3.0e11},   # 300 GW fleet → 1 GW reactor
		"consumption": {"EnrichedU": 7.5e4}},

	# Research Lab — precision instruments + clean-room optics.
	# Steel frame, glass optics, copper wiring.
	{"name": "Research Lab",
		"build_levels": 2,   # III loses to the Data Center, open by then
		"category": "science",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Concrete": 3_000, "Glass": 3_000, "Cu": 1_500, "energy": 20_000},
		"production": {"compute": 1.25e24}},

	# ── Signature detection (finding alien civilisations) ─────────────────────
	# "detection" raises the per-year chance of resolving an alien system's signature
	# once its light has reached Sol.  A ground Observatory is buildable from the start;
	# the space telescope (above the atmosphere) and the deep-space array see far more.
	{"name": "Observatory",
		"build_levels": 2,   # III loses to the Radio Telescope Array, chips and all
		"category": "observation",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Concrete": 6_000, "Glass": 4_000, "Cu": 2_000, "energy": 15_000},
		"production": {},
		"detection": 4.0},
	# Radio Telescope Array — dishes + correlator electronics; picks up faint transmissions.
	{"name": "Radio Telescope Array",
		"category": "observation",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Steel": 40_000, "Cu": 20_000, "Microchip": 4_000, "energy": 60_000},
		"production": {},
		"detection": 50.0},
	# Space Telescope — an orbiting observatory above the atmosphere's blur and noise.
	{"name": "Space Telescope",
		"category": "observation",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 120_000, "Glass": 60_000, "Superconductor": 8_000, "Microchip": 20_000, "energy": 300_000},
		"production": {},
		"detection": 400.0},

	# ── Tier 2 ────────────────────────────────────────────────────────────────
	# Automated Mine — robotic excavators + conveyors (10× basic mine).
	# Steel chassis, control microchips, plastic conveyor components.
	{"name": "Automated Mine",
		"category": "extraction",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Steel": 40_000, "Plastic": 4_000, "Microchip": 300, "energy": 25_000},
		"production": {"minerals": 80_000.0}},   # 10× the basic mine

	# Factory — full production lines + automated tooling.  About twice a Workshop's capacity
	# per tonne, which is what its chips buy; the mainstay of an industrialised world's
	# Manufacturing Capacity.
	{"name": "Factory",
		"category": "industry",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 40_000, "Concrete": 30_000, "Microchip": 2_000, "energy": 60_000},
		"production": {},
		"mc_capacity": 160_000.0},

	# Data Center — GPU server racks + liquid cooling.  20 c/s.
	# Dominated by microchips; steel racks, copper interconnect, plastic housings.
	{"name": "Data Center",
		"category": "science",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Microchip": 3_000, "Steel": 3_000, "Cu": 2_000, "Plastic": 1_000, "energy": 50_000},
		"production": {"compute": 2.5e24}},

	# Colony Dome — titanium pressure hull + life support + ISRU systems.
	# Orbital Habitat — a spun cylinder holding its own air, gravity and farmland.  It needs
	# nothing from the body it circles, which is exactly the point: it can be built anywhere,
	# and it is the only habitation that works in solar orbit where there is no ground at all.
	{"name": "Orbital Habitat",
		"category": "habitation",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Steel": 900_000, "Al": 600_000, "Glass": 200_000, "Plastic": 120_000,
			"Superconductor": 40_000, "energy": 700_000},
		"production": {},
		"habitat": 2.0e8,
		"farm_capacity": 400.0,
		"consumption": {"energy": 3.0e8}},

	# Colony Dome — pressurised habitation on the surface, with room to spread that an orbital
	# cylinder does not have.  On any world but Earth this is the ONLY thing anyone can live in:
	# nothing off Earth has a biosphere, so a colony's population is exactly what has been built
	# for it and not one person more (see Game._artificial_capacity).
	{"name": "Colony Dome",
		"category": "habitation",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Ti": 18_000, "Glass": 15_000, "Steel": 12_000, "energy": 80_000},
		"production": {},
		"habitat": 5.0e7,
		"consumption": {"energy": 4.0e8}},

	# Bunker — a continent-spanning network of deep hardened shelters, stocked and sealed.
	# "shelter" is how many people ride out a catastrophe inside: when a nuclear exchange or an
	# asteroid strike would otherwise kill a share of the population, that many are guaranteed
	# to walk back out.  Bunkers are built to outlast the surface, so — alone among structures —
	# they survive the event that levels everything else standing on the world.
	# Sized at civil-defence scale to match the rest of the catalogue (a "Coal Plant" is a
	# 132 GW regional fleet, not one station), and priced to match: sheltering a nation is the
	# work of decades.  Higher levels shelter 3.5× as many, as with any other output.
	{"name": "Bunker",
		"category": "habitation",
		"allowed_types": ["rocky"],
		"cost": {"Concrete": 2_000_000, "Steel": 1_000_000, "energy": 200_000},
		"production": {},
		"shelter": 2.0e8},

	# ── Tier 3 ────────────────────────────────────────────────────────────────
	# Fusion Reactor — superconducting tokamak farm + ceramic blanket.  1.5 TW —
	# the endgame power source: the cheapest per watt to build (1.6 W/g), no weapons risk and
	# no CO₂, and it runs whatever the Sun is doing.  What it costs is helium-3.
	{"name": "Fusion Reactor",
		"category": "power",
		"allowed_types": ["rocky", "belt"],
		"cost": {"Steel": 575_000, "Ceramic": 162_500, "Superconductor": 12_500, "energy": 200_000},
		"production": {"energy": 1.5e12},   # 1.5 TW fleet -> 1.5 GW plant
		# D-He3 releases ~3.4e11 J per gram; at ~40 % conversion a 1.5 GW plant burns
		# 1.1e-2 g/s = ~950 g/day.  Fusion is astonishingly fuel-light -- but the fuel only
		# exists in lunar regolith and gas-giant envelopes, so it still has to be gone and got.
		"consumption": {"He3": 950.0}},

	# Automated Factory — lights-out robotic plant.  ~8× a Factory; the densest source
	# of Manufacturing Capacity, and where the automation research lane really pays off
	# (it lifts the labour ceiling that otherwise caps how much industry a population runs).
	{"name": "Automated Factory",
		"category": "industry",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 200_000, "Microchip": 30_000, "Plastic": 10_000, "energy": 300_000},
		"production": {},
		"mc_capacity": 600_000.0},

	# Orbital Construction Station — a shipyard rather than a factory: docks, gantries, robotic
	# arms and a foundry, flying free.  It is the only source of Manufacturing Capacity that does
	# not need ground under it, which is what makes stellar-scale work practical.
	#
	# Solar orbit has BASE_MC and nothing else (see Game._planet_mc_capacity): the bill of
	# materials on a Star Lifter or a swarm-class radiator is enormous, and ground-based industry
	# cannot be trucked to the Sun.  Without a station, raising one there takes geological time.
	# The first station cannot be built where there is no industry either, so it is flown out
	# prefabricated — see the delivery missions in missions.gd.
	{"name": "Orbital Construction Station",
		"category": "industry",
		"allowed_types": ["star", "rocky", "gas_giant", "belt"],
		"cost": {"Steel": 260_000, "Al": 90_000, "Microchip": 40_000,
			"Superconductor": 15_000, "energy": 420_000},
		"production": {},
		"mc_capacity": 2_000_000.0},

	# Orbital Laser — a star-scale directed-energy weapon ringing the world it's built on.
	# It can discharge the whole energy reserve in a single shot; firing it at another
	# planet devastates the target — but channelling that much power through the array
	# back-stresses the home star, ageing Sol toward its death (see Game.fire_orbital_laser).
	{"name": "Orbital Laser",
		"category": "defense",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Superconductor": 200_000, "Steel": 300_000, "Microchip": 50_000, "energy": 500_000},
		"production": {}},

	# Orbital Compute Core — server modules in orbit, radiating their heat to space.  It
	# replaced the AI Research Hub, a warehouse cluster on the ground that computed less per
	# tonne than the Data Center a tier before it.  The core is four times the hub: the densest
	# computing there is sits where cooling is free and there is room to grow.
	# Aluminium frame rather than steel, because it has to fly; ceramic on the radiators.
	{"name": "Orbital Compute Core",
		"category": "science",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Microchip": 20_000, "Al": 12_000, "Cu": 10_000, "Ceramic": 5_000, "energy": 250_000},
		"production": {"compute": 4.0e25}},

	# Thermal Radiator — a field of high-emissivity panels that dumps the civilisation's
	# waste heat to space.  "radiator_capacity" (W) adds to how much power the grid can draw
	# before it runs radiating-limited and its output is curtailed — essential once a Dyson
	# swarm's tens of terawatts arrive.  Steel structure, ceramic-coated emitter surface.
	#
	# A field stands on GROUND, so only a rocky world has anywhere to put one: a gas giant has no
	# surface, the Sun has nothing to stand on, and the belt is rubble.  Radiating there is the
	# Orbital Radiator Array's job.  Copies an older save built on those keep standing and keep
	# working, and Planet.INFRA_LANES still flies them, because a save is not rewritten.
	{"name": "Thermal Radiator",
		"category": "support",
		"allowed_types": ["rocky"],
		"cost": {"Steel": 1_200_000, "Ceramic": 400_000, "Cu": 100_000, "energy": 200_000},
		"production": {},
		"radiator_capacity": 4.0e12},   # +4 TW of heat-shedding capacity

	# ── Agriculture ──────────────────────────────────────────────────
	# Two buildings, not seven.  A Farm is arable capacity and a Ranch is pens and pasture;
	# WHAT they grow is a recipe chosen in the Production panel, exactly like a smelter.  That
	# is what agriculture actually is — the same field grows wheat or rice depending on what
	# was sown, and the same pens hold cattle or hogs.
	#
	# "farm_capacity" / "ranch_capacity" are work-units per day, the agricultural twins of
	# mc_capacity: recipes in the "agriculture" and "livestock" categories draw on them
	# instead of on factory floor space (see Game._process_production).

	# Farm — open ground under an open sky.  Cheap, enormous, and only possible on a world
	# that already has weather; on anything else the crop freezes, boils or suffocates.
	{"name": "Farm",
		"category": "agriculture",
		"allowed_types": ["rocky"],
		"cost": {"Steel": 3_000, "Concrete": 2_500, "energy": 2_000},
		"production": {},
		"farm_capacity": 1_800.0},

	# Ranch — pens, pasture, water and handling.  Which animal stands in it is a recipe.
	{"name": "Ranch",
		"category": "agriculture",
		"allowed_types": ["rocky"],
		"cost": {"Steel": 3_500, "Concrete": 2_000, "energy": 1_800},
		"production": {},
		"ranch_capacity": 1_800.0},

	# Hydroponics Bay — sealed racks under lamps.  Arable capacity where there is no soil and
	# no sky, which is what makes a colony possible at all; it buys that with power and with
	# water it cannot get from weather.  A fraction of open ground's capacity per building.
	{"name": "Hydroponics Bay",
		"category": "agriculture",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 12_000, "Glass": 5_000, "Plastic": 4_000, "Microchip": 500, "energy": 15_000},
		"production": {},
		"farm_capacity": 600.0,
		"consumption": {"energy": 2.0e8}},

	# Climate-Controlled Farm — a sealed, pressurised, temperature-regulated field under glass.
	# Where a Hydroponics Bay grows racks, this grows ground: it holds a whole artificial
	# climate steady against whatever is outside, and so returns nearly open-field capacity on
	# a world that has no business supporting a field.
	#
	# Aerogel is what makes the envelope possible at all — the only insulator light enough to
	# roof a field with and still hold a Martian night out.
	{"name": "Climate-Controlled Farm",
		"category": "agriculture",
		"allowed_types": ["rocky", "gas_giant", "belt"],
		"cost": {"Steel": 20_000, "Glass": 12_000, "Aerogel": 6_000, "Microchip": 1_500,
			"Superconductor": 800, "energy": 40_000},
		"production": {},
		"farm_capacity": 1_500.0,
		"ranch_capacity": 400.0,
		"consumption": {"energy": 5.0e8, "CO2": 8.0e7, "NH3": 2.0e7}},


	# ── Power transmission ────────────────────────────────────────────────────
	# Energy made where nobody lives has to be moved.  A Dyson swarm hangs inside Mercury's
	# orbit and a colony's reactors sit on another world entirely, so their output reaches the
	# grid only as a beam -- and a beam needs an aperture at both ends.  "beam_send" (W) is how
	# much power a structure can put into the network; "beam_recv" (W) is how much can be caught
	# and rectified.  Transmitted power is capped by whichever side is narrower, so the two have
	# to be built out together (see Game._link_capacity).

	# Ground Rectenna -- a rectifying antenna farm, kilometres of dipole mesh over farmland.
	# The NASA reference design lands ~5 GW per site.  Air and weather eat part of the beam;
	# that loss is already reflected in the figure below, which is DELIVERED power.
	{"name": "Ground Rectenna",
		"category": "support",
		"allowed_types": ["rocky"],
		"cost": {"Steel": 800_000, "Cu": 600_000, "Plastic": 200_000, "Microchip": 50_000, "energy": 300_000},
		"production": {},
		"beam_recv": 5.0e12},

	# Microwave Uplink -- the other end of the same technology: a phased array that puts a
	# world's surplus generation into the network.  Metamaterial lensing is what lets an
	# aperture this size hold a beam together across astronomical distances.
	{"name": "Microwave Uplink",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Steel": 600_000, "Cu": 800_000, "Metamaterial": 40_000, "Microchip": 150_000, "energy": 500_000},
		"production": {},
		"beam_send": 5.0e12},

	# Orbital Rectenna -- the same collector in free fall, where there is no atmosphere to
	# scatter the beam and no structural limit on aperture.  Four times a ground station's
	# throughput, at the price of putting it up there.
	{"name": "Orbital Rectenna",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Al": 500_000, "Cu": 400_000, "Ceramic": 300_000, "Microchip": 200_000, "energy": 800_000},
		"production": {},
		"beam_recv": 2.0e13},

	# Power Relay Satellite -- a mirror-and-array platform that catches the swarm's output and
	# throws it inward.  Superconducting busbars carry the current between aperture and emitter
	# without dissipating it as the waste heat that limits every terrestrial design.
	{"name": "Power Relay Satellite",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Al": 600_000, "Superconductor": 250_000, "Metamaterial": 60_000, "Microchip": 200_000, "energy": 1_000_000},
		"production": {},
		"beam_send": 2.5e13},

	# ── Orbital-scale infrastructure ──────────────────────────────────
	# The rung between a planet and a star.  A mature fusion grid runs ~1e15 W, which needs
	# 250 000 Thermal Radiators to shed and has no receiver to match at all — while the swarm-
	# class links below start at 2e21 and are absurd until a swarm actually exists.  These two
	# fill the gap between the gigawatt hardware above and the swarm, which the player would
	# otherwise cross a few gigawatts at a time.

	# Orbital Radiator Array — free-flying panels in high orbit, shedding waste heat where there
	# is no atmosphere to carry it and no night to wait for.  Thermodynamics, not collection, is
	# what caps a Dyson economy: every joule used has to leave again as heat or the grid cooks.
	#
	# The ONE orbital radiator, from a fusion grid to a finished swarm.  There used to be a second,
	# the Radiator Swarm at 2e21 W, and between the Array's top tier (4.9e15) and it lay a gap of
	# four hundred thousand times that nothing filled: a link throttled anywhere in it had either
	# a hundred thousand Arrays to build or one swarm-class structure sized for something else.
	# Now the Array climbs its own ladder — five levels, each shedding a HUNDRED times the one
	# below for the usual three times the bill (see "level_output_mult" at the top):
	#     I    4e14 W   fusion grid              Stellar Power
	#     II   4e16                              precision_manufacturing (shared)
	#     III  4e18     a link of Grids          autonomous_factories (shared)
	#     IV   4e20     the first swarm panels   Megastructure Materials, with the swarm-scale links
	#     V    4e22     a finished ring, ~24     Megastructure Fabrication
	# A full ring (~9.5e23 W) takes about two dozen at level V, where it took 39 Radiator Swarm
	# IIIs; a single 2e21 panel about five at level IV, where it took one Radiator Swarm.  A save
	# that built Radiator Swarms loads them as level V (BuildingData.RENAMES), which sheds at least
	# what each of them did.
	{"name": "Orbital Radiator Array",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Steel": 900_000, "Ceramic": 400_000, "Graphene": 120_000,
			"Superconductor": 60_000, "energy": 900_000},
		"production": {},
		"radiator_capacity": 4.0e14,
		"levels": 5,
		"level_output_mult": 100.0,
		"tier_research": ["", "precision_manufacturing", "autonomous_factories",
			"megastructure_materials", "megastructure_fabrication"]},

	# Orbital Power Grid — a receiving and relaying constellation around one world, the step
	# between a rectenna farm and an aperture that can catch a fraction of a star.
	{"name": "Orbital Power Grid",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Al": 800_000, "Superconductor": 500_000, "Metamaterial": 90_000,
			"Microchip": 300_000, "energy": 1_200_000},
		"production": {},
		"beam_recv": 2.0e15,
		"beam_send": 2.0e15},


	# ── Stellar-scale infrastructure ──────────────────────────────────
	# A finished swarm delivers ~9.5e23 W.  Nothing built a gigawatt at a time can catch, move
	# or hold that: it would take 2e14 Ground Rectennas, which is not a build order but a wall.
	# These are the swarm's counterparts — structures of the same class as the collectors
	# themselves, sized so a complete ring needs a few hundred of each rather than a few hundred
	# trillion.  They are the reason a Dyson swarm is a PROJECT and not a button.  (Shedding its
	# heat is the Orbital Radiator Array's top levels, above.)
	#
	# They are built from the exotic materials the late tree unlocks; that is what those recipes
	# were always for.

	# Stellar Rectenna Grid — receiving aperture at planetary-orbit scale.  A ground station
	# measured in kilometres cannot land a fraction of a percent of a star.
	{"name": "Stellar Rectenna Grid",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Metamaterial": 10_000_000, "Superconductor": 9_000_000,
			"CarbonNanotube": 6_000_000, "Al": 18_000_000, "energy": 50_000_000},
		"production": {},
		"beam_recv": 2.0e21},

	# Swarm Relay Network — the transmitting half: phased apertures strung between the
	# collectors and everywhere the power is actually spent.
	{"name": "Swarm Relay Network",
		"category": "support",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Metamaterial": 12_000_000, "Superconductor": 11_000_000,
			"QuantumProcessor": 900_000, "Al": 15_000_000, "energy": 60_000_000},
		"production": {},
		"beam_send": 2.5e21},

	# Star Lifter — magnetic nozzles standing off the photosphere, driving a controlled wind off
	# the Sun and catching what comes away.  The only structure in the game that changes the star
	# rather than living off it: every kilogram it removes dims Sol slightly and, far more to the
	# point, lengthens its life (see star_model.gd and SolarSystem's star section).
	#
	# It is a pure consumer, and an enormous one: "star_lift_power" is what a single lifter draws
	# from the civilisation's reserve, and the mass that comes back is fixed by the binding energy
	# of the material removed.  One lifter at full power takes roughly 3e17 kg a year off the Sun
	# — about a hundred-millionth of a percent of it.  This is deep-time work, and it is meant to
	# be: a serious campaign means hundreds of them and a swarm to feed them.
	# Planetary Disassembler — mass drivers and orbital catchers that lift a world into orbit a
	# layer at a time.  The sibling of the Star Lifter and the cheap half of the pair: a planet
	# costs four to five orders of magnitude less per kilogram than its star does, because the
	# well is that much shallower.
	#
	# The rate is what matters.  Binding energy is a real bill but a small one at this scale —
	# Mercury's whole binding energy is days of a finished swarm — so what decides how long a
	# planet takes is how much machinery is standing on it.  One of these moves 1e18 g/day,
	# which is Mercury in about 900 000 years; a tier-V battery of them is a project measured in
	# centuries.  See disassembly.gd for the arithmetic.
	{"name": "Planetary Disassembler",
		"category": "industry",
		"allowed_types": ["rocky", "gas_giant"],
		"cost": {"Metamaterial": 9_000_000, "SelfHealingComposite": 11_000_000,
			"CarbonNanotube": 8_000_000, "Ti": 24_000_000, "Superconductor": 6_000_000,
			"energy": 40_000_000},
		"production": {},
		"disassembly_rate": 1.0e18},

	{"name": "Star Lifter",
		"category": "support",
		"allowed_types": ["star"],
		"cost": {"Metamaterial": 14_000_000, "Superconductor": 16_000_000,
			"SelfHealingComposite": 9_000_000, "CarbonNanotube": 7_000_000,
			"Ti": 20_000_000, "energy": 80_000_000},
		"production": {},
		"star_lift_power": 1.0e22},

	# Sunshade Constellation — light sails flown sunward of the inner worlds, held against
	# gravity by the pressure of the light they intercept.  They change nothing about the star:
	# they stand between it and the planets, so what they block never arrives.
	#
	# Two consequences, and the player owns both.  A warmed Earth cools, because shading offsets
	# greenhouse forcing directly.  And every solar collector on a shaded world makes less, which
	# is the price.  Overshoot and the ceiling falls again on the other side — an iced world is
	# as hostile as a cooked one.
	# A swarm collector array assembled in solar orbit instead of lofted from a launch pad.
	# One of these is exactly one Solar Satellite's worth — SWARM_COLLECTORS_PER_PANEL
	# collectors station-kept as a unit — and it takes the same slot in the same lane, so the
	# two routes to a swarm are interchangeable and share one cap (Game._swarm_max()).
	#
	# `production` is deliberately EMPTY.  The power a collector beams back is computed by
	# Game._swarm_power(), which prices each lane by its own 1/r² flux and scales the lot with
	# the Sun's current luminosity; an "energy" entry here would be that power counted a second
	# time, at a flat rate, with no lane and no star behind it.  The marker below is what tells
	# the swarm this building is one of its panels.
	#
	# Its tiers are bigger arrays, not more of them: a tier is still one panel, LEVEL_OUTPUT_MULT
	# times the area of the one below (DysonSwarm.level_area), and collects that much more, as any
	# other structure's tier yields.  The top tier is as wide as its slot on the ring, so the swarm
	# closes as it is levelled up.  The tiers used to cost three and nine times as much and collect
	# exactly what level I did.
	#
	# Filed under POWER, with every other generator, though nothing in `production` says so.  It
	# sat in Support beside the Sunshade, which is where a player looking for the swarm's panels
	# among the things that make energy never thought to look.  The category also sets the upkeep
	# rate (Game.UPKEEP_CATEGORY_MULT), so this pays a power station's parasitic load rather than
	# a support structure's: about 1.75 MW an array instead of 1.05 MW, beside some 10^21 W beamed
	# back.  (Upkeep is on the bill of materials AFTER the UNITS scaling above, not as authored.)
	{"name": "Swarm Collector Array",
		"category": "power",
		"allowed_types": ["star"],
		"cost": {"SolarPanel": 8_000_000, "Al": 2_400_000, "Microchip": 200_000,
			"Metamaterial": 1_500_000, "energy": 30_000_000},
		"production": {},
		"swarm_panels": 1},
	{"name": "Sunshade Constellation",
		"category": "support",
		"allowed_types": ["star"],
		"cost": {"Metamaterial": 6_000_000, "Aerogel": 9_000_000, "Graphene": 7_000_000,
			"Al": 12_000_000, "energy": 25_000_000},
		"production": {},
		"shade_fraction": 2.0e-5},

	# Shkadov Mirror — a statite sail flown to one side of the Sun, reflecting its light back and
	# letting the star feel the recoil.  The only structure in the game that moves the solar
	# system itself.
	#
	# It burns nothing: the engine is the star, and the mirror only has to stand.  What it costs
	# is time — the thrust is a fraction of L/c against two thousand billion billion billion
	# kilograms, so the star answers in millimetres per second per century and the payoff is a
	# civilisation-long project measured in light-years.
	#
	# ONE OF IT ("max_count": 1).  A Shkadov thruster is a single arc standing over one side of
	# the photosphere, not a fleet of panels, so levelling it up is the only way to make it push
	# harder — and what levelling it up buys is literally a bigger mirror: Planet.mirror_cap_mesh
	# builds the spherical cap that covers exactly this share of the star's sky.
	#
	# "mirror_coverage" is the share of the star's sky the sail subtends, which is the whole of
	# its physics: StarModel.shkadov_thrust_n turns it straight into newtons.  The three tiers
	# come out at 0.5 %, 1.75 % and 6.125 % of the sky — the top of that is about what a
	# determined build-out of the old thousand-segment fleet reached, now reached by one
	# structure in three steps instead of by grinding.
	#
	# The bill of materials is the sail's own mass, not a figure picked to feel expensive: 0.5 %
	# of the sky at the photosphere is 3.0e16 m², and a statite has to hover on the light it
	# reflects, which puts it near 1e-4 kg/m² — so about 3e9 tonnes.  The costs below come to
	# 5e9 tonnes once Units.MASS_SCALE is applied, which is the same number to within a factor
	# of two.  They are a hundred times the old per-segment cost because one mirror now does
	# what a hundred segments did, so the price of a given thrust is unchanged.
	{"name": "Shkadov Mirror",
		"category": "support",
		"allowed_types": ["star"],
		"max_count": 1,
		"cost": {"Metamaterial": 900_000_000, "Aerogel": 1_400_000_000,
			"Graphene": 1_100_000_000, "SelfHealingComposite": 600_000_000,
			"energy": 4_000_000_000},
		"production": {},
		"mirror_coverage": 5.0e-3},

	# Core Mixing Array — the surgical end of stellar engineering.  Where a lifter throws mass
	# away, this stirs the star: circulation driven from outside, carrying unburnt hydrogen from
	# the envelope down to a core that would never otherwise meet it.  The star's clock runs
	# backwards while it works, and nothing else about Sol changes.
	{"name": "Core Mixing Array",
		"category": "support",
		"allowed_types": ["star"],
		"cost": {"Metamaterial": 18_000_000, "Superconductor": 20_000_000,
			"QuantumProcessor": 2_000_000, "SelfHealingComposite": 12_000_000,
			"Ti": 25_000_000, "energy": 120_000_000},
		"production": {},
		"husbandry_power": 1.0e22},

	# Orbital Ring Store — a superconducting loop the diameter of a planet's orbit, holding
	# current indefinitely.  A swarm's output is only useful if it can be banked between the
	# moments a civilisation needs all of it at once.
	{"name": "Orbital Ring Store",
		"category": "storage",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Superconductor": 15_000_000, "SelfHealingComposite": 7_000_000,
			"CarbonNanotube": 5_000_000, "Steel": 25_000_000, "energy": 45_000_000},
		"production": {},
		"storage": {"energy": 5.0e17}},


	# ── Megastructure infrastructure ──────────────────────────────────────────
	# Space Elevator — a tether from the surface to beyond geostationary altitude.
	# The tether is a carbon-nanotube composite; superconducting climbers; steel anchor.
	{"name": "Space Elevator",
		"levels": 1,
		"category": "support",
		"allowed_types": ["rocky"],
		"cost": {"CarbonComposite": 40_000_000, "Steel": 15_000_000, "Superconductor": 1_000_000, "energy": 30_000_000},
		"production": {"energy": 2.0e10},   # 20 GW (a side benefit; its real value is launch discounts)
		# Multipliers applied to launches originating from a body that has one.
		"launch_cost_mult":     0.35,   # −65% mineral & energy cost to orbit
		"launch_duration_mult": 0.80},  # −20% transit/insertion time

	# ── Storage ───────────────────────────────────────────────────────────────
	# Orbital Vault — sealed aluminium vault domes; 10× the Matter Depot (matter only).
	{"name": "Orbital Vault",
		"category": "storage",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Steel": 100_000, "Al": 50_000, "energy": 100_000},
		"production": {},
		"storage": {"minerals": 10_000_000.0}},

	# Orbital Battery — orbital battery farm (energy only).  Four times a Flywheel Array per
	# tonne and two thirds of the Superconducting Storage Ring: the step between the two.
	{"name": "Orbital Battery",
		"category": "storage",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Steel": 80_000, "Al": 40_000, "Battery": 30_000, "energy": 100_000},
		"production": {},
		"storage": {"energy": 50_000_000.0}},

	# Superconducting Storage Ring (SMES) — current circulating forever in a chilled
	# superconducting loop.  The densest energy store: 25× a Battery Bank, but gated by
	# superconducting research and built from costly superconductor.
	{"name": "Superconducting Storage Ring",
		"category": "storage",
		"allowed_types": ["rocky", "gas_giant", "star", "belt"],
		"cost": {"Superconductor": 40_000, "Steel": 60_000, "energy": 150_000},
		"production": {},
		"storage": {"energy": 50_000_000.0}},
]
