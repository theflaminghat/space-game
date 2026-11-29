# Tests

Headless regression tests. There is no test framework: each file is a `SceneTree` script that
Godot runs with `--script`, and the harness is Godot itself.

```bash
tests/run.sh              # everything
tests/run.sh polities     # only tests whose name contains "polities"
GODOT=/path/to/godot tests/run.sh
```

A test loads `node_3d.tscn`, pokes `Game` directly, and prints `FAILS: n`. The runner reads that
line; anything else counts as not reporting.

## Writing one

Copy the preamble from any existing test. Four traps, each of which has cost real time:

- **A script error aborts `_run()` before `quit()`**, so the test hangs instead of failing. The
  runner's timeout turns that into a result — a test that "times out" is almost always a typo'd
  method name.
- **`class_name` types are unreachable** from a `--script` runner when the class depends on an
  autoload. Use `load("res://x.gd")`, or reach the node and call through it.
- **The harness runs at thousands of frames a second**, so `await process_frame` 150 times may be
  0.025 s of simulated time — nowhere near a 0.25 s UI throttle. Drive throttled code directly.
- **Godot's `String %` has no `%e` or `%g`.** Use `%f`, `str()`, or `Units.format_si`.

Two more that are specific to this game:

- **Pin the RNG before the scene loads.** `Game._ready` does `galaxy_seed = randi()`, so anything
  touching generated stars, polities or colonies is a coin toss unless the test calls
  `seed(20260927)` first. Several tests were intermittently red for exactly this reason.
- **An event card pauses the game and the tree.** A loop driving the simulation has to clear
  `SolarSystem.paused`, `SolarSystem.ui_paused` and `get_tree().paused` each iteration, or the
  thing being measured quietly stops. And a craft is moved by the satellite node's own
  `_process`, so the tree must really process frames — calling `Game._process()` by hand advances
  the simulation but never the craft.

`tests/fixtures/` holds real save files from earlier in development. They are regression
material: do not regenerate them, or the thing they test is gone.

## What each test covers

| Test | Covers |
|---|---|
| `regression.gd` | The pristine Sun against values captured before stellar engineering existed, plus a sweep of the systems each feature touched |
| `verify_fate.gd` | Fate regimes: giant branch above 0.5 M☉, helium dwarf below it, extinguished below 0.08 |
| `verify_shkadov.gd` | Thrust law, the published Class-A acceleration, aiming, drift milestones, save/load |
| `verify_speed.gd` | The speed ladder and its year-gated unlocks |
| `verify_chunks.gd` | Chunk determinism, the density law, the 6:4 standing:future split, the year filter |
| `verify_sky.gd` | The sky refills as Sol travels, thins with the density law, and empties to the catalogue outside the galaxy |
| `verify_polities.gd` | Races vs polities, name/temperament agreement, the setup's hostile count in polities |
| `verify_expansion.gd` | Alien colonisation extends existing states or splits them, never invents new ones |
| `verify_wars.gd` | Aggressive polities take systems from each other within reach |
| `verify_cluster.gd` | A cluster fills from 0% at the region rate off one probe, and announces once |
| `verify_valid.gd` | Body kinds and the mission target/arrival rules |
| `verify_station.gd` | The Orbital Construction Station, its capacity off-world, and the two carriers |
| `verify_delivery.gd` | A structure carrier charges its bill at the origin and is refused elsewhere |
| `verify_path.gd` | The carrier flies to its lane berth and never through the star |
| `verify_clusters.gd` | Clusters are not stars: alien-populated per the setup rules, no trade or alliance with a volume of space, missiles take random systems, berserkers sterilise a rising share |
| `verify_infra_band.gd` | Every solar-orbit structure sits inside Mercury's perihelion and clear of the Sun, and the orbital planes stay spread |
| `verify_compute_panel.gd` | The compute panel's slider drives the research/forecast split, is locked until the research lands, and the split survives a save |
| `verify_forecast.gd` | Compute buys foresight on a squared-cost curve, and what it predicts is what the simulation then actually does — target, year and severity |
| `verify_orbit_blur.gd` | Above 100× the bodies hide and their orbits draw as blurred rings; slowing down or pausing brings them back; the year alone no longer decides |
| `verify_starmap_panel.gd` | The star map's action panel stays bound 10 px in from the right edge at any map width, and wide content moves its left edge out rather than pushing its right edge off-screen |
| `verify_salvo.gd` | A salvo is one track on the map carrying its count, and lands as one event reporting that count truthfully; separate launches and weapons stay separate, and stacked labels stay legible |
| `verify_timeline_focus.gd` | A "Signature detected" card carries its star, invites a click, and takes the player to that star on the map — landing it on screen, clear of Sol |
| `verify_vn.gd` | Von Neumann probes propagate outward through the stars instead of saturating the bubble Earth's telescopes can resolve |
| `verify_galaxy_map_front.gd` | The rival front shows on the galaxy map's hexes once its signature has reached Sol, in the star map's held and contested colours, with its share in the tile's info row; nothing before it is seen or in a run without one |
| `verify_star_map_regions.gd` | Our own galaxy regions are on the star map, one mark per tile at the galaxy map's share, solid and faint by the front's threshold in the human green, on a layer of their own that does not touch the front's |
| `verify_building_ladders.gd` | Each later building beats the one it follows per gram of its bill: Orbital Compute Core over Data Center, Radio Telescope Array over Observatory, Space Telescope over the array, Battery Bank over Flywheel Array, Orbital Battery over Battery Bank and under the Superconducting Storage Ring, Factory over Workshop, Orbital Construction Station over Automated Factory; the Orbital Habitat is within twenty to one of the Colony Dome; twenty-two cores match ten billion people at about 0.9× |
| `verify_power_balance.gd` | Plants trade build cost against fuel: every fuelled plant is at least twice the Solar Farm's watts per gram to build, nuclear is the dearest of them and fusion the cheapest, and the Biomass Burner is the dearest of all; a Solar Farm collects by the inverse square of its world's distance from the Sun (moons as their planet, Earth unchanged); the Battery Bank is built from sodium-ion cells and opens with the research that makes them |
| `verify_no_dominated_buildings.gd` | No buildable entry loses on every output per gram to another that is open whenever it is (research, and each crafted material's recipe), may stand wherever it can, and is not one of its own tiers; fuelled and power-drawing buildings, the Biomass Burner floor and capped buildings are left out; the five retired tiers are retired |
| `verify_audit_panels.gd` | A launch's bill is checked summed per good, so a hold of its own fuel or Rocket cannot make material; only a Supply Run flies a hold; the launch panel prices the hold's vehicles, keeps a refused manifest and caps adds at what is held; a standing Colony Ship pays its founders' mass; a reloaded carrier aims at its lane; moon flights get craft and names; the build panel's Active slider and retrofit buttons follow the roster and the stock; the trade panel gates on freight; no two research nodes share a spot; mine rates are per day; and the encyclopedia, statistics, settings, console and lineage-name readouts say what is true |
| `verify_retired_tiers.gd` | A tier needs its building's research as well as its level's; tier III of the Mine, Workshop, Research Lab, Observatory and Battery Bank cannot be built or upgraded into while tier II can, is listed only where some stand, still produces where it stands, and is not offered by the automation picker |
| `verify_orbital_compute_core.gd` | The AI Research Hub is gone from the catalogue, unlocks and sandbox; the Orbital Compute Core has four times its compute at every tier and its research node, builds over every kind of body including the star, and has a lane everywhere that shows what is built; a save with hubs loads with cores in the rosters, build queue, switched-on counts and automation rules, keeping on what was on |
| `verify_sandbox.gd` | The generated sandbox save: full Dyson swarm, every star-capable structure present and research-open, and it settles instead of sliding |
| `verify_swarm_cost.gd` | A sandbox slice costs a few new-game slices; the swarm count, the Sun's ratings and other worlds' rebuilds work per kind and do not grow with the Sun's roster; the count is right with the cache clean, dirty, or under a roster changed without telling it |
| `verify_audit_maps.gd` | The star map and its neighbours follow Sol, the run and the clock: the selection is held by name across catalogue and patch rebuilds and a dialog will not fire at a replacement; Game's name index knows newborns at the cap; the home cell survives the home tile's eviction; a same-process load drops the session's sky and `set_sol_frame` puts it where Sol is; the sky, dialog, info box, region and front distances are from Sol now; the track index, territory slice, Alliance tooltip and forecast cards follow what they show; the filter and the render cutoff exempt what they say; the map's Sun and the swarm's lanes follow StarModel; the front's claim is the closed form and spreading keeps pace at fast-mode spans |
| `verify_determinism.gd` | Reloading a save cannot re-roll a catastrophe: the rolls, and the death toll through the real event path, are identical across a differently-played replay |
| `verify_audit_power.gd` | The boosts go on what the link delivers; the grid adds and offers one swarm figure, rebuilds when the Sun's light drifts (re-rating per kind) and counts a shade in the rebuild that counts it; idled arrays beam nothing; the Production tab's pools are keyed by world and filled with no jobs; staffing counts the solar system's people; mines stop in a brownout, take no more than a deposit holds, and keep the Matter pool equal to what lands; lifted hydrogen reaches the Matter pool; a moon's stores are its planet's in the item count, spending and both launch stock maps; the lifting notice, the capacity split, the growth rate, the extraction readouts and the link warning say what the simulation does |
| `verify_audit_worlds.gd` | A world taken apart or engulfed (with its moons) loses its roster and queue, cannot be built on or flown to, and a craft arriving there founds nothing and brings its cargo home; a seceded colony's news lands with no colony left; a defence rule shoots one projectile once and the next still lands; an Earth strike with people in solar orbit is survived; doctrines stop firing at dead systems and only settle debts they paid; a destroyed civilisation is not conquered back; dead or seceded VN colonies and surveyed stars stop drawing probes; a consignment to a lost colony comes back as one; moons are named in threat dialogs; pulling_up_ladder and deterrence are granted |
| `audit_saveload.gd` | Save → wipe → load round trip across every mutated field |
| `audit_schema.gd` | The save file and `SaveSchema.FIELDS` agree both ways; every plain field survives a round trip; a nearly empty save still loads |
| `audit_oldsaves.gd` | Four genuine pre-table save files (29–64 keys, no version stamp) load and run |
| `audit_fastlaunch.gd` | In-system flights land on the fast-mode clock too, not only in day mode |
| `verify_audit_saves.gd` | Runs start clean and loads come back as saved, through real scene changes: a new run is unnamed, a failed load starts a new run, the star, the Neighbours choice, the Sol latch and disassembled worlds survive a load and nothing of the previous run does; research availability is re-derived; a load announces no speed rung; the front is dated 1945; a late catastrophe check does what the forecast said; no autosave during a warning; the Sun's lanes ignore the last run's year |
| `verify_audit2_worlds.gd` | A gone world is gone everywhere, Earth included: a disassembled Earth is not inhabited, a home world, an impact target, a storage base or a trade world, and its stores reach a colony; the per-world storage readout grants the base only where the pool does; disassembly pays for what it takes; a planet taken apart under a settled moon leaves the moon its stores; an engulfed world loses its production lines and lineage records, and an older save's lines and records there do nothing; one visit discovers a trait per discovery period it spans; a Colony Ship sets down only what fits the body, and fuelled reactors |
| `verify_audit2_late.gd` | Endings and catastrophes say what happened: a collapse after an impact, war or plague grants its achievement through the real ending; a catastrophe that reaches nobody is not recorded, and a war's razing is rolled for its scheduled year; with nowhere left in the system an impact does nothing and the console says so; no shot is offered or paid for at a world already gone; a card is dated with its event; a Sun with no giant phase has no fate dates and the encyclopedia prints none; flights of different kinds to one star roll apart; the drawn Sun is continuous across 0.5 M☉ and its lanes keep their place around a lightened Sun; `lineage` takes multi-word stars and `shkadov 1e200` reaches c |
| `verify_audit2_maps.gd` | The star map acts on what it shows: each launch dialog fires at the star it names after a timeline card moves the selection, and closes once that star is ours; a click or right-click lands only on a drawn star (not Deneb past the cutoff, none from a Galactic Centre frame); the frame drawn, clicked and focused after Sol jumps is where Sol is; the Seed button is shut at our colony and open at an inhabited system whose dialog greys the claiming missions; far-off laser, berserker and missile tracks log no triangulation failure |
| `verify_audit2_launch.gd` | The launch board offers what Game flies: a Colony Ship founds the group it left with, is refused (and greyed, with the reason) for home, a settled world or one a ship is already flying to, and a standing rule for it spends nothing and says why; a structure carrier is greyed and refused until its structure is researched and solar orbit is open; a paused launch refreshes the stock and swarm room; a booked flight departs on the date picked; a flight to a moon that has gone keeps its name |
| `verify_audit2_economy.gd` | A production line keeps its typed rate, 3.6e12 or 5e22, and its slider follows; a keep limit set on a moon is its planet's; the mining and compute readouts drop with a brownout and equal what lands; Match crust rebuilds the Extraction tab at once while paused and nothing stores an allocation under ""; a full swarm leaves its arrays no room in the catalogue; the link is offered this tick's fuel-fed power; one fast frame runs the standing orders once; no recipe makes Matter or, outside agriculture, mass; research tiers are longest-path depth; the Info tab's crust follows mining, Luna is named, moons have their own lineages |
| `verify_audit2_saves.gd` | A run begins from nothing of the last and a load comes back as the run saved, through real scene changes: neighbours are dated from a Sol back at the origin; a dead world's old holdings and a dead Earth's guards are cleared; a renamed retrofit consumes what it grew from; orbits stand at the calendar's date on load and after fast mode, and a moon anchors the pause snap on its planet; the swarm's queues survive; reloaded carriers ignore the last run's year; formed stars and the telescopes' reach come back with the sky; a restart keeps a loaded run's terms; the sandbox slot is not offered or written; a new run's doctrine dropdown is the doctrine in force |
| `verify_audit2_galaxy.gd` | Stars keep their places once Sol has moved: a home-field colony and an evicted tile's cluster keep their positions after a long drift, Earth is in Sol's tile, the detailed radius is about Sol now and a colony beside Deneb weighs Deneb; Crowded seeds one home system per polity; a civilisation the chunk generator placed is registered when the swarm targets or reaches it, and not over a colony of ours; our regions neither grow into nor seed cells the front holds and the front keeps its share; a resettled seceder starts clean and can secede again; a splinter after a secession gets an id of its own; a crewed ship in a cluster starts no lineage; an interstellar Colony Ship founds with the founders it left with |
| `verify_stellar_evolution.gd` | Sol does what its track says and is drawn and felt as what it is: the pristine red-giant tip is past 1 AU and engulfs Earth before the nebula (a Sun at 0.8 M☉ does not), even when the checks either side of the peak both miss it; past the nebula the Sun is a 1e-3 L☉ white dwarf drawn as the helium one is, and the swarm on it gives a thousandth of today's; today's lamps are exactly as built, the giants' are brighter and red and a brown dwarf's a twentieth; the disc is unshaded, emission-free and the model's colour; remnants are drawn no smaller than the floor; a black hole and a dead Sol get no white core on the map |
| `verify_belt_mining.gd` | Mining the belt thins it and slows the impacts: untouched it draws all 160 rocks and the impact gaps are the constants; half taken it draws 80 across every mesh variant, the gaps are 1/0.55 as long and a strike schedules the next exactly as the forecast rolls it; mined out it draws none and impacts come at the comets' tenth; the encyclopedia gives what is left and what it does |
| `verify_sim_hotpaths.gd` | The late-game hot paths stay cheap and answer what they did: a star's record is the catalogue's own and a cluster's the patch's, the loop lookup agrees with `_star_pos`, a catalogue change does not re-index the clusters but a forced rebuild does; with Sol at home a year step rebuilds nothing (and rebuilding anyway gives the same stars) while a drift does; a staged war ends a government that loses its only system, says "changes hands" then "is gone" when both of two fall in one call, and an emptied system keeps nobody alive; civilisation seeding walks exactly the catalogue's civilisation stars, in order |
| `verify_factions_tab.gd` | The politics page's Factions tab: nobody is listed unseen; a probe introduces a government and its contact confirms the temperament, a signature introduces one without; an alliance overture is recorded sent and answered and sets the standing; a conquest of a seen system is in both records and the loser's ends with nothing held; missiles at us are recorded and counted inbound; our strikes are recorded, and a government with no systems left stays listed and keeps its confirmed temperament; the record and who is known survive a save, an older save lists its detected governments; the page lists the report and shows the selected record; a figure is stated only once resolved; the record keeps the newest 40 |
