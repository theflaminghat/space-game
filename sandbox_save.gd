class_name SandboxSave

## Generates a "sandbox" save: everything researched, massive stockpiles of every
## material and energy, and every world colonised in 1945.  Built through the same
## save schema Game.save_game writes (see Game.load_game), so loading it is identical
## to loading any normal save — no special-case code anywhere else.
##
## The node list comes from ResearchTreeData.build() (the authoritative source) rather
## than the live ResearchTree, so this works even from the start menu before any game
## has populated the tree.

const SAVE_PATH: String = "user://saves/sandbox_1945.json"
const SLOT_NAME: String = "sandbox_1945"

## Every world colonised at game start.  Earth is home (not in colonized_planets) but
## still gets a 1945 lineage epoch like the rest.
const WORLDS: Array = [
	"earth", "mercury", "venus", "mars", "asteroid_belt", "jupiter", "saturn", "uranus", "neptune",
	"kuiper_belt",
]

## Per-planet stock of every compound (uncapped).  Raised from 1e12 once the swarm became a
## stellar-scale project: one collector array alone costs 1e13 g of SolarSatellite, so the old
## "huge" figure could not buy a single piece of the thing this save exists to test.
const HUGE_MATTER:   float = 1.0e18
const HUGE_SCIENCE:  float = 1.0e15   # science is uncapped
const HUGE_ENERGY:   float = 5.0e9    # kept under the storage cap the loadout provides
const HUGE_MINERALS: float = 1.0e9    # ditto

## Buildings placed on every world.  The storage counts are sized so the energy/mineral
## caps comfortably exceed HUGE_ENERGY/HUGE_MINERALS (else the load clamp would shave
## them back); the rest give big production + manufacturing capacity to play with.
## (allowed_types isn't enforced on load, so the same loadout works on gas giants too.)
const PLANET_LOADOUT: Dictionary = {
	"Superconducting Storage Ring": 100,   # 100 × 5e7 = 5e9 energy cap per world
	"Orbital Vault":                100,   # 100 × 1e7 = 1e9 matter cap per world
	# 40 of these asked for ~350 billion workers even fully automated, pinning STAFFING at 6 %
	# for the whole save.  That was survivable when low staffing only slowed manufacturing; now
	# that food runs on the same workforce it starved every world.  Eight is what this
	# population can actually run.
	"Automated Factory":              8,   # manufacturing capacity
	# Power.  20 of these ran the industry fine but could not light a tenth of the food: a world
	# of ten billion spends ~1e12 units/day growing what it eats, which dwarfs everything else
	# on this list put together.
	"Fusion Reactor":             1_900,   # power
	"Automated Mine":                40,   # raw extraction
	"Orbital Compute Core":          10,   # compute / science
	"Colony Dome":                    1,
	"Space Elevator":                 1,
	"Biomass Burner":                 1,   # min_count soft-lock guard
}

## Solar orbit, fully built out.
##
## The Sun is a build SITE in this game, not a world, and the sandbox exists to test what can be
## done from it — so it starts with the site finished rather than empty.  Every structure whose
## allowed_types includes "star" is placed, each tier of it included, because each tier is its
## own entry in the build list.
##
## PER_LANE is what fills one orbital lane: planet.gd draws at most INFRA_MAX_PER_LANE (64) of a
## type, so this is the count at which a lane looks full and stops gaining anything visually.
##
## The stellar-engineering levers are deliberately NOT given a full lane.  Unlike a rectenna or a
## radiator, each of them acts on the star itself the moment the save is loaded: sunshades dim the
## Earth, lifters burn the reserve and strip the Sun, the mirror pushes the whole system off its
## mark.  A sandbox that starts with those maxed has already made the player's decisions for them,
## so they get a working installation to scale up or tear down instead.
##
## The Shkadov Mirror is not in the list because it does not need to be: there can only be one of
## it ("max_count"), and _sun_loadout gives a capped structure exactly its one.
const SUN_PER_LANE: int = 64
const SUN_STELLAR_ENGINEERING: int = 4
const STELLAR_LEVERS: Array = [
	"Star Lifter", "Sunshade Constellation", "Core Mixing Array",
]

## Collectors in the Dyson swarm: its rings times the slots on each, read from DysonSwarm as
## Game._swarm_max() is.  tests/verify_sandbox.gd still checks the two agree.
const SWARM_COLLECTORS: int = DysonSwarm.PLANES * DysonSwarm.PER_PLANE

## Write the sandbox save to disk (creating user://saves/ if needed).
static func write(path: String = SAVE_PATH) -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("SandboxSave: could not open %s for writing" % path)
		return
	file.store_string(JSON.stringify(build(), "\t"))
	file.close()

## Build the full save dictionary (same schema as Game.save_game).
static func build() -> Dictionary:
	return {
		"research":           _research_state(),
		"year":               1945,
		# A fresh start, so the real stars in Sol's cell, as a new game has them.
		"home_sky":           "real",
		# And the clusters packed as a new game packs them.  Without the key the load took the file
		# for one written before they shrank, and the sandbox started in the old, sparser galaxy.
		"cluster_count":      StarMapPanel.CLUSTER_COUNT,
		"month":              0,
		"day":                0,
		"population":         EARTH_POP,
		"world_pop":          _world_pop(),
		"people_ever_lived":  8.5e10,
		"production_jobs":    _food_jobs(),
		"automation_rules":   [],
		"planet_buildings":   _buildings(),
		"resources":          _global_resources(),
		"active_launches":    [],
		"next_launch_id":     1,
		# Nothing launched: the loadout builds the whole swarm as arrays (see _swarm_loadout), so
		# what is left here is zero.  Still written as the remainder so the file stays exactly
		# full if the loadout ever stops covering the cap on its own.
		"solar_satellites_deployed": maxi(0, SWARM_COLLECTORS - _built_swarm_panels()),
		"colonized_planets":  _colonized_planets(),
		"colonized_year":     _per_world_int(1945),
		"split_thresholds":   _per_world_int(750_000),
		"colony_parent":      _colony_parents(),
		"variant_parent":     {},
		"policies":           PoliticsData.default_state(),
		"stats_history":      {},
		"compound_inventory": _inventory(),
		"atmospheric_co2":    {},
		"next_impact_year":   1995,
		"next_pandemic_year": 1995,
		"next_nuclear_year":  1995,
		"arms_strain":        0.0,
	}

# ── Section builders ──────────────────────────────────────────────────────────

## Every research node UNLOCKED + complete, with the huge resource pools folded in
## (Game.load_game then overrides resources from the top-level "resources" entry).
static func _research_state() -> Dictionary:
	var node_states: Dictionary = {}
	for n: ResearchNode in ResearchTreeData.build():
		node_states[n.id] = {"state": ResearchNode.State.UNLOCKED, "progress": 1.0}
	return {
		"nodes":           node_states,
		"resources":       _global_resources(),
		"active_research": "",
		"research_queue":  [],
	}

static func _global_resources() -> Dictionary:
	return {"science": HUGE_SCIENCE, "energy": HUGE_ENERGY, "minerals": HUGE_MINERALS}

## { world → [building names…] } with the full loadout on every world.
## The roster is saved as COUNTS, matching Game._buildings_to_counts() -- the loadout is already
## a name->count map, so there is no reason to expand it into thousands of repeated strings just
## to have the loader tally them straight back up.
## Population per world.  Earth sits at its carrying capacity; the colonies stay small, because
## feeding people under lamps costs ~12 GW per million (see the Algae Culture recipe) and no
## amount of sandbox generosity changes that arithmetic.
const EARTH_POP:  float = 1.0e10
const COLONY_POP: float = 1.0e6

static func _buildings() -> Dictionary:
	var out: Dictionary = {"sun": _sun_loadout()}
	for w: String in WORLDS:
		var r: Dictionary = PLANET_LOADOUT.duplicate()
		# Agriculture is sized per world rather than issued uniformly: a world of ten billion
		# needs an Earth's worth of ground, and one of a million needs a few sealed bays.
		if w == "earth":
			r["Farm"] = 12_500
			r["Ranch"] = 1_300
		else:
			r["Hydroponics Bay"] = 20
		# The belts get only what can stand there (no Space Elevator, no Biomass Burner): unlike the
		# planets' loadout, the build panel hides everything else on them, so it could never be
		# managed or demolished.
		if w == AsteroidBelt.BODY_NAME or w == KuiperBelt.BODY_ID:
			for bname: String in r.keys():
				if not _allowed_in_belt(bname):
					r.erase(bname)
		out[w] = r
	return out

## Everything that can stand in solar orbit, at the counts described on SUN_PER_LANE.
static func _sun_loadout() -> Dictionary:
	var out: Dictionary = {}
	for b: Dictionary in BuildingData.all():
		if not (b.get("allowed_types", []) as Array).has("star"):
			continue
		if not bool(b.get("buildable", true)):
			continue                 # a retired tier: nobody can build it, so no lane shows it
		var nm: String = str(b["name"])
		# A structure there can only be one of gets exactly its one, on the BASE tier.  The cap
		# counts every tier together (buildings.gd "max_count"), so giving each tier its one
		# would write a save holding three mirrors against a cap of one — and the base tier
		# rather than the top one for the same reason the levers get four and not a full lane: a
		# sandbox that starts with the thruster at full size has already chosen where the solar
		# system is going.
		var cap: int = int(b.get("max_count", 0))
		if cap > 0:
			if int(b.get("level", 1)) == 1:
				out[nm] = cap
			continue
		if int(b.get("swarm_panels", 0)) > 0:
			continue                 # the swarm is sized separately, below
		out[nm] = SUN_STELLAR_ENGINEERING if _is_stellar_lever(nm) else SUN_PER_LANE
	out.merge(_swarm_loadout())
	return out


## The Dyson swarm, all of it BUILT: every tier of the collector array present, and the base tier
## filling whatever the upper ones leave of the cap.
##
## It used to be launched.  The sandbox set the deployed-satellite count to the whole cap and stood
## a lane of each array tier on top; then, once that was trimmed to fit, it was still mostly
## launched panels with a few hundred arrays in the outer lanes.  A launched panel has no row in
## the build panel and cannot be demolished, so tearing down every array in the sandbox took out
## only those outer lanes and left the rest of the swarm standing with nothing to remove it by.
static func _swarm_loadout() -> Dictionary:
	var out: Dictionary = {}
	var base_name: String = ""
	var base_per: int = 1
	var taken: int = 0
	for b: Dictionary in BuildingData.all():
		var per: int = int(b.get("swarm_panels", 0))
		if per <= 0 or not (b.get("allowed_types", []) as Array).has("star"):
			continue
		if int(b.get("level", 1)) == 1:
			base_name = str(b["name"])
			base_per = per
		else:
			out[str(b["name"])] = SUN_PER_LANE
			taken += SUN_PER_LANE * per
	if base_name != "":
		out[base_name] = maxi(0, (SWARM_COLLECTORS - taken) / maxi(1, base_per))
	return out


## Swarm panels the Sun's loadout stands up as built arrays, every tier of them.
static func _built_swarm_panels() -> int:
	var per: Dictionary = {}
	for b: Dictionary in BuildingData.all():
		per[str(b["name"])] = int(b.get("swarm_panels", 0))
	var sun: Dictionary = _sun_loadout()
	var n: int = 0
	for nm: String in sun:
		n += int(sun[nm]) * int(per.get(nm, 0))
	return n


## Whether a structure acts on the star itself rather than merely hanging beside it.  Matches on
## the base name so the II and III tiers are recognised too.
static func _is_stellar_lever(bname: String) -> bool:
	for lever: String in STELLAR_LEVERS:
		if bname.begins_with(lever):
			return true
	return false


static func _allowed_in_belt(bname: String) -> bool:
	for b: Dictionary in BuildingData.BUILDINGS:
		if str(b["name"]) == bname:
			return (b.get("allowed_types", []) as Array).has("belt")
	return false

## Every world runs a food slate sized to feed it with room to spare.  Earth grows the full
## diet on open ground; everywhere else runs algae under lamps, which is what a world with no
## sky can actually do.
static func _world_pop() -> Dictionary:
	var out: Dictionary = {}
	for w: String in WORLDS:
		out[w] = EARTH_POP if w == "earth" else COLONY_POP
	return out

static func _food_jobs() -> Array:
	var jobs: Array = []
	var id: int = 1
	for w: String in WORLDS:
		var pop: float = EARTH_POP if w == "earth" else COLONY_POP
		var need: float = pop * 2000.0 * 1.35        # 35 % headroom
		if w == "earth":
			for spec: Array in [["Wheat Cultivation", 0.58], ["Rice Cultivation", 0.29],
					["Vegetable Cultivation", 0.19], ["Poultry Farming", 0.016],
					["Aquaculture", 0.013], ["Swine Husbandry", 0.008],
					["Cattle Raising", 0.002]]:
				jobs.append({"id": id, "recipe": str(spec[0]), "planet": w,
					"rate": need * float(spec[1])})
				id += 1
		else:
			jobs.append({"id": id, "recipe": "Algae Culture", "planet": w, "rate": need})
			id += 1
	return jobs

## Massive amounts of every known compound on every world.
static func _inventory() -> Dictionary:
	var compounds: Array = _all_compounds()
	var out: Dictionary = {}
	for w: String in WORLDS:
		var inv: Dictionary = {}
		for c: String in compounds:
			inv[c] = HUGE_MATTER
		out[w] = inv
	return out

## Every compound that can appear: recipe inputs/outputs plus crust/atmosphere ores,
## minus the global pools (energy/science/minerals) which live in "resources".
static func _all_compounds() -> Array:
	var seen: Dictionary = {}
	for r: Dictionary in RecipeData.RECIPES:
		for k: String in (r.get("inputs", {}) as Dictionary):
			seen[k] = true
		for k: String in (r.get("outputs", {}) as Dictionary):
			seen[k] = true
	for pname: String in PlanetData.PLANETS:
		var comp: Dictionary = (PlanetData.PLANETS[pname] as Dictionary).get("composition_g", {})
		for layer: String in comp:
			for c: String in (comp[layer] as Dictionary):
				seen[c] = true
	for skip: String in ["energy", "science", "minerals"]:
		seen.erase(skip)
	return seen.keys()

## Colonised worlds = everything except Earth (home).
static func _colonized_planets() -> Array:
	var out: Array = []
	for w: String in WORLDS:
		if w != "earth":
			out.append(w)
	return out

static func _colony_parents() -> Dictionary:
	var out: Dictionary = {}
	for w: String in WORLDS:
		if w != "earth":
			out[w] = "earth"
	return out

static func _per_world_int(value: int) -> Dictionary:
	var out: Dictionary = {}
	for w: String in WORLDS:
		out[w] = value
	return out
