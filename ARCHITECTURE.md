# Kardashev — architecture

A civilisation simulation in Godot 4.7, played from 1945 to the heat death of the universe. This
document is for someone changing the code: what the parts are, where the rules live, which
invariants must not be broken, and how to test a change.

Everything here was read off the code, and the numbers are the constants the game actually runs
on. Where a number is quoted, the file that owns it is named — trust that file, not this page, if
they ever disagree.

---

## 1. Shape of the project

Three scenes, no scene inheritance: `start_menu.tscn` → `game_setup.tscn` → `node_3d.tscn`. The
last one is the game; everything else is a menu.

**Autoloads** (`project.godot`):

| Autoload | Holds |
|---|---|
| `ResearchTree` | The tech tree's live state, and the global resource pools (`resources`) |
| `SolarSystem` | The world clock, pause flags, and the star's own state |
| `GameSession` | Choices made on the setup screen, and the save path to load |

**`Game.gd` is the simulation.** 7,700 lines hanging off the root of `node_3d.tscn`, holding the
economy, population, launches, aliens, catastrophes, save/load and most of the UI plumbing. It is
the biggest thing in the repo by a factor of two and the first place to look for anything.

Everything else falls into four groups:

- **Data modules** — static `class_name` tables with no state: `buildings.gd`, `recipes.gd`,
  `planet_data.gd`, `compound_data.gd`, `missions.gd`, `ResearchTreeData.gd`, `politics_data.gd`,
  `doctrine.gd`, `unlocks.gd`, `trade_data.gd`, `star_model.gd`, `polities.gd`, `star_chunks.gd`,
  `wiki_data.gd`, `dyson_swarm.gd`.
- **Scene scripts** — `planet.gd`, `asteroid_belt.gd`, `kuiper_belt.gd`, `satellite.gd`,
  `camera_pivot.gd`, `init_planets.gd`, `body_picker.gd`, and `swarm_shade.gd`, which keeps the
  shaders that are in the Dyson swarm's shade in step with it.
- **Panels** — one script per screen: `BuildPanel`, `LaunchPanel`, `StarMapPanel`,
  `ProductionPanel`, `AutomationPanel`, `PlanetInfoPage`, `InventoryPage`, `ExtractionPage`,
  and the rest.
- **Support** — `units.gd` (SI formatting), `panel_background.gd`, `sidebar_control.gd`.

---

## 2. The simulation loop

`Game._process(delta)` is the whole clock. Read it before changing anything time-related.

```
_process(delta)
├── real-time work (autosave, event cards, realtime clock)
├── if SolarSystem.paused or ui_paused or game_over:  return   ← everything below stops
├── time_accum += delta
├── if seconds_per_day >= FAST_THRESHOLD (5e-4):
│     while time_accum >= spd:  advance_day()        ← DAY MODE
│   else:
│     year += whole years;  _on_years_advanced_fast() ← FAST MODE
├── per-frame simulation on delta_days = delta / spd
│     income:   mining (_accumulate_compounds), fuel (_consume_fuel), generation credited
│     spending: life support (_draw_life_support), lasers, emissions, production lines,
│               star lifters, disassembly, husbandry, thrust
│     then:     construction, automation, entropy, energy clamped to its cap,
│               population, food, _enforce_matter_cap, _update_hud()
└── throttled UI pass (UI_REFRESH_SEC = 0.25 s)
```

**Income before spending.** Everything that draws on the stores or the energy reserve in a frame
runs after that frame's mining and generation are in, and the reserve is clamped to its cap only
at the end. A draw therefore spends what was held plus what the frame brings in, and a game-day
yields the same whatever the frame's length. The draws used to come first, on the clamped reserve
and the bunkers the frame before had left, so a long frame could spend at most one full reserve:
at 10⁶× the Disassembler ran 33 000× slower per game-day than at 1×, Hydroponics Bays got a
fortieth of their power, and coal plants idled beside a growing coal pile. `verify_econ_audit`
steps the same span at two frame sizes and checks they agree.

**The rule that matters: `advance_day()` only runs in day mode.** Anything put there is invisible
in fast mode, which is most of a long run. Two bugs of exactly that shape have already been found
and fixed (§7). UI belongs in `_update_hud()` or the throttled pass; simulation belongs in the
`delta_days` block, which runs in both modes.

Anything that must happen in both modes needs a counterpart in `_on_years_advanced_fast()` — the
timeline year, the statistics snapshots and `_process_launch_arrivals()` each have one. Fast mode
begins at the 1000× rung, which unlocks in 2100, so this is not an edge case.

### Repeatable rolls

Anything the player could reload a save to re-roll is decided by `Game._roll()` and its siblings
(`_roll_range`, `_roll_int`, `_roll_pick`), not by the global RNG.

A roll is a pure function of **(galaxy_seed, a tag naming the decision, a salt naming the
occasion)**. It is deliberately *not* a position in a random stream: a stream diverges the moment
the player does anything that draws a different number of values from it, so saving a stream
position would still hand them a different plague on the second attempt. Derived this way, the
year 2180 pandemic roll is the same number however the player reached 2180 and however many times
they load that save — and nothing has to be saved to make that true.

- Salt with the **year** for something that happens at a time (a plague, a raid, a detection).
- Salt with a **name** for something that is a property of a thing (a world's split date, a
  civilisation's founding epoch), which then never changes whenever it is first asked for.
- Two decisions on the same occasion need different **tags**, or they are perfectly correlated —
  whether the plague arrives and how hard it bites are separate rolls, not one number read twice.
- Inside a loop, salt with the iteration index, and keep salt spaces apart (`_i * 1000` for one
  pick, `_i * 1000 + _s + 1` for a sample loop) so iteration 1 does not reuse iteration 0's value.

The **odds** still move with everything the player does — bioengineering and AI raise pandemic
risk, colonies blunt it, military spending and reactor fleets raise the nuclear risk. Only the
coin is fixed, so mitigation works and scumming does not.

Left random on purpose: `galaxy_seed` itself, which has to be unpredictable, and cosmetic
randomness (ring colours, moon phases, rubble placement), where re-rolling costs nothing.
Everything under §6 already had its own seeded generator keyed on `galaxy_seed`.

### Forecasting

Compute buys **foresight**: `Game.forecast_horizon_years()` is how many years ahead the
civilisation can say what is coming, and `forecast_events()` is what it sees. Gated on
`predictive_modeling`; shown as dimmed red cards ahead of the present marker on the timeline.

**The player divides the compute, one budget at a time.** `ComputePanel` (sidebar, "compute")
writes `compute_alloc`: `track -> {human, ai}`. There is one track per catastrophe the forecast
models (`FORECAST_TRACKS` — asteroid, pandemic, nuclear) plus `science`, because looking for
rocks and looking for plagues are not the same calculation and a civilisation can be excellent
at one and blind to the other.

The two pools (`COMPUTE_POOLS`) are the population's own thinking and everything built for it —
`_cached_compute_human` and `_cached_compute_ai`, split in `_combine_production()`. They are
budgeted separately because they are not substitutable: one grows with how many people there
are, the other with what has been built, so the machines can be pointed at the future while the
people stay on the tree.

The sliders are **weights, not shares**: raising one does not require hunting down another to
pay for it, and `compute_shares()` divides each pool in proportion to what is pointed at it. Two
rules sit on top — the forecast tracks get nothing before `predictive_modeling` is known (so a
budget can never tax science in exchange for nothing), and science keeps at least
`1 - FORECAST_MAX_SHARE` (10%) of every pool, so a civilisation cannot think itself into being
unable to build what the forecast warned it about. Both the allocation and the frontiers below
are saved, and an older save carrying only the single `compute_forecast_share` is spread across
the tracks by `_migrate_compute_alloc()`.

**Foresight is a stock, not a readout of the current budget.** `foresight_frontier[track]` is an
absolute YEAR, pushed outward by `_advance_foresight()` on the per-frame game-day clock (so it
runs in both time modes) and never retreating. What shrinks is the lead time, because the present
keeps walking towards it: `forecast_horizon_years(track)` is `frontier - year`, so a horizon held
steady costs a year's worth of compute every year and closes at a year per year once it stops
being paid for. Nothing has to take it away.

The rate is `d(frontier)/dt = FORESIGHT_K * c / h²`, with `FORESIGHT_K = REF_YEARS² / REF_FLOPS`
chosen so that holding a budget steady settles exactly where the old instantaneous formula put
it — `forecast_equilibrium_years()` is that resting point, and the panel shows it as what a
budget is working towards. Two guards: `FORESIGHT_MAX_RATE` (16 modelled years per year) stops
the h² denominator making the opening of a run free, which otherwise put any serious budget at
its resting horizon inside a fortnight; and a single step may approach the resting horizon but
never pass it, because a fast-mode slice millions of years wide would otherwise put every
frontier on the Lyapunov wall in one frame.

Each track's events are walked only as far as its own frontier, so an unfunded simulation
reports nothing at all.

It is honest only because the catastrophe schedule is deterministic (see "Repeatable rolls").
Every scheduled year, target and severity is a pure function of (galaxy_seed, tag, year), so a
forecast is the same arithmetic the year itself will do, run early. Before the rolls were made
repeatable this could not have been built honestly at all — the answer did not exist yet.

The year in that function is the **scheduled** year, not the one the check happens to run in.
A check runs late whenever a fast-mode frame crosses its year, the five-second cooldown holds it,
or a warning is on screen, and how late depends on frame timing. So each check rolls with the
entry it is handling and schedules the next from that entry (`_next_on_schedule`), which is the
chain `forecast_events()` walks. Entries the clock has already outrun are passed over rather than
banked, which is the thinning the cooldown exists for.

**Cost goes as the square of the horizon**, so horizon goes as the square root of compute.
Chaos is the justification: prediction error grows exponentially, and past the system's
Lyapunov time (`FORECAST_LYAPUNOV_YEARS`, 5 Myr) no amount of computing helps — which is where
the hard cap comes from rather than from a balance decision.

The exponent is **2** and not something steeper because of the range it must span. Compute runs
from ~10²⁶ FLOP/s at the opening to perhaps 10³¹ once the galaxy is settled. Cost *exponential*
in the horizon would make horizon linear in log(compute), which across five orders of magnitude
arrives either almost complete at the start or not until the very end; squared cost keeps it
growing the whole way.

Asteroids are reported as **certain** — schedule and consequences are settled arithmetic.
Plagues and wars are not: their years are settled but whether they fire is a roll against odds
that move with what the player does, so they are reported at today's odds and flagged. A forecast
that showed them as fate would be telling the player their choices do not matter.

`pandemic_probability()` and `nuclear_probability()` exist so the check and the forecast read one
formula; a forecast with its own copy would start lying the first time the real one was tuned.
`_nuclear_means()` is shared for the same reason one level down: military spending plus whatever of
the reactor fleet's latent arsenal is not under safeguards, written once because two functions have
to agree about it.
`nuclear_probability()` deliberately does not ratchet `_arms_strain` — asking what the odds are
must not make them worse.

### Compute

`compute = population × COMPUTE_PER_INDIVIDUAL (1e17 FLOP/s) + buildings`, so even a modest world
thinks at ~10²⁶ FLOP/s. The compute buildings were authored at the scale of one server room — a
Data Center at 20 FLOP/s — which put them twenty-four orders of magnitude under the people using
them: ten thousand of the densest of them moved civilisation compute by 0.0000000007%. They are now
authored at the scale everything else is, one entry being the planetary network rather than the
building, anchored so a determined build-out roughly *matches* the population's own thinking
rather than dwarfing it: twenty-two Orbital Compute Cores against ten billion people is about 0.9×.
The sandbox goes well past that on purpose. It fills every solar-orbit lane, so its Sun carries 64
cores of each tier, and machines do about 98% of its thinking.

**The densest compute is in orbit.** The Orbital Compute Core replaced the AI Research Hub, a
warehouse cluster on the ground, behind the same research node (`machine_learning_systems`). The
hub computed less per tonne than the Data Center a tier before it, so it was never worth building;
the core is four times the hub, about three times the Data Center per tonne. In vacuum the heat
has somewhere to go, so it can be built over any world, in the belt and in solar orbit, which the
hub never could. It has its own lane, the
outermost in the band (order 20), with a model from `tools/compute_core.py`: a dark rack block,
white radiator wings edge-on to the body, and a data dish facing outward. A save written with
hubs loads with cores one for one and tier for tier through `BuildingData.RENAMES`. Since that
change the renames reach everything that names a building, not just the rosters
(`Game._rename_saved_buildings`, plus the automation rules). Those places are the build queue, so
a hub under construction finishes as a core; `active_buildings`, so a hub the player switched off
stays off; and the automation rules, so a rule keeping hubs keeps cores.

**A later building beats the one it follows per tonne.** Compute, detection, energy storage and
radiating capacity are civilisation-wide pools and no world caps what stands on it, so where a
building may stand rarely separates two in the same role; output per gram of the bill does.
Several ladders once ran backwards on that measure, and `verify_building_ladders` pins them the
right way round: core over Data Center, Radio Telescope Array over Observatory, Space Telescope
over the array, Orbital Battery between the Flywheel Array and the Superconducting Storage Ring,
Factory over Workshop, Orbital Construction Station over Automated Factory. The Orbital Habitat
may lose to the Colony Dome, which needs ground, but by no more than twenty to one, since over a
gas giant or in solar orbit it is the only housing there is.

`verify_no_dominated_buildings` is the general form. No buildable entry may lose to another that
is open whenever it is (its research and every crafted material's recipe), may stand wherever it
can, and gives more of everything it gives per gram. The comparison leaves out three cases: a
building's own tiers, anything with a fuel or power draw (balanced on running cost instead, see
Power below), and the Biomass Burner's floor. It found the five retired tiers, Pumped Hydro a
tenth under the Flywheel Array (raised to a tenth over it, with no copper, in exchange for needing
a rocky world), and the Orbital Rectenna and Power Relay Satellite on the Orbital Power Grid's
node. The Grid now opens with `megastructure_materials`. It is the step between the 20–25 GW
rectennas and relays and the swarm-scale links, and `megastructure_materials` requires Stellar
Power (`stellar_energy_harvesting`), so the swarm-scale radiator level and links can no longer be
reached ahead of that rung. That moved nine nodes a column right. Each one's authored cost is
divided by `TIER_COST_GROWTH`, so it costs exactly what it did.

### Time and speed

`SolarSystem.seconds_per_day` is the one dial. `SolarSystem.TIMESCALE_BASE` (0.25 s per game-day)
never changes; the player picks a multiplier from `Game.SPEED_TIERS`, eleven rungs from 1× to
10¹²×, each unlocked by reaching a year. Below `FAST_THRESHOLD` the game stops simulating days at all.

**A slow frame in fast mode counts the time it took.** Godot hands `_process` no more than
`max_physics_steps_per_frame` physics ticks of time a frame — 8 at 60 Hz, 0.133 s — and a frame
slower than that loses the rest. A late galaxy's frames run to half a second, so every rung ran at
a quarter of its label (1B× gave 2.6 million years a second, not 11 million). The cap is there so a
clock whose work grows with the time it is given cannot fall further behind with each slow frame,
which is the day-by-day clock. A fast-mode frame costs the same whether it covers a year or a
billion — measured on a 10⁸–10¹¹ galaxy, 1B×, 1T× and 10¹⁵× frames were all 0.5–0.6 s — so
`Game._sync_frame_time_cap` raises the cap to `FAST_FRAME_MAX_SECONDS` (1 s) while the clock is in
fast mode and puts the engine's back when it leaves. The project has no physics, so the extra ticks
are empty steps.

**The year is an int until `Years.FLOAT_AT` (10¹⁸), and a float from there** (`years.gd`). An
int64 stops at 9.2×10¹⁸, short of the degenerate era (10²⁰) and the heat death (10¹⁰⁰) the
deep-time achievements ask for, and GDScript does not fail on a float past that typed into an int:
it converts it to −9 223 372 036 854 775 808 without a word, so every roll salted with the year
rolled alike, every dated announcement key collided (and was deduplicated away), the Sun's age went
negative and the save wrote the wrapped number. So `Game.year` is untyped, with a setter that runs
every assignment through `Years.held` — an int below the threshold (a float handed in is the int it
would have been typed into, as before) and a float above. Below it nothing has changed: a save, a
roll, a key and a date are what they were. The conversions live in `Years`: `add` (int sums
while they stay under the threshold), `salt` (the year itself while an int holds it, a hash of the
float past that — `_roll_seed` takes every salt through it, so no caller converts), `cal` (a
stand-in year with the same remainder by 400, all the leap rule reads), `held` and `digits`.
Text goes through `Game.year_text` / `TimelineCanvas.fmt_year`; keys through `"%s"`, which prints
an int exactly as `"%d"` did. Year-valued state (`_next_*_year`, `peak_population_year`, the
snapshot and extinction clocks, `SolarSystem.current_year`, the timeline's and the graph's years)
is untyped too, and the save has `YEAR` / `DICT_YEAR` kinds (`SaveSchema.year_of`).

At 10²⁰ a double resolves the year to the nearest 16 000 years, which is finer than anything that
happens there. The places that would notice: a schedule a few decades on adds nothing
(`_next_on_schedule` restarts from the present rather than spinning; the forecast stops listing);
and an absolute day count overflows past 2.5×10¹⁶ years, so flights go by `_days_from`, exact while
both years are ints under 10¹² and an estimate in floats past that. `verify_deep_year` runs the
game at 2×10¹⁸, 10²⁰, 10⁵⁰ and 10⁹⁹ and scans every property for the wrapped number.

**Above `ORBIT_BLUR_ABOVE_MULT` (100×) the solar system stops being drawn body by body.** A planet
crosses its whole year between two frames at that speed, so the dot the player sees sits at an
essentially random point on its orbit. Past the threshold the bodies hide and each draws a
translucent ring (`Planet._blur_torus`) — the honest picture of something moving too fast to
resolve. Pausing, or slowing down, brings them straight back.

Three things make this reliable, and all three were bugs first:

- `seconds_per_day` has a setter that re-derives `solar_system_active`, so the state cannot drift
  from the speed however the speed was set — including code that assigns it directly rather than
  going through the speed ladder.
- `paused` and `ui_paused` have setters that emit `paused_changed`. Thirteen places wrote them
  directly and only five emitted, which left bodies holding whatever visibility they had when the
  last signal happened to fire.
- The cutoff was a **year** (`ORBIT_FREEZE_YEAR`, 1 000 000), from when the timescale was a fixed
  super-linear function of the date so "late" and "fast" were the same thing. It was also one-way:
  once a run passed the year, the bodies never came back however far it slowed down.

**The gas giants have their own cutoff.** One threshold for the whole system blurred them with the
inner planets, though their years are 12 to 165 of Earth's: at 1 000× Jupiter goes round in a
second and Neptune in fifteen. `Planet.orbit_drawn()` keeps a giant drawn past the system's cutoff
for as long as its own year takes `SolarSystem.GIANT_ORBIT_MIN_SECONDS` (0.5 s, about thirty
frames an orbit) of real time — all four at 1 000×, Uranus and Neptune at 10 000×, none past that.
Moving between two rungs past 100× flips nothing global, so each giant compares `orbit_drawn()`
with what it last applied every frame, and one that comes back while the system is still a blur
takes up today's date (`_date_now`, Game's `year_continuous`), as every body does when the system
comes back. The belt's hub keeps its own rules.

**Under the system's cutoff every body goes by its own year too, which in practice is Mercury.**
Its 88 days are 0.22 s at 100×, a lap every thirteen frames, so `orbit_drawn()` makes it a ring at
100× while Venus (0.56 s) and everything further out is drawn. Unlike a body past the cutoff, it
does not freeze: its mean anomaly and `orbit_angle` keep running, because the launch windows read
`orbit_angle` (`_build_orbital_state`) and the clock has not stopped. Only the node is held where
it was (`_update_kepler_position(false)`), so a camera following it is not whirled round the Sun
looking at a ring. The frame it is drawn again it takes up the place its orbit has reached. The
per-frame `orbit_drawn()` check covers every body now, not only the giants.

**Moons and orbital hardware go by their own orbits, at every speed.** They were drawn at every
speed up to the system's cutoff and hidden past it, but their orbits are days and weeks: a moon
goes round in three to thirteen seconds at 1×, so at 100× it was twenty laps a second, and a full
lane of identical structures was a wagon wheel from 6×. `SolarSystem.orbit_followable(period_days,
count)` asks two things of an orbit, both its own:

- **The eye's limit:** a lap takes `ORBIT_MIN_SECONDS` (0.5 s), the giants' rule.
- **The frame's limit:** `count` identical things evenly spaced look the same every 1/count of a
  lap, so once a frame moves them half a spacing the eye pairs each with the one behind it, and
  the lane crawls backward or stands still. That is a lap in 2·count frames at `frame_hz`, the
  screen's refresh rate (or the frame cap, or 60 with no screen). For more than fifteen things it
  is the stricter limit.

`orbit_blur_mult` gives the rung each orbit turns over at. On a fresh game:

| Orbit | Gives way at |
|---|---|
| A moon | 9.7× to 23× |
| A lane round a body, one structure | 26× to 81× |
| The same lane full (64) | 6× to 19× |
| A Dyson swarm lane, full (45) | 1.9× to 2.5× |
| A swarm lane a few panels in | about 6× |
| The asteroid belt's lanes, full | 147× (the belt hides at 100×) |
| The Kuiper belt's lanes, full | 9 751× |

Past the threshold, each smears into a blur ring (`blur_ring_material`),
swept along the orbit in the orbit's plane (`Planet.blur_sweep_mesh`). Its cross-section is the
shape of what it smears:

- **A round body** (a planet, a moon) smears into a tube as thick as it is (`blur_tube_mesh`).
- **A structure or a panel** smears into the solid of revolution of its own shadow, cast onto a
  half-plane through the orbit's axis (`Planet.swept_profile`). Each lane stands one at its start,
  as it stands them all. The mesh's triangles are projected, and SWEEP_ROWS + 1 lines across its
  height are filled from the nearest reach to the furthest. A run of empty lines splits the outline
  in two. Points along a straight side are dropped. A Dyson panel faces the star, a few thousandths
  thick and square, so a swarm lane smears into a flat band as tall as its widest panel, wrapped
  round the star like a hoop, and rebuilt when that panel changes level. A radiator smears into its fin, a habitat into its drum. Outlines are
  cached by model, stance and radius. A ring is built when first wanted, in a few milliseconds,
  about what the tube cost, and is indexed so each edge's column of vertices is shared.

- **A moon:** its ring is the body's child, held through disassembly as the moon is.
- **A lane:** its ring rides the lane's node, as the build panel's highlight line does. So the
  structures leave the screen by the node's **layers** (0), not its visibility, which would take
  the ring and the line with them. A lane drawn as its ring is not laid out each frame, but its
  phase still turns, so craft still find their slots.
- **The swarm:** it is one MultiMesh, so a lane's panels are held at a zero transform. Its rings
  scale with the Sun and are rebuilt once that is 5% out.

Paused, everything is drawn. Each body re-checks every frame, as a change between two rungs under
the cutoff is announced to nobody. A body that is not drawn hides its rings with it. The Sun is
always drawn, so past the cutoff its lanes and the swarm show as rings where they used to vanish,
and a giant drawn past the cutoff carries its moons as rings. `verify_satellite_blur`.

**A ring is what is going round: its colour, its finish, how much of the orbit it takes up, lit
by the star.** It used to be one hand-picked tint per kind of thing at a fixed 0.30 opacity, so a
lone moon hid as much as a closed ring of panels. Now (`blur_ring.gdshader`, after a depth pass):

- **Colour.** Each vertex is the colour of the side of the thing that faces its way:
  `Planet.swept_look` averages the model's own materials (albedo times its map's mean, linear)
  over the faces turned toward the orbit's centre, away from it, and along the axis, weighted by
  area and by how squarely they face. A swarm ring is its cells' blue inside and its gold back
  outside. A planet's or moon's tube is its map's mean all round (`_blur_color`;
  `PLANET_BLUR_COLORS` only where the map can't be read).
- **Finish.** The (roughness, metallic) of each side, the same way, in the vertex's UV, so a ring
  of glossy panels catches the lamps as they do. Seen from inside, a closed swarm's ring averages
  within a few per cent of the panels it replaces. A planet's tube is as matte as the planet.
- **Coverage.** The node's transparency (`Planet.set_blur_coverage`), which Godot hands the
  shader as ALPHA's start, kept rather than overwritten. A round body hides its mean chord's share
  of its orbit (`tube_coverage`, R / 4r, so a planet's ring is a few thousandths: next to
  invisible, as it should be). A lane hides its structures' along-track length times their count
  over the orbit (`sweep_coverage`), followed as the count changes. A swarm lane hides its panels'
  share of its band (`DysonSwarm.lane_coverage`), so a closed one hides everything.
- **Light.** The tube carries outward normals, so the Sun's six lamps light the half facing the
  Sun and leave the other half black — the scene has no ambient, so it is as dark as a planet's
  night side — and it follows the star's colour and output. It is in the swarm's shade, as the
  planets are, unless it is one of the swarm's own rings.
- Its faces are wound front-outward and both passes cull back faces, so from beyond an orbit with
  the Sun ahead only the night side shows, and from inside it only the lit side.
- **Crossings stack; a closed ring hides.** Two passes per ring: a depth-only one
  (`blur_depth.gdshader`) at `BLUR_DEPTH_PRIORITY`, then the colour one at the next priority, which
  writes no depth. The depth pass writes only where the ring is closed (its coverage, ALPHA's
  start, is 1). So nothing behind a closed ring is drawn, other rings included. Every stretch of
  every other ring a line of sight crosses is drawn, and each lets through 1 − its coverage of
  what is behind it: two crossing rings of a quarter each leave nine sixteenths. It used to write
  depth for every ring, which drew only the nearest ring surface at each pixel. A level I ring in
  front of a closed one then made the pair as translucent as itself, and crossings never darkened.
  Rings sort after every other translucent material; nothing else may sort with or after them, or
  the depth closed rings write would hide it.
- **Back to front, in halves.** A translucent thing sorts by its centre's distance, and every ring
  round the Sun has the Sun's, so their order was a tie: where they crossed, a closed ring could be
  painted over the translucent ones in front of it, and the tie broke differently as the camera
  moved, flickering like z-fighting. So each ring is drawn twice from the one mesh
  (`Planet.pair_blur_ring`, `blur_half.gdshaderinc`): its faces turned out from its centre, sorted
  its radius nearer, and, in a child, its faces turned in, sorted its radius further. From outside
  rings nested round one centre that is back to front: the far sides outermost first, then the near
  sides innermost first. `sort_blur_ring` keeps the offsets in step whenever a ring is rescaled.

Godot fronts run clockwise as seen from the front, so a front face's winding cross product points
into the surface. The sweep's order depends on which way the orbit's points run, so `_blur_tri`
checks each triangle against its normals rather than assuming. `verify_blur_ring_light`.

---

## 3. Economy

**Buildings** (`buildings.gd`) are authored as fleet-scale entries, then divided by `units` and
lifted by `Units.MASS_SCALE` into single structures, then tiered (I/II/III) by `LEVEL_*`, or up
to V on a ladder of its own (below). The expanded catalogue comes from `BuildingData.all()`;
`Game._bdef_cache` indexes it by name.

Keys a building may carry: `production`, `consumption` (fuel drawn from the world's inventory),
`storage`, `mc_capacity`, `radiator_capacity`, `beam_send`/`beam_recv`, `habitat`, `detection`,
plus the stellar-engineering keys (`star_lift_power`, `shade_fraction`, `husbandry_power`,
`mirror_coverage`). A new scalar output must be added to `LEVEL_SCALAR_KEYS` or its tiers will
cost more and do the same.

**Research gates building availability** through `unlocks.gd`
(`BUILDING_UNLOCK_REQUIREMENTS`), not through the building entry. A generated tier needs its
level's research (`LEVEL_RESEARCH`) **and** its building's own unlock, both answered by
`Game._unmet_requirement`. It used to be the level's research alone, so tier II of anything
opened with `precision_manufacturing`: an Orbital Power Grid II or an Orbital Compute Core II
could be built before the research that opens the building at all.

**Retired tiers.** `"build_levels": N` on an authored entry stops construction above level N. The
higher tiers are still generated, so a copy standing in an old save keeps its definition and keeps
producing, but they carry `"retired": true` and `"buildable": false`. `try_build` refuses them,
`_next_level_name` stops the upgrade line below them, the build list shows them only where copies
stand, and the automation picker leaves them out (its level list, under the building class, offers
the buildable tiers only). Tier III of the Mine, Workshop, Research Lab,
Observatory and Battery Bank is retired. Each opens with `autonomous_factories`, by which point
the Automated Mine, the Factory, the Data Center, the Radio Telescope Array or the Orbital Battery
does the same job for less per tonne. Tier II of each stays, because it is the chip-free option
before Microprocessors. `verify_retired_tiers` covers both rules.

**A ladder of its own: the Orbital Radiator Array.** There were three radiators: the Thermal
Radiator (4 GW), the Orbital Radiator Array (4e14 W, to 4.9e15 at III) and the Radiator Swarm
(2e21 W, to 2.45e22). Nothing filled the 400 000× gap between the last two, so a grid whose beam
link held it anywhere in between had a hundred thousand Arrays to build or one structure sized for
a swarm. The Swarm is gone and the Array climbs its own ladder instead. An authored entry may
carry `"levels"` (up to five, the length of `LEVEL_SUFFIX`), `"level_output_mult"` in place of
`LEVEL_OUTPUT_MULT`, and `"tier_research"`, the node each level needs, in place of
`LEVEL_RESEARCH`. The bill still grows by `LEVEL_COST_MULT`. `all()` strips the three (with
`build_levels`, together `LADDER_KEYS`) from every generated entry. The Array has five levels at
100× each: 4e14, 4e16, 4e18, 4e20 and 4e22 W. Levels II and III ride the shared tier nodes;
IV needs Megastructure Materials, the node that opens the swarm-scale links, and V Megastructure
Fabrication. Five level IVs shed an inner swarm panel and about two dozen level Vs a full ring,
where it took 39 Radiator Swarm IIIs. `BuildingData.RENAMES` loads every Radiator Swarm tier as an
Array V, by full name, since the base-name rule would carry the suffix across. Level V sheds at
least what each Swarm tier did. The research panel and the encyclopedia list the levels a node
opens on such a ladder (`BuildingData.tiers_opened_by`). The shared "every structure at 3.5×"
line gets a second line for the Array's step.

Two things had to change to make room. `all()` retired every tier above `LEVEL_COUNT` unless the
entry said otherwise, which would have made IV and V unbuildable; the default is now the building's
own level count. And a lane drew only level I of its building, because it counted the exact name.
That was already true of every tiered orbital structure: an Orbital Habitat II stood in orbit
undrawn. It would have made the Array's working levels invisible. `Planet.lane_count` sums
every level for the planets and the belt, and `infra_slot_world_pos` maps a tier to its
building's lane.

The Thermal Radiator is a field on the ground, so it is offered on rocky worlds only.
`Game._fits_body` also refuses it elsewhere for automation rules. Copies an older save built on
the Sun, a gas giant or the belt keep standing and keep their lane. `verify_radiator_ladder`
covers all of this.

### A mine lifts the rock around the deposit

Mines split their yield across what is left of a world's crust (`_extraction_split`, the one
definition the mining, the Extraction tab and the planet page all read). The Extraction tab
steers that split, but only part of it: `EXTRACTION_BULK_FLOOR` = 0.5 of every mine's yield is the
crust as it lies, so each compound gets at least half its crustal share and the allocation steers
the other half. All-in on coal, Earth's mines give 50 % coal and 50 % crust — 28 % silica, 7 %
alumina, 3 % iron oxide and so on. It used to be 100 % coal from a crust that is 0.05 % coal.

`extraction_focus` stores the STEERED allocation (`_steered_allocation` normalises it over what is
present). The tab shows each compound's whole share, its slider running from the floor to the
floor plus the steerable half, and converts back before it sends — sending the shown shares would
floor them twice. Condensers have no floor: fractionating air into one gas is what an
air-separation plant does.

The 1945 start was sized around this. Its fleet burns about 20 Mt/day of coal and oil, so Earth
starts with 4 000 mines (≈ 40 Mt/day, half of it steerable) instead of 2 000, and 5 000 depots
to bank the bulk rock. The extra mines' upkeep is about 0.5 TW: the start's net energy is about
1.2 TW rather than 1.8 TW, which is the cost of lifting the overburden. `verify_extraction_floor`.

### Power: build cost against fuel

Every plant used to cost the same ~2.0e-6 g per watt to build, so the Solar Farm, which needs no
research and burns nothing, was strictly better than every plant that burns something, and the
fuel-free Biomass Burner was strictly better than coal and oil. Now the less a plant burns, the
more it costs to stand up, per watt of its level-1 bill: Biomass Burner 0.2 W/g, Solar Farm 0.4,
Nuclear Plant 0.8, Coal and Oil 1.2, Natural Gas 1.5, Fusion Reactor 1.6. A coal station is the
quick way to power and burns several times its own mass a day. A reactor is dearer and burns
almost nothing. The Biomass Burner is the floor under the grid (the last one cannot be
demolished, and disasters always leave one) and is priced so that it is never the cheap choice.

The Solar Farm is rated at 1 AU. `Game._insolation_at` scales it by the inverse square of its
world's distance from the Sun, with a moon lit as its planet: Mercury 6.7×, Mars 0.43×, the belt
0.13×, Jupiter 0.037×. It is applied inside `_planet_contribution` next to `solar_factor` (the
Sun's output and the shades). It is fixed per world because the orbits do not move, so the cache's
freshness test on `solar_factor` alone still sees every change. Earth is exactly 1, so a 1945
grid is untouched, and colonies past the belt run on the reactors they land with, which come
with a decade of fuel as the founders come with a decade of food. A gas giant takes no reactor, so
a colony there lands with condensers and an Orbital Habitat (`Game.COLONY_BASE`).

The Battery Bank is built from sodium-ion cells (`Battery Production`) and opens with the research
that makes them (`high_energy_density_power`). That puts it between the stores of the start and
the orbital ones: twice a Flywheel Array per tonne, half an Orbital Battery.
`verify_power_balance` pins the build-cost order, the falloff measured off the grid, and the
bank's cells and research.

### What a structure gives, and when

A capacity counts only while the structure giving it is working. This is the rule the grid and
the factories always followed, and these are the places that did not:

- **Switched off.** Storage (`_add_storage_of`), the Space Elevator's launch discount
  (`_planet_launch_mods`) and a Bunker's shelter (`_shelter_capacity`) count `active_count`
  copies, not standing ones. Counted standing, a depot idled with the Active slider shed its
  upkeep and kept its capacity.
- **Short of inputs.** A structure with a `consumption` block gives its farm, habitat and ranch
  capacity in proportion to its supply share (`_fuel_factor`, the build panel's Active bar).
  `_planet_contribution` records that part per kind (`_cached_planet_gated`), and
  `_pool_built` / `_artificial_capacity` take off `_supply_shortfall`. `_cached_planet_hab` stays
  what is standing, because it is what says a world is lived on at all (`_is_inhabited`): a
  brownout empties a habitat, it does not unlist it. Before, 2 000 Climate-Controlled Farms with
  no CO₂ added 3.75e12 to Earth's arable capacity.
- **The reserve's draws are shared.** `_draw_life_support` takes every world's `consumption` from
  the energy reserve with one ratio, after the frame's generation is in. `_consume_fuel` handles
  only the fuels held in a world's own stores.
- **A production line needs a floor.** `_process_production` gives capacity only to worlds with a
  roster (`_cached_planet_built_mc`), the worlds whose `BASE_MC` `_mc_staffing` counts against the
  workforce. Every world named by a job used to get `BASE_MC` of its own, staffed by nobody: a line
  on Luna doubled Earth's output from Earth's stores, and one on an unsettled Mercury smelted with
  no one there. `Game.production_site` answers the same question for the Production tab, which
  does not offer a line it would leave idle.
- **Habitat worlds are lived in.** An Orbital Habitat in solar orbit or over a moon houses people
  (`_artificial_capacity`), and `_system_pop_worlds()` (the home worlds plus any in-system world
  with habitat) is what the population, food and labour passes walk. Before, the Population tab
  promised such a world 9.5e8 people, migrants arrived, and nothing fed them or counted them.
  `_seat_habitat_worlds` gives a newly built one its `world_pop` entry.
- **The Disassembler does not fit a moon** (`_fits_body`). Its bill is the body's binding energy
  from `PlanetData`, which has no moons, so a moon came apart for nothing, and every moon shares
  one generic crust of ~1.1e25 g. `_run_disassembly` skips a moon even if an old save has one there.

**The Matter pool and its cap.** `resources["minerals"]` is the mass in the solar system's stores
(`_solar_matter_total`, re-derived on load). Colony stores are not in it, because the cap is
built from solar-system depots. Only `_add_stockpile` and `_deduct_stockpile` on a solar store
move it (`_is_solar_store`). The pool is no longer clamped, since clamping the readout was all the
cap ever did. Instead `_enforce_matter_cap` takes back what the frame **dug** (mines, condensers,
disassembly, lifted hydrogen, noted by `_note_dug`) and still holds, when the stores end the frame
over the cap. A frame that filled part-way through loses only what came after it filled. The rest
is never cut: stock held before the frame, production output (a farm's harvest included) and
arriving cargo. So a full store stops the digging, and a store kept over the cap by its harvest
shows that on the top bar. Cutting the harvest was tried and dropped. A run of day-long frames
filled by spring and lost most of the year's surplus, which a single year-long frame kept.

**Net energy is what the reserve sees.** `net_energy_w()` is generation less life support,
production lines' `energy` inputs, star lifting, core mixing and disassembly, and it is what
the top bar shows. Leaving out the habitat draws made the bar show a 0.4 TW surplus the reserve
never got.

**Starvation is a share, not a rate.** `_consume_food` kills `pop · unfed · (1 − e^(−k·dd/365.25))`,
the closed form for a constant shortfall. It never exceeds the unfed share and it composes across
frames. It used to be `pop · (1 − e^(−k·unfed·dd/365.25))`, which overshoots in a long frame:
a year-long frame of a 4 % shortfall killed a quarter of the world, and a 1e9× frame everyone,
where day-long frames lost the 4 %. `verify_econ_audit` checks both.

### Policies: the page is the specification

`politics_data.gd` holds the twelve policies and every formula they feed — `science_mult`,
`compute_mult`, `minerals_mult`, `energy_mult`, `pop_growth_mult`, `pop_capacity_mult`,
`life_expectancy_bonus`, `co2_mult`, `ai_autonomy`, `existential_risk`. `Game` applies them and
the politics page displays them, so the description a player reads is the only account they get
of what a slider does.

Which makes the description part of the simulation, and it has to hold in both directions.
**Tax Rate said that high rates "stifle compute" and `compute_mult` never read `tax_rate`** — a
promise the arithmetic had not kept for as long as the policy had existed. It reads it now, at the
same ±0.03 per 10 points as the population term and neutral at the same 30%, so a default run is
unchanged and what the fix adds is reach: a command economy digs hard and thinks slowly, and a
tax-free one is the reverse. The other direction is an effect nobody was told about, which is
worse, because a player cannot even disagree with it.

`verify_policy_effects` asserts both. `PROMISES` pairs a phrase that is really in a description
with the output that phrase claims, and measures the direction between the policy's two ends;
`REACH` pins the whole set of outputs each policy moves, so a new term in a formula fails until it
is either declared there or described on the page. Mentioning an output is not promising one —
Research Budget opens "Compute directed to structured science" and moves science and matter only —
which is why the promises are a curated list of phrases rather than a scan for keywords.

**Arms Control** is the newest, and it was added to fill two holes rather than to add a dial.
`means = military_spending + _nuclear_proliferation()`, and proliferation is the civilian fission
fleet: a civilisation that built reactors for their clean, dense energy carried war risk it could
not lower at any military budget short of tearing the fleet down. And `_arms_strain`, the
standoff's compounding carry, had no counter-move at all — spending moves the pressure a check
*adds*, never how much of the last one is still there. Safeguards reach both: `ARMS_SAFEGUARD_CUT`
(0.70) of the latent arsenal, and `ARMS_STRAIN_RELIEF` (0.60) of the carry.

It is paid for in matter and in the research the arms race was producing — the science term is
written against Military Spending's own bonus, so it cancels that spillover exactly rather than
taxing science in general, and costs nothing at a zero budget. Which is what keeps it from being a
smaller budget in a different hat: cutting the budget lowers *tension*, which safeguards do not
touch, and refunds the matter; safeguards cut the *latent* arsenal, which the budget does not
touch. For a reactor-heavy civilisation at the default budget safeguards are the better of the two
at the same price in science, and for one with no reactors they do nothing at all, so the decision
is settled by how the civilisation makes its power. `means` is also clamped at 1.0, so a full
military budget saturates it alone and safeguards are worth most to a civilisation that is not
itself armed; the description says the policy covers the fuel cycle and not the declared arsenal,
and `verify_arms_control` pins that limit rather than apologising for it.

**Social Welfare was cut.** It raised population growth and capacity in natalism's 2:1 ratio,
added life expectancy on healthcare's matter-funded terms, and charged nothing those two did not
charge already: there was nothing it could be asked that could not be asked elsewhere, so it spent
a row of the page on a decision made twice. The reachable envelope went with it — growth
1.69× → 1.49×, life +33 → +25 years, capacity 1.30× → 1.20× — and the default run is leaner on
people and richer on matter by the 15% the slider used to sit at. Saves carrying it load fine: the
policy loader copies only keys that still exist, which is how the retired space policies left too.

### The cluster shell is streamed

Clusters are generated **per tile**, deterministically from the galaxy seed and the tile's own
axial coordinates. The loaded **shell** is a sphere of `CLUSTER_SHELL_LY` (3 000 ly: half the
slab, the largest sphere the disc holds) about the seed of the cluster Sol is in, cut from the
tiles it reaches (`_ensure_shell`). It used to be every cluster in Sol's tile and the six
bordering it, which drew as a rounded hexagon from above and a slab edge-on, 4 300–5 600 ly
across the plane and 3 000 out of it.

The shell follows Sol: `Game` calls `StarMapPanel.set_cluster_origin(SolarSystem.sol_position())`
from `_run_star_thrust()`, and when the Shkadov thruster carries the star into another cluster
the sphere re-centres on that cluster's seed. The tiles held are those within
`CLUSTER_SHELL_LY + SHELL_SLACK_LY` of Sol (`tiles_within()`; the slack covers the seed not being
Sol); the rest are evicted, and a tile regenerates identically if it is ever reached again, so
leaving and returning is free of consequence. The list is cut from the reached tiles in sorted
order, so it is a function of the centre alone. Carried out of the disc, Sol has an empty shell
and no focus, and that empty shell is not rebuilt tick after tick.

**The clusters are smaller.** `CLUSTER_COUNT` is 5 400 seeds a tile, 4.5× the 1 200 the patch
had, which puts the same ~8 300 clusters in the sphere that the patch held: each owns 1/4.5 of
the volume and is 0.6× as wide, and the home cell reaches 210–245 ly where it reached 340–390.
Every tile the sphere touches is generated whole — a tile is one random sequence, and stopping it
at the sphere would make what is kept depend on where Sol is — so a cold shell is seven tiles,
38 000 seeds, for the 8 300 kept.

**A save keeps its density.** `"cluster_count"` is saved, and a save without it loads at
`CLUSTER_COUNT_V1` (`set_cluster_count`, before `set_galaxy_seed`). Density moves every cluster
and resizes the home cell, which decides which real stars are home ground, so an old save at the
new density would find its colonies and probes named after places that had moved or gone.
The sandbox save writes today's `CLUSTER_COUNT`, as a new game sets it; without the key it loaded
as an old save, at the old density. `verify_cluster_density` pins positions the old generator gave. Game's cache of clusters found by
name beyond the shell (`_far_cluster_tiles`) is keyed on the density as well as the seed.

`tile_of()` / `tile_center()` / `tile_neighbours()` live in `StarMapPanel` and `Game` delegates
to them, so the cluster shell and the statistical region grid cannot drift out of alignment —
the test checks them against `Game._region_id()` across the grid.

**Two tiers of detail.** Only Sol's own cell and the cells bordering it are carved into exact
polyhedra; the rest of the shell is drawn as batched points. That is not cosmetic — carving the
whole patch measured **9.8 s per border crossing**, against 129 ms for the focus. The bordering
set is free to compute: `_carve_cell` already reports which rivals actually bound a cell, and
those *are* the Voronoi neighbours.

**The hot path is one distance test.** `set_cluster_origin()` runs on every tick the thruster
moves. Inside `_focus_safe_r` — half the distance from Sol's seed to its nearest rival — nothing
can have changed, so it returns immediately. Past it, the full check is 8 300 distances, and a
crossing re-centres the shell and re-carves the focus: 44 ms, which would otherwise have been
paid every frame.

**The focus is carved against the seeds near it.** `_carve_local` hands the carve only the seeds
within `CARVE_LOCAL_SPACINGS` (6) mean spacings of Sol's seed, about 900 of the 8 300. That is
exact, not an approximation: a rival's bisector lies half way to it, so once a cell reaches R
from its seed no seed further than 2R can cut it, and a cell that does not fit inside the near
set with that margin is carved against the whole shell instead. Carving every focus cell against
the whole shell was 100 ms of each crossing. `verify_cluster_streaming` compares every focus
cell with a full carve.

**Cluster names are tile-addressed** (`"Cluster -8:4-042"`). A bare running index means nothing
once more than one tile exists, and the name is what saves bind to. The old `"Cluster C-042"`
series cannot be generated any more and is dropped on load by `Game._drop_unknown_clusters()` —
matched on that exact prefix, not on "whatever is not currently loaded", because a cluster in an
unloaded tile is still real and the save round-trip audits put their own keys in those
dictionaries.

**Three things that cost real time and are easy to reintroduce:**

- `in_sol_cell()` is called once per star by the generator. It must test only the half-spaces
  that *bound* the home cell (about 15), not every seed in the patch. Testing 6 000 stars
  against 16 800 seeds is 100 M operations and was most of a 22-second scene load. Those
  half-spaces are carved once per galaxy from the **home tile's** seeds (`_ensure_home_cell`),
  not from the loaded patch: two tiles out the home tile is evicted, and a cell derived from the
  patch then vanished and `in_sol_cell()` held everywhere.
- Nothing may generate before `set_galaxy_seed()`. Panels are built before `start_new_game()`
  picks the seed, and whatever asked first built the entire patch against seed 0, which was then
  discarded and rebuilt — 14 tiles' work for a 7-tile patch.
- `Game`'s `_star_lookup` reads two indices that change at different rates. Stars come from
  `StarMapPanel.name_index()`, which `all_stars()` refills with the catalogue, so it is never stale
  and Game keeps no copy. Clusters are indexed in Game (`_cluster_index`) and rebuilt only when
  `patch_version()` moves; a new seed or a load forces it, because the patch is regenerated lazily
  and its version has not moved yet. Game used to index both together, keyed on the catalogue
  version too, and re-indexed sixteen thousand clusters every time a star formed. A cluster wins
  a name it shares with a star. Loops that look up thousands of stars in one tick call
  `_ensure_star_index()` once and then `_indexed_pos()`, which skips the per-call freshness check
  and must not be used across anything that changes the catalogue. A name the index misses falls back to `all_stars_full()` (the home field and its newborns, out of
  range or not), then the chunk generator, then the cluster's own tile regenerated through
  `tile_clusters()` — so a colony or a flight keeps its position after Sol has left it behind.

**Tiles are generated in parallel.** `_generate_tile()` is a pure function of the tile and the
galaxy seed — its own `RandomNumberGenerator`, constants, and the galactic basis — so the tiles a
shell is missing go to `WorkerThreadPool` together, as a **high-priority** group: a low-priority
group gets about a third of the pool, which ran seven tiles three at a time (388 ms against 229).
The sampler's neighbour test is a flat grid of separation-sized cells, threaded as linked lists
through packed arrays; a dictionary of `Vector3i` buckets, which copied a bucket on every insert,
was half of a tile's 260 ms. The darts kept are exactly the same either way. The basis is a lazy cache and is warmed on
the main thread first, which is the one piece of shared state a worker reads.
`verify_tile_threads` pins the whole claim: five cold parallel builds, one of them with the basis
cache deliberately emptied, each compared cluster-for-cluster **in order** against a serial build.
Order matters as much as content — the index into the shell is identity for the focus set, and
names are what saves and the star map's selection bind to (the selection is re-found by name
whenever the catalogue or the shell is rebuilt).

**The sampler was jamming.** Seeds are placed by random sequential adsorption with a minimum
separation of `CLUSTER_SEP_FRAC` × the mean spacing, and at 0.86 that sat near the jamming limit:
the last tenth of the seeds cost 58 % of all the darts. Stepping back to 0.80 is four times
cheaper for a nearest-neighbour spread of 0.070 against 0.055 — both far below the 0.52 of seeds
thrown with no separation at all, so the cells stay as even as `mean_vol` needs. The table in the
constant's own comment has the measured curve.

Together, a cold seven-tile patch went from **875 ms to 186 ms** (144 ms of generation plus the
42 ms carve) and scene load from 2 659 ms to 1 989 ms. Deferring the six bordering tiles to a
later frame was the original plan and is no longer worth its ordering risk: clusters are now a
tenth of the load, and the home cell that `in_sol_cell()` filters the catalogue against would
have had to be re-derived as tiles arrived.

`CLUSTER_COUNT` (seeds per tile) is the knob for cluster size, and its cost is scene load, since
the shell is built from seven whole tiles: at 5 400 a cold shell builds in about 280 ms (230 of it
generation), against 186 ms for the 1 200-seed patch. Turning it also needs a new
`CLUSTER_COUNT_V1`-style key so saves keep the density they were made at.

### What the star map draws, and when

`StarMapPanel._draw()` is the most expensive frame in the game: about 8 300 clusters and several
thousand stars, and it redraws **continuously while the simulation runs**, because `Game` pushes mission
progress and the energy readout every simulated day with the map open and each push queues a
redraw. Three things keep it affordable, and all three are easy to undo by accident.

**Every star is one sprite, and it is baked to be sharp.** A star body is a pre-baked radial
sprite tinted by the star's colour (`_star_texture()`), plus a white core sprite for hot stars.
It is 512 px with mipmaps, sampled through a `CanvasTexture` whose own filter is
`LINEAR_WITH_MIPMAPS`: the largest star the map draws is a quad about 450 px wide, drawn from it
about 1:1, and a star a dozen pixels wide reads a pre-filtered copy at its size. It was 64 px
without mipmaps, which stretched the largest seven times and stepped the rims of the smallest.
The filter is the texture's, not the panel's, so text and lines are untouched. Both sprites are
baked in `_ready()`, one quadrant mirrored into four straight into the image bytes (about 120 ms
for the pair, inside the scene load). `verify_star_sprite`.

**Visibility is decided before any transform.** `_rel()` rotates into the galactic basis and
remaps onto the log radial scale; `_detail_alpha()` only ever wanted the *length* of that
result, which is `_display_radius()` of the plain distance. Testing first and transforming after
is worth a third of a rebuild at a deep zoom, where nothing in the shell is visible at all.

**Budgets are distance CUTS, not orderings.** `_refresh_lod_cuts()` keeps the K-th nearest
distance for the star-body budget and the cluster-glyph budget; `rank >= BUDGET` is a question
about a threshold, and the K-th nearest distance answers it without a sort. It is guarded by a
tolerance of 1 % of the cut, not by equality on the reference point — the reference is locked to
Sol, and under a Shkadov thruster Sol moves every frame.

**The cluster sort is cached per VIEW.** Which clusters are glyphs and where the rest land in the
batched point cloud is a function of the frame origin, the zoom, the two view angles and the
panel size — nothing the simulation touches. `_cl_pts` / `_cl_pt_col` / `_cl_glyph_idx` are held
across frames and rebuilt only when one of those moves, behind a `_cluster_pt_tol()` tolerance
derived from half a pixel of positional error (so it tightens as the player zooms in). Measured
at 1600×900 with the patch at 8 401 clusters, over frames that each force a redraw:

| Zoom | Sorted every frame | Cached |
|---|---|---|
| 1 | 52.2 ms | 26.9 ms |
| 3 | 56.8 ms | 29.3 ms |
| 8 | 46.7 ms | 25.0 ms |
| 40 | 16.3 ms | 9.6 ms |

Two things the cache depends on and would silently break without:

- `_focus_version` is bumped by `_build_cluster_cells()`, **not** derived from
  `_patch_version` — crossing a cluster border inside one tile recarves the focus set without
  changing the shell, and the focus set is exactly what decides who gets a glyph.
- Colonisation reaches the cache as `_colonized.size()`. The colour of a settled cluster is baked
  into the point cloud, and a count is the only O(1) way to notice it changed. The glyph tier
  re-derives its colours every frame, so the neighbourhood the player is actually reading is
  never stale; a colony lost and another gained between two frames would leave one 1-pixel point
  the wrong colour until the view next moves.

### The production cache

`_recompute_production_cache()` turns the building rosters into the raw sums the per-frame
`_combine_production()` reads. It is the most-called expensive function in the game: a build, a
demolish, a switch, a research unlock or any panel read forces it, several times a second under
automation. Two things keep it off the critical path, and one of them was 81 % of it.

**Everything is worked per building KIND, never per standing structure.** A world holds thousands
of structures and nine kinds of them, so the roster is tallied once and every definition lookup
happens once per kind. The main sweep already did this; `_compute_storage_caps()` did not, and it
walks the same rosters — two dictionary lookups, a default-dictionary allocation and a loop setup
per building, to answer a question about its type. Fixing that alone took the rebuild from
**11.6 ms to 2.8 ms** at 13 327 buildings, and 46.7 ms to 10.3 ms at 53 308. It now takes the
sweep's own tally as an argument rather than reading `_cached_planet_counts`, because the rebuild
calls it while still marked dirty.

**Each world's contribution is cached** (`_prod_planet`, built by `_planet_contribution()`). A
build moves one world and leaves the sum over all the others untouched, so `_mark_prod_dirty()`
takes the world that changed. At a fixed 53 308 buildings, one world dirty:

| Worlds | One world dirty | Every world |
|---|---|---|
| 1 | 10.7 ms | 9.9 ms |
| 4 | 3.4 ms | 10.4 ms |
| 12 | 1.1 ms | 10.5 ms |
| 20 | 0.8 ms | 11.1 ms |

One world is no gain, by construction — the world that moved *is* the whole roster. The saving
is the world count, which is what "re-sum only the one that moved" means.

**An unnamed planet means every world, and that is always correct.** Passing a name is an
optimisation; the rosters are mutated in sixteen places and a scheme where forgetting one gave a
wrong number rather than a slower rebuild would not be worth having. Two backstops enforce that:

- **Roster length and identity.** A record keeps the list it was counted from and that list's
  length, and is trusted only while the world still holds that same list at that length — O(1)
  (`_rec_is_roster()`). An append or removal that never announced itself changes the length; a
  roster replaced wholesale changes the list, length or no. `load_game` does the second to every
  world and reads the swarm count long before it marks anything dirty.
- **The solar factor** (luminosity × insolation) is stored with each record and compared against
  the live one to `PROD_SOLAR_TOL`. Collectors are rated against the light that reaches them, and
  that moves for reasons that are not any world's roster: the Sun brightens on its own, and star
  shades dim every world at once while being a roster change on `"sun"` alone. A century of
  brightening is inside the tolerance and costs nothing; 200 Myr, or a shade, re-rates everything.
  A shade does it in the rebuild that counts it: `_sync_star_shades()` runs at the end, and when
  it moves the insolation the rebuild runs once more. The light also drifts with no roster change
  at all (ageing, lifting, husbandry), so `_get_total_production()` marks the cache dirty once
  the factor has moved `SOLAR_DRIFT_TOL` (0.1 %) since the last rebuild. A record whose only
  staleness is the light keeps its tally and redoes the per-kind pass, so that rebuild costs per
  kind, not per structure: 1.2 ms on the sandbox's 37 671 structures, against 8.4 ms for a
  recount. The swarm's power is rated in the same rebuild (`_bld_swarm`), and the grid and the
  link both read that one figure. The off-world fuel-burning plants are not: how well they are
  fed changes with no rebuild, so `_consume_fuel` re-derives their share of `_off_world_energy`
  every tick, and the link is offered what they make now.

**A sum over a roster goes through `_planet_tally()`, never through the roster.** It hands back
the cache's per-kind counts when the cache is clean and counts the list itself when it is dirty,
so it is right either way and cheap whenever it can be. Clean means the backstops below pass too:
a stale tally is a wrong grid and a wrong sky, not a slow frame. The 1945 sandbox ran at 27 fps from the
moment it was unpaused because three things on the Sun did not use it. The swarm is built
arrays there, and the Sun holds 4 072 structures, so `_swarm_built()` walking them entry by
entry cost 2.5 ms. `_swarm_power()` needs that count and `_combine_production()` needs the
power, and every read of compute or production goes through `_combine_production()`: about a
dozen walks a frame, 30 ms of a 37 ms frame. The star lifters and core mixers
(`_sun_structure_total()`) built their own tallies a frame each, another 1.8 ms. The rebuild
also counted the Sun once more on every rebuild, whichever world had changed, because it read
the swarm's power before clearing `_prod_dirty`, and that flag is what `_planet_tally()` checks.
Its game slice is now 2.8 ms against a new game's 0.8, and the frame went from 37 ms to 7.
`verify_swarm_cost` grows the Sun tenfold and checks that none of the three costs move.

`_cached_planet_stats` and `_cached_planet_counts` publish the cache's **own** dictionaries, not
copies. Every reader is read-only today and `verify_prod_cache` says so, so a future writer finds
out there rather than through a slowly drifting figure.

### One line per recipe per world

A recipe already in production on a world is **greyed in the picker** and cannot be started
there again until it is taken off the list. Two copies was never two production lines — it was
one recipe listed twice, each with its own rate slider, competing for the same inputs.

**Per world, not globally**: the same recipe running on Mars says nothing about whether Earth
may start it, and `_recipe_running_here()` tests the active body's jobs by recipe *name*,
because that is what a job carries.

`_refresh_recipe_availability()` is called from every point the job set or the active world can
change — `_populate_recipes` (a research unlock), `_rebuild_job_list` (which covers a load, a
planet switch and a removal), and `_on_add_pressed`. It also moves the selection off a recipe
that has just gone into production, because the common gesture is "add this, now add the next
thing" and leaving the picker parked behind a dead button is worse than moving it.

**`_on_add_pressed` enforces it too**, not just the menu. The greying is what the player sees,
but that function is the one path that creates a job, and a popup built before the last change
must not be able to get a second copy past it.

### Microchip grades

Three fabrication processes, each gated deeper in the tree, each a step closer to what
thermodynamics allows a computer to be:

| Grade | Research | Physics |
|---|---|---|
| 1 | `microprocessors` | photolithographic CMOS — a logic transition dumps its charge to ground, ~10⁵ kT wasted per operation |
| 2 | `adiabatic_logic` | charge recovered rather than dumped, approaching the Landauer bound of *kT* ln 2 — the floor for **erasing** one bit |
| 3 | `reversible_computing` | nothing is erased, so that bound does not apply; dissipation is set by how hard the machine is driven and what error correction costs |

**Grade 3 is deliberately not a physical limit**, because a fabricated chip cannot reach one.
Margolus–Levitin bounds operations per joule-second and Bremermann bounds a mass of matter, both
many orders beyond any lithographic device, and reversible logic buys its low dissipation by
running slowly. Grade 3 is the last rung physics leaves for something still recognisably a chip.

`Game.chip_grade()` is the deepest process known — order of research does not matter, only
depth.

**Each grade is its own item**, fabricated by its own recipe: `Microchip`, `AdiabaticChip`,
`ReversibleChip` (`CompoundData`). The research alone buys nothing; reaching a rung costs a
production line.

`BuildingData.LEVEL_CHIP` is what makes them matter. `_scaled()` **substitutes** the chip in a
generated tier's cost, so a structure whose level-1 bill lists `Microchip` needs
`AdiabaticChip` at tier II and `ReversibleChip` at tier III — the bill keeps its shape, and the
tier simply cannot be built out of the previous generation's electronics. Buildings that never
needed chips (a concrete mine) are untouched at every tier.

So the efficiency a better process buys arrives as **the output multiplier of the tier it lets
you build**: an Orbital Compute Core III produces 3.5² the compute of a level-1 core and cannot exist
without reversible chips, which makes reversible logic worth ~12× on that line.

There is deliberately **no global multiplier** from the grade on top of that. There was one
briefly, and once the chips became items gating the tiers it counted the same progression twice
— and worse, it paid out from the research alone, before a single better chip had been
fabricated, which is the opposite of the point.

No grade becomes dead data: the base chip is still what rockets, robots, satellites, missiles
and von Neumann probes are assembled from after reversible logic is in hand, so the first
fabrication line never stops being worth running.

### Repeatable research

Most nodes are one discovery. Some are a line of work that keeps paying, and carry a
`max_level` above 1 — set from `ResearchTreeData.LEVELS`, which is the whole cost of making
another line repeatable. Each pass costs `level_cost_growth` (default 2.0) times the one before
it and adds its boosts again, linearly, so the fifth pass of a five-level node costs sixteen
times the first for the same increment. That curve, not a cap, is what decides when pushing a
line further stops being worth the science. Only boost-granting nodes are listed, because a
boost is the one thing a second pass can meaningfully add.

**"Known" is the level, not the state.** `ResearchNode.is_known()` is `level >= 1`, and
`ResearchTree.is_unlocked()` reads it. This is load-bearing rather than tidy: starting a second
pass puts the node into `RESEARCHING`, so if the gates read the state instead, beginning an
upgrade would close everything the node had opened — boosts to zero, dependents re-locked,
buildings gone from the build panel until it finished. `cancel_research()` returns a part-done
upgrade to `UNLOCKED` rather than `AVAILABLE` for the same reason, and
`_refresh_single_availability()` never reconsiders a node that is known.

`tier` on a node is unrelated: that is DEPTH along the prerequisite chain — the longest path
from a root, settled in topological order by `load_tree()` — and the encyclopedia's "tier N" is
what reads it. The cost surcharge is keyed on the same depth as laid out (the node's column,
`position.x`, in `ResearchTreeData`). The two axes share no vocabulary in the code deliberately.

Levels are saved. A save written before they existed carries no `level`, and every node it
records as unlocked was taken exactly once — so `load_state()` reads the state as the level, and
an old save loads with every repeatable line sitting at its first pass.

Availability is not. `LOCKED` and `AVAILABLE` follow from the prerequisites, so `load_state()`
works them out again instead of trusting the file, which goes stale whenever the tree changes
under a save. A first pass found running without its prerequisites is stopped and put back at
the head of the queue, where the queue's usual rule keeps it only if what it needs is planned.

`cost_shown()` rather than `cost_for_next_level()` is what the UI prints: on a maxed line the
latter names a pass that cannot be bought, and on an ordinary unlocked node it is double what
the node actually cost.

**Three pools and one inventory.** `ResearchTree.resources` holds the global `energy`,
`minerals`, `science`; `Game.compound_inventory[world]` holds per-world compounds. `_get_stockpile`
reads either, which is why a building cost can mix `energy` with `Steel`.

**The population worklist is dealt, not filtered.** `_update_population` walks
`_pop_system` (the solar-system worlds, every tick) plus one of `_pop_parts` (the interstellar
colonies, dealt into `POP_SLICES` hands). It used to iterate `world_pop` itself and `continue`
past seven entries in eight. `_ensure_pop_parts` re-deals once a cycle, and at once whenever the
roster changes size — so a colony arriving is picked up immediately, while a change that keeps
the size equal waits for the cycle boundary, which is the same tolerance the slice already had.
`verify_population_slice` asserts the partition is exactly the roster, with nothing dealt twice
and nothing left out: a colony missing from it is a colony that never grows again.

Measured at 15 000 colonies, per frame: **17.3 ms → 9.0 ms**. The two halves were not what they
looked like — the eager default above was 5.4 ms of it and the dealt worklist 2.9 ms. What is
left is genuine arithmetic over the 1 875 worlds a frame actually owes, plus ~1.1 ms amortised
for the re-deal. `POP_SLICES` is the remaining lever, and it trades frame cost against how often
a colony is visited.

**Production** is recomputed only when dirty (`_mark_prod_dirty()` →
`_recompute_production_cache()`), then combined per frame in `_combine_production()`. Note the
ordering trap inside the recompute: it clears `_prod_dirty` at the END, and anything called
before that which asks for a building count will recurse.

Construction is work over time: `_building_work()` against the world's Manufacturing Capacity,
which is `BASE_MC` plus factories (and, off-world, an Orbital Construction Station).

### Naming a save

Saving already worked and had nothing to say. The pause menu's Save button called `save_game()`
with no path, which fell through to `user://saves/default.json` — so every run that had not been
*loaded* from a named slot overwrote the same file, there was no way to keep two games, and no
way to tell which one you were in.

`save_dialog.gd` asks for a name. **Game is the authority**, as for every other panel here: the
dialog emits `save_requested`, Game decides the path, writes, and hands back a result through
`set_result`, so what the player is told and what is on disk cannot disagree. A failure leaves
the dialog **open**, because the player's next move is to try another name.

**The sanitiser is shared on purpose.** `SaveDialog.sanitise()` strips the same three characters
`StartMenu` strips, and `verify_named_saves` asserts the two produce the same path for the same
name — if they ever drift, a save made in game is one the menu cannot find.

**Saving names the run.** On success `GameSession.current_save_path` becomes that slot, so the
next save goes there rather than back to `default.json`, and the name field opens pre-filled
with it. An unnamed run is offered its year instead ("Humanity 2187"), which is the one fact
that tells two saves of the same game apart.

**A new run is unnamed.** `start_new_game()` clears the slot, because the path lives in an
autoload and otherwise outlives the run it named: a game begun after loading "Alpha" autosaved
over Alpha. Every way a run begins goes through that function — the setup screen, the game-over
restart, and a load that failed, which starts a new run rather than leaving a scene with none.
A run loaded from the sandbox slot is unnamed too, since the start menu rewrites that file.

**A new run sets again everything a load sets.** A load that fails partway has already written
part of the saved run into the scene, and `_ready` starts the new run on that same scene, so a
field `start_new_game()` left alone was the saved run's: its achievements, record population,
the clusters its neighbours held, what the alliance owed, its colonies' telescope reach.
`verify_audit3_saves` puts a probe in every field of the save table and holds the function to
clearing each one, so a field added to the table without a reset here fails it.

Two smaller things `save_game()` gained, because a player-facing button needs them and a test
that can look at the disk itself did not: it **creates the save directory** (on a fresh install
`user://saves` does not exist, and `FileAccess.open(WRITE)` into a missing directory fails
silently), and it **returns whether the file was written**.

### Saves

`save_schema.gd` holds one row per key in the save file, and both directions are generated from
it: `SaveSchema.encode()` on the way out, `decode()` on the way back. A field that is only a value
is one line in `FIELDS` and needs no code at either end.

Fields that need more than a value copied — a rename migration, a fallback for older saves, a UI
rebuild — are still written by hand in `Game.gd`, but they are **listed in the table anyway** with
`custom = true`, so the table stays a complete inventory of the file. `tests/audit_schema.gd`
holds `Game.gd` to it in both directions, and round-trips every plain field through a real save.

Forward compatibility is per-field defaults: a file written before a field existed simply has no
entry and gets the default. `tests/fixtures/` holds four genuine saves from earlier in development
(29 to 64 keys against today's 109, none with a version stamp) and `audit_oldsaves.gd` loads and
runs each one. `save_version` is stamped on every new save and nothing reads it yet — it exists so
that the day a field has to *change* meaning rather than merely appear, there is something to
branch on, which defaults alone can never express.

**A bad value costs that value alone.** JSON writes a NaN as `null`, and a hand-edited or
truncated file can hold anything; `float(null)` and a number cast to a `Dictionary` are script
errors, and one of them used to abandon `load_game` halfway, after which `_ready` started a 1945
run and the save was gone for one figure. The codecs give a value of the wrong sort the field's
default and leave a map's bad entry out, and the hand-written fields read their numbers through
`SaveSchema.num()`, `whole()` and `flag()` and check a record is one before using it, so they
do the same. The research tree's and the statistics graph's own loaders skip a bad node or series
and load the rest.

**Keys are written in the run's order, not sorted.** A load rebuilds every map in the file's
order, and the order is part of the run: the year-keyed rolls pick a star by its index in
`star_factions` and `star_polity`, and the sliced passes walk their lists by index. A sorted file
named a different star for most of those picks after a load. Written unsorted, a load continues
as the run would have, and saving a loaded run writes the same file again. The cursors of the
sliced passes (allegiance, colony economy, lineages, the swarm's resume pass) are saved for the
same reason, and put back inside their lists on load; unsaved, a load started each at the top
and the colonies visited just before the save were credited a second sweep at once. Every save
written before this is sorted, so the evolution tree is not replayed in the file's order but
parents first (`EvolutionTreeUI.add_planet_variants`): from a sorted file the asteroid belt came
before Earth and its lineage was hung off the baseline instead of Earth's.

---

## 4. The solar system

`planet.gd` draws and moves each body: Kepler orbits, cosmetic moons, rings, orbit lines, and
`INFRA_LANES` — one ring per orbital structure type, with the instance count polled from the
roster. `asteroid_belt.gd` extends it, and `kuiper_belt.gd` extends that. `init_planets.gd` adds
both belts and draws the Dyson swarm.

**The Dyson swarm is a Walker star.** Its geometry is `DysonSwarm`'s (`dyson_swarm.gd`), and
`Game` and `init_planets.gd` both read it. They used to keep a copy each, marked KEEP IN SYNC.
- **The rings.** 26 rings pass through one axis in the ecliptic, X, spread evenly through half a
  turn about it, so together they wrap the star and cross only at the axis's two ends. Each holds
  45 panels, phased half a slot on from the ring beside it (Walker phasing 13), so the cap is
  1 170.
- **The fill order.** Each ring fills before the next (`plane_order`). The first stands at right
  angles to the ecliptic. Each later ring is the one furthest in tilt from those placed and from
  the ecliptic, so the swarm spreads first and then closes in on the ecliptic from both sides. The
  ecliptic ring, between the star and the planets, is the last.
- **The radii.** Every ring is at its own radius, 0.10 to 0.12 AU, 0.023 world units apart. That
  is more than a flat top-level panel's corners rise off its ring, so no two rings meet where they
  cross. The first ring is innermost, and the rest go outward alternately either side of it in
  tilt (`radius_rank`). So rings that lie side by side are never more than two steps apart, and a
  closed shell seen from outside shows no gaps from the parallax between them. The ecliptic ring
  is outermost.
- **Levels are sizes.** Each level of the Swarm Collector Array is `LEVEL_OUTPUT_MULT` times the
  area of the one below, and `_swarm_power()` prices each panel by that area, as any tier's output
  is scaled. The tiers used to cost three and nine times as much and collect what level I did.
  The top level is exactly as wide as its slot (`closed_side`), so a ring of them is closed. With
  45 slots against 26 rings, a closed ring is a sixth wider than the gap to the next where that
  gap is widest, so a closed swarm covers every direction from the star with room to spare.
- **The biggest panels go first.** `Game.swarm_panel_levels()` counts the panels by level,
  launched ones as level I, and the biggest take the first slots (`level_of_index`). The renderer
  draws them so, and `_swarm_power()` places them so. As arrays are levelled up, the rings close
  one at a time, in the order they filled. A panel's face is scaled to its level and grows with
  the ring as the Sun swells, so a closed ring stays closed. Its thickness stays the model's.
- **Delivery craft.** A berth can be anywhere up to the poles. A delivery craft climbs to the
  berth's latitude round the Sun, so its distance from the Sun still falls monotonically to the
  lane's (`satellite._lane_point`). It used to rise by the berth's height on top of that
  distance, and ended 0.85 units from a berth on a polar ring.

**The swarm casts a shade.** The lamps that light the scene stand on the Sun's surface, inside
the swarm and either side of the ecliptic, so a real shadow from them could never be complete: a
lamp above the ecliptic shines past a closed ecliptic ring. So the shade is worked out in the
shaders, by direction from the star (`swarm_shade.gdshaderinc`). Each ring with panels on it is a
band about its plane, as wide as its widest panel seen from the star, at its radius, that lets
through 1 − its coverage. A point beyond a ring's radius and inside its band gets that share of
the light, multiplied over every ring it is behind; nothing inside the swarm is shaded. A
closed swarm stops it in every direction. The shade is the time average, at any speed.

`init_planets._sync_swarm_shade` pushes the rings when the panels are recounted, the Sun swells or
the system moves, and `SwarmShade` hands them to every material that has asked: the planets', the
moons' (all on the surface shader now, the untextured ones on a white texel), the gas giants'
rings (`planet_ring.gdshader`), the belts' rocks (`rock_surface.gdshader`) and the blur rings.
`SwarmShade.transmission` is the same sum on the CPU, for tests. The structures drawn one by one
round a body are StandardMaterial3Ds, with their own maps, and are not in it; a lane of them is
once it is a ring, which is at the speeds a swarm is built at. `verify_blur_physical`.

**Two belts, one class.** The Kuiper belt is the main belt's kind of world past Neptune: the
"belt" body type, so every building rule, the launch lists, colony founding and the build panel
treat it as they treat the main belt. `AsteroidBelt` holds what differs between the two in
instance fields: `body_id`, the band (`inner_au`/`outer_au`), `rock_count`, `lane_margin_au`,
`rock_seed` and `rocks_extent`. Its `_init` sets them to the main belt's constants, and
`KuiperBelt._init` sets its own. How each rock is rolled is a set of hooks: `_sample_semi_major`,
`_sample_eccentricity`, `_sample_inclination`, `_sample_size` and `_asteroid_tint`. They are
called in the order the old inline code drew them, so the main belt's sequence, and so its rocks,
are unchanged.

`KuiperBelt` rolls its rocks as the real belt's populations. `_sample_semi_major` picks a
population and records it in `_pops`, and the later hooks for the same rock read it:
- Plutinos at Neptune's 3:2 resonance, 39.4 AU;
- twotinos at the 2:1, 47.8 AU;
- a thin, near-circular, very red cold classical disc from 42.4 to 47 AU;
- a hot population at 40–48 AU tilted up to 25°.

Unlike the main belt's Kirkwood gaps, the resonances here are where the bodies crowd. The band is
36–50 AU and the hub is Quaoar, on its real orbit (`PlanetData.PLANETS["kuiper_belt"]`). As
with Ceres, the hub is not drawn.

The belt is drawn clear of Neptune. The band's inner edge, `INNER_AU`, is past Neptune's moons
and structures on the log scale. Each rock's eccentricity is capped so its perihelion stays on
or outside that edge, which holds plutinos to about e 0.08 where real ones reach 0.3. The 5:4
and 4:3 resonances lie inside the edge and are left out. Pluto is not the hub because its
perihelion is inside Neptune's orbit.

**The belts thin as they are mined.** `Game.belt_remaining_fraction(body)` is what is left of a
belt's one mineable layer, by mass (the main belt if none is named). Each belt draws that share of
its rocks (`_sync_rock_count`, polled twice a second). `impact_rate_mult()` divides the span the
gap to the next major impact is rolled in (`_impact_gap_min/max`). It is the sum of three shares:
- long-period comets from the Oort cloud, `IMPACT_COMET_SHARE − IMPACT_KUIPER_SHARE`, which
  nothing reaches;
- short-period comets fed in from the Kuiper belt, `IMPACT_KUIPER_SHARE`, times what is left of it;
- asteroids, the remaining nine tenths, times what is left of the main belt.

Every roll of the impact schedule goes through it: the strike, the forecast, a new run and a load.
So the forecast keeps naming the year the rock comes, and a run that never mines either belt keeps
exactly the schedule it had.

**Everything in solar orbit sits inside Mercury's.** The lanes span 4.79 to 8.37 world units
against a solar surface at 2.35 and Mercury's **perihelion** at 8.58 — perihelion, not the 10.47
mean, because Mercury is eccentric enough (0.21) that a band sized to the mean would be swallowed
once a year. The Dyson swarm hugs the star inside it at 3.05–3.63. The band used to run
3.01–7.99, straight through the collector shell with most of the infrastructure embedded in it.

**One structure is not in a lane at all, and has no model either:** the Shkadov Mirror stands on
the photosphere, in the gap between the star and the swarm, and is built in `planet.gd` as a
plain spherical cap. See §5.

Tightened that far, consecutive lanes are closer in radius than the structures are wide, so what
keeps them clear of one another is the angle between their orbital **planes**, stepped by the
golden angle (`INFRA_PLANE_ANGLE`) so no two consecutive lanes are alike. They were previously a
narrow random ±0.3 rad, which only worked because the lanes were a quarter of a unit apart. This
is the same trick the swarm uses to be a shell rather than a disk.

**The Sun is a build site**, not a world: `_is_body_buildable("sun")` is true once
`space_power_infrastructure` is researched. Its orbital lanes hold the swarm's support structures
and everything in §5.

**Textures** are SVG, rasterised at import to 4096×2048 and VRAM-compressed to BPTC (BC7).
`planet_surface.gdshader` computes each pixel's map coordinates from its direction rather than
the mesh's UVs — which is what stops the pole of a sphere mesh smearing — and samples them with
16× anisotropic filtering, which keeps the poles sharp where texels crowd into a small ring.

All thirteen maps together cost **139 MB** of texture memory. They were previously 2048×1024 and
*uncompressed* (12 of 13 at `compress/mode=0`, i.e. RGBA8 at 4 bytes a pixel), which cost 129 MB —
so quadrupling the pixels cost 9 MB, because the compression more than paid for it. BC7 error on
this content is under 1/255 mean even on the gas giants, where block artefacts would show worst.
The five later moon maps (Callisto, Titan, Rhea, Iapetus, Dione) add about 53 MB, and the
Uranian and Neptunian moons (Titania, Oberon, Miranda, Triton, Proteus) another 53 MB.

There used to be a runtime LOD swap (`body_texture_hires.gd`) that re-rasterised the *selected*
body at twice its imported size on a worker thread, to avoid paying for every body at 2× at once.
With the imports at 4096 that swap was producing 8192×4096 **uncompressed** textures — 171 MB per
click, more than every map in the game costs together — so it was removed. If a per-body LOD is
ever wanted again, it has to compress what it produces.

### A craft belongs to the launch board

`satellite.gd` is the dot that flies a mission: a Hohmann-style arc **struck once, at launch**,
between where the origin is and where the target will be on arrival. Four things about it are
deliberate.

**It is drawn only while the Launches panel is open.** A civilisation running standing launch
orders has craft in the air permanently; drawn whenever the solar system was, they were a dozen
wandering dots saying nothing to a player who was not looking at the launch board. Game pushes
`set_board_visible` at spawn and on the panel's `visibility_changed`, and `_sync_visibility` ANDs
it with the frozen-system rule the planets use. A scene template craft that lived under Earth and
un-hid itself on the first visibility sync is gone with it.

**The flight is aimed, not steered.** The far end of the arc used to be re-read from the target's
live position every frame. The craft did land on the planet, but the whole trajectory went round
*with* the planet, trailing along behind it for the length of the flight — so there was no plan to
show: the path on screen was where the craft happened to be pointing this frame, not where it was
going. `Planet.position_in_days` answers where a body will be instead. A Keplerian orbit is a
function of the mean anomaly and the mean anomaly advances at a constant rate per game-day, so the
lead is one Kepler solve and it is **exact** — the test runs the clock and predicts backwards over
the days the craft logged, and the two agree to the last digit. `begin_transfer` takes the lead
over the flight's *remaining* days (so a flight restored from a save leads correctly too), fixes
the arrival point, the prograde sweep and the insertion hook, and never touches them again.

**How far round it goes** is the other half of the arc, and the bearing to the arrival point
fixes it only to within whole revolutions. Aimed at the bearing alone, a four-hundred-day flight
can creep almost straight outward while the planets whirl past it — a stub, not a transfer. So
`begin_transfer` takes the revolution count that puts the sweep nearest what a body orbiting out
there actually covers in the time (the mean of the origin's and the target's own angular rates,
measured a day apart off `position_in_days`), which for a short hop is none at all. This was
invisible while the arc was re-struck every frame: the sweep was a bearing to wherever the target
had got to, and it wandered through long arcs on its way to the short one it would have ended on.

A swarm berth is led the same way: a lane turns by a constant angle per game-day, and it goes
round in about eleven, so over a long flight the lead is most of the point. The one destination
that cannot be led is a **planet's** orbital lane berth — those turn on a wall-clock delta scaled
by the speed tier (`Planet._update_infra`), not on the calendar, so there is no answer to "where
will it be in ninety days". A structure carrier is aimed at a snapshot and the structure appears
wherever the ring has turned to, which costs nothing to look at: a lane's structures are identical
and evenly spaced, so one berth is not distinguishable from another.

**Clicking a flight in the list draws its whole plan**, as a dashed line from the launch site to
the parking orbit at the far end. The arc is the same one the craft flies, sampled — `_arc_point`
and `_lane_point` are pure functions of `p`, so the line *is* the path, and asking for it two
hundred times costs the flight nothing.

The dashes are spaced by **arc length**, not by flight fraction: the arc's geometric speed varies
along itself, so cutting by fraction piles them up at the slow end. Each dash is a tube of
triangles for the same reason the orbit ribbons are — a 1-px Vulkan line vanishes at distance,
which is most of where this one is drawn — and the cross-section frame is built from the
segment's own direction rather than the world radial, because a parking orbit runs across that
radial and would come out edge-on. Because the arc is fixed, the line is cut once and left; the
only plan that moves is a local insertion's, which is a parking orbit around a body that is itself
in orbit, and that one is re-cut on a 5 Hz clock.

**Nothing is left behind.** An `"orbit"` arrival used to settle into a parking orbit and follow
its target for the rest of the run, so every mission ever flown left a dot circling the world it
arrived at, and `_launch_satellites` — written and never read — kept a dead reference per mission
too. The craft is freed when its launch completes, when it frees itself at the far end (a landing,
or a carrier handing over to what it carried), and when a run is replaced. What a mission leaves
behind is in the roster and on the planet: a delivered structure, a colony, a hold unloaded into a
stockpile. The vehicle is not.

**A launch booked for a later date waits for it.** The calendar's start date used to reach the
launch record and nothing else: the craft left the moment the button was pressed and flew its
duration from today, arriving the whole offset early, so booking a better window changed only
the bill. The craft is now spawned at booking with a *negative* `elapsed_days` — minus the days to
departure — and sits on its origin in a `WAITING` phase until the day comes. Everything about the
arc is struck for the departure day: it leaves from `origin.position_in_days(wait)`, which is
exactly where the origin will be when the countdown hits zero, and leads the target by the wait
plus the flight. So a booked launch can be clicked for its plan while it waits, and that plan is
the one it flies. What it costs is still charged at booking.

**A load puts the craft back in the air.** Nothing was respawned before, so a reloaded game showed
empty space where a dozen missions were in transit. The save records the schedule, not the sky:
where the origin *was* on the departure date is not in it, so the arc is re-struck from where that
body is now, and the craft is placed at the fraction of the flight the calendar says has been
flown (`begin_transfer`'s `elapsed_days`) so it still arrives on the day the record says. Reserved
swarm slots and orbital berths are re-walked in launch order, exactly as they were handed out.

---

## 5. Stellar engineering

`star_model.gd` is pure physics; `SolarSystem` holds the state; `Game` runs it per day.

The central idea: **the Sun is a function of its own state, not of the calendar.** A pristine
1 M☉ star reproduces the original fixed curve exactly (verified to 5 × 10⁻¹¹), so existing runs
are unaffected.

| Lever | Structure | Cost | Effect |
|---|---|---|---|
| Lifting | Star Lifter | 1.908 × 10¹¹ J/kg (binding energy), 60% efficient | Mass off the star; dims it, lengthens its life, banks hydrogen |
| Shading | Sunshade Constellation | Build cost only | Intercepts light; offsets warming, cuts solar output |
| Husbandry | Core Mixing Array | 1.145 × 10³¹ J per year of life | Winds the star's clock back; no mass or light lost |
| Propulsion | Shkadov Mirror | Build cost only | Thrust = 0.16% of L/c × the share of sky it covers; moves Sol, and every distance with it |

**Two clocks.** `StarModel.stellar_age(year, mass, offset)` converts calendar year to the star's
own age; `year_of_age()` inverts it. Lifting slows the star's clock (lifetime ∝ M⁻²·⁵); husbandry
subtracts from it directly.

**Fate follows mass.** Above 0.5 M☉ the authored track runs to its end. Below it there is no
helium ignition: no giant branch, no engulfment, no nebula — `sun_red_giant_year()` and
`sun_nebula_year()` return `INF` and the readouts say "never". Below 0.08 M☉ fusion stops.

**The tip passes Earth, and the dwarf fades.** The red-giant tip is 216 R☉, 1.0044 AU. It was
215 R☉, which is 0.99975 AU, and Earth outlived the red giant by 0.025 % to die at the nebula
instead. Both white dwarfs are one remnant (`StarModel.is_white_dwarf`): 0.013 R☉ and 1e-3 L☉,
whether a lightened star settles into it or the giant leaves it behind its nebula. The giant's
used to be the track's last row held forever, 3,000 L☉, and the swarm on it kept 3,000 times its
yield.

**Engulfment takes the peak since the last check** (`SolarSystem.sun_peak_radius_au`), not the
radius at the year the check runs. At speed one tick covers tens of thousands of years and the tip
is past Earth's orbit for under a million, so a tick could step over it. The radius is a straight
line in age between rows of the track, so the peak over a span is at an end or at a row inside it.

**Dimming has a price.** `_climate_capacity_factor()` penalises the *net* of CO₂ warming and the
light Earth is not receiving, so lifting a quarter of the Sun is a climate catastrophe in the cold
direction — and the player's own emissions become a counterweight.

### One mirror, and its size is the physics

The Shkadov thruster is **one structure** — `"max_count": 1` in `buildings.gd`, enforced by
`Game.build_room()` and counted across the **whole family**, because the tiers are separate
catalogue entries and a cap read per entry would let the player stand three mirrors by building
one of each size. It is the only capped structure in the game. The swarm's arrays are bounded
too, by the lanes rather than a cap: `build_room()` gives them `swarm_room()` divided by the
panels one array is, the same room `try_build` refuses on. Everything else returns
`BUILD_ROOM_UNLIMITED`. A queued **retrofit** is deliberately not counted, because an upgrade
consumes the structure it replaces rather than adding one.

So levelling it up is the only way to make it push harder, and what levelling it up buys is
literally a bigger mirror. `mirror_coverage` — the share of the star's sky the sail subtends — is
the whole of its physics (`StarModel.shkadov_thrust_n` turns it straight into newtons) and the
whole of its picture: `Planet.mirror_cap_mesh()` builds the cap of that coverage, read off
`SolarSystem.star_mirror_coverage`, which is the same number the thrust comes from. **The
picture cannot drift from the physics**, and a mirror with no coverage — none built, or the one
built switched off — is a mirror furled, and not drawn. The three tiers come out at 0.5%, 1.75%
and 6.125% of the sky; the top of that is about what a determined build-out of the old
thousand-segment fleet reached, now reached in three steps instead of by grinding, and the
`accelerando` achievement reads the ceiling off the catalogue rather than naming a number, so
retuning the coverage cannot leave an achievement nobody can earn (it asked for 0.99 of the sky
before, which one mirror never reaches).

**A save from before the cap carries a fleet**, and `load_game` collapses it: the biggest tier
standing is kept, the rest are dropped unrefunded, and the mirror's active-count entries go with
them so the one kept comes back **switched on**. Without that a loaded fleet would stand over
its cap for ever with its coverage saturated at a full sky, and a fleet the player had idled
would restore as a single idle mirror — a thruster that silently stopped working, which is the
failure `save_schema.gd`'s own header is about.

**It is drawn with no lane and with no model.** A statite does not orbit — it hovers, held off
the star by the light it reflects — so it stands still over one spot while the band circles past
it, and it is not hidden with the lanes past 100×, because a thing that does not move cannot
smear. It is a **spherical cap** on a shell concentric with the star, built in
`Planet.mirror_cap_mesh()` from the half-angle its coverage implies. That is what makes the
picture *be* the physics rather than proportional to it: a cap of half-angle θ covers exactly
(1 − cos θ)/2 of the sphere it lies on, which is the coverage the thrust was computed from — so
the area of the mesh over the area of that shell **is** the number `shkadov_thrust_n` is given.
`verify_shkadov` measures it off the built triangles rather than off the formula that built
them.

It inherits the star's scale through the parent, which is the opposite of what every lane does
— a lane cancels its body's scale so its structures are a constant world size on any planet,
while a share of the sky has to grow with the star under it.

**It had a model and gave it up.** It was drawn with the lane mesh the old fleet used: a stepped
dish on a boom with a statite bus behind it, authored at 0.28 units across. One mirror is a
hundred times that, so what the player saw was a piece of satellite hardware the width of a
star, and the boom reaching 0.062 back towards the photosphere had to be solved around — the
standoff was the root of `d = (0.5 + gap) / (1 − (back/radius)·tan θ)`, holding the *bus* clear
of the star while the sail's plane rose as it widened. A sail is a surface. `MIRROR_GAP` is now
simply where it flies, 0.02 above the photosphere, and the cap is at that distance at *every*
point of itself.

That is also what fixed its clearances. A flat disc standing on the star has its rim further out
than its centre, so the biggest mirror reached 1.6 solar radii — into the Dyson swarm's inner
lane at 1.3 — and the overlap had to be documented rather than forbidden. A cap has no point
further out than any other, so the sail is inside the gap at any size, up to and including a
closed shell. `verify_infra_band` asserts that at 6%, 50% and 100% of the sky.

The half-angle needs no bound either. The disc's rim ran away to infinity as θ approached a
right angle and had to be clamped at 45°; a cap at θ = π is a complete shell around the star,
which is what covering the whole sky means.

**The sail does not glow.** Everything built is lit by the sun and nothing else, so the face
turned away from the star is black — and from outside that is the only face there is, because
the sun's six lights all sit *on* the photosphere, inside the sail's standoff. The mirror reads
as a silhouette against the star it stands on. It briefly carried a 1300 K emission for the heat
a sail in 3.4 × 10⁷ W/m² really would radiate; that is gone.

**The thrust is on the Sun's panel, because the journey cannot show it.** Drift reads 0.000 ly
and the speed a ten-thousandth of a metre per second for the whole of a normal run, at every
size of mirror — so the old "Thrust" row (now "Drift") could never say that a retrofit did
anything. A "Mirror" row carries the sail's own figures instead: the share of the sky it covers
and the newtons that is worth. The two move together because thrust *is* the share of the sky:
integrating the escaping radiation of a star with a concentric arc over it gives
F = (L/c)·(1 − cos ψ)/2, exactly linear in coverage, which is the form `shkadov_thrust_n` has —
under a `MIRROR_THRUST_EFFICIENCY` calibrated against published Class-A accelerations rather
than a bare reflectivity, so the constant carries the practicality and the coverage carries the
size.

**The bill of materials is the sail's own mass.** 0.5% of the sky at the photosphere is
3.0 × 10¹⁶ m², and a statite has to hover on the light it reflects, which puts it near
10⁻⁴ kg/m² — about 3 × 10⁹ tonnes. The authored costs come to 5 × 10⁹ tonnes once
`Units.MASS_SCALE` is applied: the same number to within a factor of two. They are a hundred
times the old per-segment cost because one mirror now does what a hundred segments did, so the
price of a given thrust is unchanged.

### Taking the planets apart

The other half of the same idea, and the cheap half. `disassembly.gd` prices a gram the way
`star_model.gd` prices one: gravitational binding energy, (3/5)GM/R averaged over a uniform
sphere. The numbers are the design:

| | per kg | whole body |
|---|---|---|
| Sol, at the photosphere | 1.91 × 10¹¹ J | — |
| Earth | 3.75 × 10⁷ J | 2.24 × 10³² J |
| Mercury | 5.42 × 10⁶ J | 1.79 × 10³⁰ J |

A planet is four to five orders of magnitude cheaper per kilogram than its star. That is the
honest reason a civilisation eats the planets first, and it falls out of the physics rather than
being a balance decision.

**Which is also why energy cannot be the limit.** Mercury's entire binding energy is about five
days of a finished Dyson swarm; gate on energy alone and taking a planet apart is a button. What
actually limits it is moving 3.3 × 10²⁶ grams, so the **rate comes from machinery** — the
Planetary Disassembler, in grams per day, tiered like every other rated structure — and the
energy is a floor that stops it being free in 1960. One base unit is Mercury in ~900 000 years.
Short of energy the tick takes proportionally less rather than refusing: a half-powered
operation runs slowly.

**Outside in.** `LAYER_ORDER` is atmosphere → crust → mantle → core, because you cannot reach a
core through a mantle. That gives a half-eaten planet a different character from a fresh one —
the crust is the thin interesting layer, the mantle is bulk silicate, and the iron-nickel core a
swarm actually wants is last. On a gas giant the envelope *is* the planet, so Jupiter is a
hydrogen reservoir with a small rocky prize at the bottom. A frame works through as many layers
as its days and its power reach (`_run_disassembly`). It used to stop at the end of a layer, so
emptying Mercury's 8 t exosphere cost a day at 1× and a whole year at 10 000×.

**The removal ledger is stored, not derived, and this was a bug fix as much as a feature.** The
composition readout used to compute what was left as `crust mass − what the world is currently
holding`. Neat for a display, and wrong the moment anything *leaves* the inventory: spend the ore
on a building or ship it away and the crust quietly grew back. Harmless while nothing could
exhaust a crust; fatal for disassembly, which would let a planet be eaten for ever. `_body_removed`
(body → layer → compound → grams) is now the one ledger, **mining writes to it too**, and the
panel answers the same question the simulation does.

**A world shrinks as it is eaten.** `_world_capacity()` multiplies by `_body_remaining_fraction()`,
and capacity is already a *ceiling* in `_update_population` — so the population sheds down to
whatever ground is left, and nothing special has to kill anybody. When the last layer goes,
`_finish_disassembly()` takes the body out by the same route `_destroy_engulfed_planets()` does,
because the consequences are identical: `_clear_world_holdings()` takes its people, roster,
build queue, production lines and lineage records, and `_world_gone()` keeps it from being built
on, flown to or resettled. Whatever was still in its stores is in orbit rather than
on a planet that no longer exists, so it is carried home instead of evaporating — to a colony
still standing when the world that went is Earth (`_cargo_home`). The exception is a planet with
a moon still lived on or built on: a moon's stores are kept under its planet's key, the moon
outlives its planet, and so the store stays where it is.

**A world being taken apart stops looking like a world.** Two things change, and they are
driven from deliberately different numbers.

**Size follows the mass left, by the cube root** (`DisassemblyData.radius_frac`). Mass goes as
the cube of the radius at constant density, so a planet with half its mass gone is 0.79 of its
radius and the first tenth off it is barely visible. That is correct: a crust is a skin.

**Appearance follows the LAYERS reached, not the mass** (`_disassembly_depth`, 0 at an untouched
world and 1 at the last of the core). A core is most of a planet by mass, so a mass-driven look
would leave a world apparently untouched long after its crust was gone and then race through the
interesting part — measured on Mercury, the whole crust is 0.09 of its mass and a third of its
look. The depth counts only the layers a body *has*, so losing Jupiter's envelope is half of
Jupiter rather than a quarter.

**A rocky world's air is not one of them** (`_look_layers`). A world with a crust shows its
crust, and taking its atmosphere uncovers nothing. Counted, the air was a quarter of the look:
Mercury's eight tonnes of exosphere went in a Disassembler's first day and left the planet half
molten with its crust untouched, and Earth went the same way over the millennia its air took.

**The map goes with the surface layer.** `DisassemblyData.look(depth, surface_gone, giant)` gives
`mix` / `color` / `glow` / `metallic`, and `mix` is exactly `surface_gone`, how much of the map
has been taken away (`_disassembly_surface_gone`). On a world with a crust the map *is* the crust,
so it goes exactly as fast as the crust does. In
`planet_surface.gdshader` it is eaten away in patches, a threshold on a noise field, so the
excavation spreads and joins rather than tinting the world. Once the layer is gone, none of the
map is left, and none of it is carried down. Below it is incandescent silicate that cools into
iron as the core comes up. That material takes its structure from noise on the body itself
(object space, so it turns with the planet): crusted plates with glowing seams between them,
and grain in the metal. Without that it would read as a billiard ball.

This replaced keeping the map as the exposed material's relief. That design had a half-eaten
Earth show its continents in the molten mantle and a stripped Mercury its craters in the iron.
`verify_disassembly_visual` reads the shader's strip branch and fails if it touches the map's
texels for anything but fading them out. The suite's dummy renderer draws nothing, so the
source is what can be checked.

**A giant keeps its map, shrinks, and then turns to metal** (`_has_crust` false). Its map is its
cloud tops, and under them is more gas and then fluid all the way down: there is no surface to
breach and nothing molten to show. So while the envelope goes (and an ice giant's mantle under
it) the map stays exactly as it was and the planet only gets smaller. Jupiter is 0.79 of its
radius with half its envelope gone and 0.15 with all of it. The core is the first thing under
the clouds that is not cloud. Its first `CORE_BREACH` (a tenth) takes the map away in the same
spreading patches, and what is left is bare metal, cold, never magma. Nothing above the core needs
checking for that: layers come off strictly outside in (`_next_layer`), so a core with anything
taken out of it has nothing over it.

Game works the whole look out (`_disassembly_look`) and hands it to `Planet.set_disassembly()`,
so the layer rules live in Game and the planet node only paints what it is given.

**Every planet is on the shader**, including Uranus, the one with no map. `_apply_surface_shader`
gives a plain-coloured body a single white texel, which times its colour is exactly the colour
it had. It used to leave such a body on its `StandardMaterial3D`, where no strip parameter could
reach it, so Uranus shrank as it was taken apart without ever stopping looking like itself. All
four `strip_*` uniforms are zero on an untouched world, which is every world in a run that never
does this. `Planet.set_disassembly()` works in both directions, or a reloaded save would show the
last world the node happened to be told about.

**Its moons, rings and orbital structures are not being taken apart.** The body is shrunk by
scaling its node, and they are its children, so a moon used to get smaller and draw in as its
planet was eaten, Saturn's rings shrank with Saturn, and every infrastructure lane closed in on the
surface with its hardware shrinking in it. `_hold_satellites()` gives them the inverse of the
shrink: the rings and each lane's `MultiMeshInstance3D` in their scale, which holds their radius
too since they sit on the centre, and each moon in its scale and in its orbit, which
`_update_moons()` divides by `_shrink` every frame. Anything built after a save has already shrunk
the body comes up the same way: moon orbits are laid out from `_intact_scale`, and the lanes from
the body's scale over `_shrink`, which is the whole body's (and the star's own, which moves with its
age and is never shrunk). `infra_slot_world_pos()` goes through the lane's node, so a craft bound
for a slot flies to where the structure is drawn. The band stands further and further off the
remnant as it goes, which is what holding station over a world being taken out from under it looks
like.

**Focused on the body, the shrink does not show.** The camera pivot is the body's child and
inherits its scale, so the camera moves in as the planet shrinks and the planet fills the screen
as before, with its moons and rings now standing further out and larger around it. The size change
reads against everything else in the system, and from another body.

**The planet panel rebuilds its composition list on the fraction, not just on the selection.**
What a body is made of used to be static per body, which is exactly the assumption disassembly
breaks.

---

## 6. Interstellar

### The sky

Three sources, assembled by `StarMapPanel.all_stars()`:

1. `STARS` — 60 real catalogued stars, each one of its cluster's stars. Those in the home cell
   are never range-filtered. The rest (`catalogue_beyond_home()`: Rigel and Deneb always,
   Betelgeuse, Antares, Polaris and Spica as the cell's walls fall) load only where the map
   resolves stars, inside the chunk generator's sphere around a Sol that has moved, so they never
   stand alone among clusters drawn as points (`_resolved_at()`). They stay in `all_stars_full()`
   for name lookups, and a probe's local survey weighs them, but civilisations are not seeded at
   them.
2. The home-cell field (`_home_field`) — the stars inside Sol's Voronoi cell (reach ≈ 210–245 ly
   across seeds at today's density, 340–390 at a save's old one), built once per galaxy. **Untouched by the chunk generator**: a run in progress
   has colonies and contacts there. In a new game they are **real** (below); a save from before
   that has no `home_sky` key and keeps its 6,000 procedural stars, the ones its colonies were
   named in.
3. `star_chunks.gd` — everything outside that cell, generated on demand.

**The real home cell.** `data/home_stars.csv` is cut from the HYG database v4.4 (Hipparcos, Yale
Bright Star and Gliese, merged by David Nash; CC BY-SA 4.0, credited in `CREDITS.md` and
`data/HYG_LICENSE.md`) by `tools/build_home_stars.py`. Godot would import a CSV as translation
tables, so its `.import` says `importer="keep"`. The script:
- keeps every star within 520 ly with a measured distance, in light-years in the equatorial frame
  `STARS` already uses;
- drops the HYG entry of each curated `STARS` star (by name, then by position and type), so the
  names the rest of the game uses stay;
- names the rest by proper name, then Bayer ("Tau Ceti", "Alpha¹ Librae"), Flamsteed, Gliese, HD
  or HIP, with a component letter where two would share one;
- estimates a ZAMS mass and an age for each, because `StellarEvolution` runs on both and HYG has
  neither: dwarfs by subtype or colour and a share of their lifetime, giants past it into the
  red-giant branch, supergiants into theirs, white dwarfs past the planetary nebula. A type HYG
  marks as a companion's ("F7V comp" for Dubhe) gives way to the colour and luminosity;
- gives each star the density it needs to be drawn at, its luminosity rank in its 10 ly shell
  over the shell's volume.

`StarMapPanel._real_home_stars()` keeps the rows inside the cell whose need is at most
`PROC_STAR_COUNT` over the cell's volume, the density the invented field had, so the map is no
busier than the invented field and keeps the brightest of each shell. HYG is brightness-limited,
and since the clusters shrank the cell is small enough that it holds fewer rows than that density
asks for: a new game charts 2 800–3 800 stars, nearly every HYG star in the cell, where the
larger cell of an old save charted about 6,000. Stars with a proper name
and everything within `CATALOGUE_COMPLETE_LY` are always kept. Which stars count as home ground
follows the seed's cell; the stars themselves are the same in every run. `set_home_sky()` switches
the field (Game calls it before `set_galaxy_seed`, from a new game or the save's `home_sky`), and
`spectral_color()` colours it by letter.

The home cell's stars, real and procedural, are listed only while the shell holds the home
cluster: a Shkadov drift that carries the shell off it takes them off the map with the cluster
they belong to.

**Landmarks** (the named nebulae and star clusters) follow the same rule at cluster scale. Each is
tied to the loaded cluster whose territory holds it (`cluster_containing()`: the nearest seed in
the shell, for a point inside the shell and the slab), re-found whenever the shell changes, and
drawn and picked only while it has one (`_landmark_alpha()`). The halo globulars (Omega Centauri,
47 Tucanae, M13) are outside the slab and never drawn; the Lagoon (4 100 ly), the Rosette, the
Eagle, the Double Cluster and Carina appear only once the shell reaches them.

**Chunked generation** cuts space into fixed 100 ly cubes in *absolute* coordinates; a cube's
contents are a pure function of (galaxy seed, cube index). A cube therefore generates identically
whenever it is reached, from any direction, however many times. Nothing is stored and nothing is
saved.

The canon it obeys, all measured against the original field:

| Invariant | Value | Owner |
|---|---|---|
| True star density | `galactic_density(p) × 0.065` per ly³ | `StarMapPanel` |
| Rendered sampling | 1 in 250 (0.4%) | `StarChunks.SAMPLE` |
| Standing : future stars | 6000 : 4000, births log-distributed 10⁶–10¹⁴ | `StarMapPanel` |
| Civilisations | 1 per 6.8 × 10⁷ ly³ | `StarChunks.CIV_PER_LY3` |

The map draws at most `MAX_RESOLVED` (12,000) stars, and the *generation* radius solves that
budget for a distance — a crowded region is generated less far, an empty one out to full reach.
Region statistics never read this list; they use the true density.

### Who lives there

`polities.gd` separates two things the game previously conflated:

- A **race** is a species: one name, one 4,000 ly territory (`RACE_CELL_LY`).
- A **faction** is a polity: a government over an 800 ly volume (`FACTION_CELL_LY`), belonging to
  a race, with a temperament and an attitude to us. One species commonly has many, and they
  disagree.

Both derive from position and seed. Names are built from syllables and must match temperament —
`name_matches_alignment()` exists so that invariant can be asserted.

In `Game`: `star_factions[star]` keeps the temperament per star, which arming and conquest read in
hot loops; `star_polity[star]` records the holding government; `_factions` / `_races` are the
registries, and they are saved.

**Two traits, rolled apart.** What a government is and how it regards us are separate, so an
aggressive dominion can be our friend while it takes its neighbours' systems, and a peaceful
compact can mean us harm. `Polities._roll_traits` draws six numbers, always all six and in the same
order, so forcing one trait moves nothing else.

The **temperament** (`"alignment"` in the faction dict, `Polities.TEMPERAMENTS`) is how it carries
itself among the stars: `AGGRESSIVE_SHARE` = 0.5 are aggressive and `CALM_SHARES` splits the rest
(0.3 / 0.35 / 0.35). Fixed, not the setup's: the setup asks about us.

| temperament | Arms | Among the stars | Name |
|---|---|---|---|
| aggressive | lasers, missiles, berserkers | conquers neighbours (`_alien_wars`) | Dominion, Hegemony… |
| guarded | lasers only | nothing | Directorate, Bastion… |
| neutral | nothing | nothing | Federation, Republic… |
| peaceful | nothing | nothing | Compact, Concord… |

The **attitude** (`"attitude"`, `Polities.ATTITUDES`) is how it regards us. The setup screen's
hostile share decides how many are hostile, and `CALM_ATTITUDES` splits the rest; the setup's
first neighbours are forced hostile to fill its count (`force_hostile`), which changes neither the
temperament nor the name. `Game._attitude_of(star)` reads it through `star_polity`, falling back to
`Polities.legacy_attitude` of the temperament for a star with no polity recorded.

| attitude | Strikes us | Alliance overture | Trade |
|---|---|---|---|
| hostile | unprovoked (`_hostile_systems`); arms to do it whatever its temperament | war | refused |
| unfriendly | only once at war, with what its temperament built | declined | ×1.5 |
| neutral | only once at war | accepted only while trading | ×1.15 |
| friendly | only once at war | accepted | at par |

What is built is both traits' business: `Polities.fields_lasers` is aggressive, guarded or hostile;
`fields_arsenal` (missiles, berserkers) aggressive or hostile — an arsenal is built by a government
that means to use it, on its neighbours or on us. Everything that concerns us goes by attitude
alone: whether it fires, its replies (`_resolve_message`), its trade terms
(`TradeData.ATTITUDE_PREMIUM`, on top of the standing's `ACCEPT_RATIO`), whether Pre-emption fires
on it first, the Mostly Harmless achievement, and the map's colours. A declined overture leaves the
standing as it was (contact, if there was none) — declining is not resenting.

**Allied is not an attitude**: it is the standing an accepted alliance sets, and
`_displayed_factions()` shows it as a state of its own, as it shows war as hostile. The map's
classes are attitudes (Friendly, Neutral, Unfriendly, Hostile) plus Allied, Ours and Unknown; a
system's temperament is in its intel block and the Factions tab, not its colour. Contact confirms
both traits at once (`_known_alignments`).

A colony of ours that secedes becomes a state with a rolled temperament that parts **friendly**
(`splinter_of(..., attitude)`); a client our attack fleet installs is peaceful and friendly; an
alien breakaway rolls both. The breakaway's friendship **fades to neutral, never further**: it is
dated `kin_until` = secession + `AllegianceData.goodwill_years(distance)`, the span its loyalty
lasted unsupplied, and `_fade_kinship` (on the alien tick, scanning only when `_kin_next` is due)
turns the stored attitude, telling Sol if it knew the state as a friend. A breakaway from an older
save is dated from its `founded`, or from the load.

**Old saves** were made while temperament was the whole of it: `_migrate_attitudes` gives each
government the attitude its temperament meant then (`legacy_attitude`), renames the "unfriendly"
temperament "guarded", and makes a colony of ours that seceded — a human breakaway with no parent
government recorded — friendly, as it would part now (`Polities.migrate`).

**A species has a colour** (`Polities.race_color`), from its territory cell alone, so nothing is
saved: a step along x, y or z moves 1, 2 or 4 places round a twelve-colour palette, so territories
sharing a face never match, and the eight cells meeting at Sol take the eight most distinct. Human
green is not in the palette; humanity, and any human state that broke away, is drawn green.

**Alien behaviour** (`_process_aliens`, on the year clock): signatures are detected when their
light has had time to arrive; `_spread_aliens` colonises empty stars (a colony joins its parent's
polity, and a government past `POLITY_SPLIT_SYSTEMS` = 40 spawns a breakaway state instead);
`_alien_wars` lets aggressive polities take systems from each other within
`ALIEN_WAR_REACH_LY`; `_launch_alien_attacks` fires relativistic weapons at human worlds.

Expansion and war both sample candidates (`ALIEN_SPREAD_SAMPLE` = 32) rather than scanning
everything, and cap work per call. Without that, a filled galaxy costs seconds per tick.

**A filled galaxy costs a frame, not a slideshow.** At six thousand alien systems and a thousand
governments the yearly pass in fast mode cost 110–150 ms, about 7 fps at 10M×; it now costs about
24 ms, and the run is the same — a fixed-seed late-game run gives identical state and announcements
before and after. The time was all repeated work:
- `_alien_wars` counted the loser's remaining systems after every successful raid, a scan of every
  held system, sixty times a call. The count is only needed for an announcement, at most twice a
  call, so it is taken then (`_live_systems_by_polity`) and kept current through the call's later
  conquests.
- `set_sky_frame` dirtied the catalogue on every year step. The year reaches the catalogue only
  through the chunk-generated stars, which `all_stars()` takes once Sol has left the origin; while
  Sol is there, and stays there, a year step rebuilds an identical catalogue, so it now only records
  the year.
- Each rebuild then made Game re-index every star and cluster — see the name index above.
- `_seed_generated_factions` walked the whole catalogue every year to settle the stars the generator
  gave a civilisation; it walks a list of just those, filtered again whenever the catalogue is
  rebuilt into a new list.

What is left is real work: the war and spread samples, and the VN queue, which spends its
`VN_LAUNCH_MS` budget by design.

### What is known of other governments

The politics page has two tabs: **Policies**, the page it always was, and **Factions**
(`factions_page.gd`), every government the player knows of and everything known of each.

Known means seen. A government is known from the first time one of its systems is detected —
`_note_detected()` is the one way into `_detected_aliens`, and it introduces the government — or
from the first time it is seen taking a detected system (`_witness()`). `_faction_known` holds
when, and whether its temperament has been confirmed: held there as well as per star, because a
system our weapons empty has its star records erased (`_check_interstellar_attacks`) and the
confirmation would go with it. A known government stays listed after its last system is gone.

`_faction_log` is each government's record, at most `FactionIntel.LOG_CAP` = 40 lines, oldest
dropped. A line is written where the event happens, and only for what the player saw:
- detection, contact and the confirmation of temperament;
- a conquest of a detected system, in the winner's record and the loser's, and "Systems held: 0"
  when the loser has nothing left — the same rule the "is gone" announcement uses;
- our messages and trade proposals and their answers, and a first strike that sets war;
- weapons it fires at human worlds — written whoever fired, because the projectile is tracked
  from the system it left, so the line is there when the government is identified;
- our strikes, and what they found.

A breakaway is not in its parent's record: the new state's first system is a fresh colony nobody
has detected. Its origin (`parent_name`, `founded`, stored on the polity when it splits) shows on
its own page once it is met.

What the instruments can state about a system is `FactionIntel.readout()`, shared with the star
map's intel box, so the two never disagree about whether a figure is resolved.

**Cost.** Late in a run thousands of systems are detected. `Game.faction_report()` builds the list
from one distance and two flags per system (about 28 ms at 5,500 systems and 1,100 governments)
and the full intel only for the selected government (about 3 ms). The list refreshes every
`FACTION_LIST_REFRESH_SEC` = 5 s and the detail every second, only while the tab is showing; the
page asks for a full report when it comes into view, since a paused game does not refresh the UI.

### Salvos

**How many is one number per weapon.** `Game.weapon_defaults` holds the salvo sent at a system by
default, per counted weapon (`"Missile"`, `"Berserker"`, `"Warship"`), and every use of that
weapon follows it.
It is set in the weapon's own launch dialog on the star map ("Default at any system"), which starts
its count from it, capped at the stock on hand. The contact doctrine sends it too, both when
answering an attack and when striking first. A doctrine says only *whether* it answers
(`DoctrineData.answers`), *whom* it strikes first and whether it forgives. It is saved, and an
older save loads one of each. The weapons themselves are behind one **Fire weapon** button in the
map's action panel, which opens a chooser over the dialog's backdrop. The chooser holds its target
the way the dialog does, so a selection moved while it is open does not redirect the shot.

Firing N missiles appends N records to `interstellar_attacks` — they are N real rounds, each
resolving on arrival. For *drawing*, `refresh_star_map` groups them by what defines a salvo
(target, kind, launch year, arrival year) into one display entry with a `count`, and the map draws
one track labelled `xN`. Ungrouped, every round drew at exactly the same place, so ten missiles
were ten identical strokes on identical pixels — visible only as overdraw, and ten times the work
for one line. `incoming_attacks` is grouped the same way.

Labels step clear of one another (`_salvo_label_pos`, reset each `_draw`): salvos sent a year
apart on a century-long flight sit almost on top of each other, and their counts ran together into
one unreadable number.

`_check_interstellar_attacks` groups arrivals the same way — by target and weapon — applies the
effect once and announces once with the count. Resolving round by round told the wrong story: the
first arrival erased the system, so every round after it reported striking *empty space*. Ten
missiles read as one hit and nine misses, and since the popup queue keeps the most recent few
(`_process` trims to 5), the cards the player actually saw were the misses. Whether anything was
there is now answered for a target **before** anything is erased, so every weapon group arriving
that year tells the same truth. `incoming_attacks` already accumulated into one event and was left
alone.

### Attack fleets take a system instead of destroying it

Every other weapon removes the civilisation it reaches. An attack fleet of crafted warships
(`Warship Assembly`, behind Interstellar Mission Design: `Game.ATTACK_FLEET_RESEARCH`) changes
who governs it instead.

- **Launch.** `_on_fleet_requested` flies the colony ship's flight model, each warship costing
  `StarMapPanel.FLEET_MASS_FRAC` = 0.4 of a colony ship's launch energy. It appends one round of
  kind `"fleet"` per warship, so it is a salvo like any other: one track (`_draw_attack_fleet`, in
  the allied colour) and one arrival with its count. It is refused at a colony of ours, an ally and a
  cluster. Like any weapon, it records us as having struck first (`_note_our_hostility`).
- **Arrival.** `_check_interstellar_attacks` wipes only the targets a destroying weapon reached
  this year, then hands each fleet group to `_fleet_arrives`. A fleet that lands with our own strike
  finds no one to take, and one reaching a system that allied with us while it flew stands down.
  Otherwise it fights the lasers there now. `StarMapPanel.fleet_defence(lasers)` = 1 + 2 × lasers,
  the weight a defender's lasers carry in `_alien_wars`. More warships than that take the system;
  fewer are lost, and the system is at war with us. The rule is deterministic, so the dialog can say
  what a fleet needs (`fleet_odds_text`). What it cannot know is what the system has built since its
  light left, unless a probe has reported.
- **Taken.** `_install_client` breaks the system from its government and gives it one of its own
  species: `Polities.client_of`, peaceful and friendly, named so, marked `client` with the old
  government as `parent_name`. It is allied with us, detected, its traits confirmed and its infrastructure seen
  (the fleet stays as its garrison). As in `_conquer_system`, what was owed by and against the old
  government goes with it, and its development is set back `ALIEN_CONQUEST_SETBACK_YEARS`. Nothing is
  erased: `star_factions` keeps the system, so it is not freed for colonising. The old government
  keeps its other systems. On the map it is Allied, and the Factions tab gives its origin as
  installed by our fleet. `verify_attack_fleet`.

### Allies punish aggression

The doctrine is the two-party game: who strikes, who answers. Allies are a third party. They punish
an aggression against the alliance by striking the system responsible, and they keep striking until
one strike gets through.

**What counts.** `_record_aggression(src, what, against_us)` is called in two places:
- `_launch_alien_attacks`: a system fires at a human world;
- `_alien_wars`: an aggressor takes a system allied with us.

A weapon fired at us counts only if we did not strike first. `_first_hostile`, keyed by government
(polity id, or the star for one without), holds `"us"` or `"them"` from whichever side was first:
- our missile, laser, berserker and attack-fleet launches and a declaration of war call
  `_note_our_hostility`;
- an alien launch sets `"them"`.

The first entry is never overwritten, so answering them never makes us the aggressor, and their
answer to us is not an aggression. Taking an ally counts whoever started it. The taken system also
stops being an ally: the alliance was with the government that held it. Left in place, the standing
made the conqueror an ally that would punish itself.

**The account.** `_punish_owed[offender]` holds `{year, act, acts, attempts, next}`. It opens only
while at least one ally stands (`_punishers_of`: allied with us, still inhabited, not the offender's
own government). Further acts by the same system add to `acts` on the same account.

**Who fires, and when.** `_apply_alliance_punishment` runs each year tick after `_apply_doctrine`.
For each offender with no strike already in flight, the nearest ally that has seen the act fires one
missile at `RKKV_BETA`. An ally has seen it when `year ≥ act year + distance`; until then nothing
fires. The strike goes into `allied_strikes` as `{by, target, start_year, end_year}`.
`allied_strikes` is kept apart from `interstellar_attacks` because these strikes are not ours: they
can be stopped, and they land as the alliance's, not as an order the player gave. The list is
bounded by `PUNISH_MAX_INFLIGHT`, and each pass acts on at most `PUNISH_PER_CALL` accounts.

**Arrival.** `_check_allied_strikes` runs beside `_check_interstellar_attacks`. The target's lasers
get one shot at each strike, `lasers / (lasers + PUNISH_DEFENCE_HALF)`, mirroring our Orbital
Lasers against an incoming missile.
- If the strike is stopped, the account stays open. `next` is set to the year word of the failure
  reaches the ally that fired (arrival + the distance back), and the alliance tries again from then.
- If it gets through, the system is wiped by `_wipe_system`, the same erase our own strikes use,
  and the account closes.
- An account also closes if the offender is removed some other way.

The map draws allied strikes from the ally, in `STATUS_COL_ALLIED`. They are pushed through
`set_attacks` with `kind = "allied"` and a `source`. The system's intel line and the Politics →
Factions page show what is owed and how many strikes have been sent. All three dictionaries are
saved; an older save starts with nothing owed.

Not covered: the alliance does not punish *our* aggression. A first strike by the player against
an ally's neighbour has no third-party cost yet.

### Automation runs on both clocks, and carries a hold

Two faults that looked like one.

**`_process_automation()` was called only from the day-mode block.** Every standing order
therefore stopped the moment the game switched to fast mode — which is also the moment the
planets stop being drawn as bodies and become blurs, so the two looked connected and neither was
intended. Flights already out went on landing (`_process_launch_arrivals` *was* in the fast
path), so it read as the rules having run out of things to do rather than having stopped being
asked. It is now driven from `_process`'s per-frame game-day block, which runs on both clocks,
and from nowhere else: a second call from `_on_years_advanced_fast` ran every rule twice on a
fast frame that crossed a year. One launch per tick either way: the executor retries, so a fast
tick crossing a million years still only starts what the fleet is short of.

**A standing Supply Run is a route, not a string of flights** (`Game._run_supply_route`). One
launch a tick kept a fleet in the air at 1×, and at 1B× — 180 000 years a frame — sent one hold
while the mines feeding it dug 180 000 years' worth: shipping between worlds fell ten-million-fold
per game-year while everything it connected kept pace. A route runs on the frame's game-days like
the mines and the production lines. It sends keep ÷ flight-days holds a day, each priced as a
flight (rockets for the vehicle and the hold, propellant, the hold itself, summed per good), as far
as the origin can pay — a part of a hold where that is all there is, which over time is what a
flight rule waiting for a full one sent too. What leaves lands one flight time later. The road is
held as segments whose `from`/`to` are days until the first and last of their cargo lands, counted
from now and taken down every frame, so the delay is exact at any year (no absolute date to lose
precision against); departures merge into the last segment while it spans under
`ROUTE_SEGMENTS`⁻¹ of a flight. Cargo on the road lands whether the rule is switched off or
removed; a target that goes sends it home (`_cargo_home`). Flights still out from before a rule
was a route hold their ships until they land, and a one-off Supply Run from the launch panel is
still a flight. The routes are saved (`supply_routes`, cleaned on load), and the automation panel
reads each as "Route · N ships … X/day delivered, Y on the way" with what it is short of.

**A standing Solar Deployment is a route too**, of whole collector arrays, since the swarm counts
them whole. Its loads leave whole, the fleet's share of a load carried over in `due` until it comes
to one (and only to a fleet's worth: a route held up banks no backlog); each reserves its slot in
`_pending_swarm` as it leaves, as a flight's does, and no more leave than `swarm_room()` allows.
Its road carries panels under `ROUTE_PANELS`, which join the swarm as each whole one lands
(`landed` keeps the part of the next) and give their slot back. `units_out` is what a route has
reserved and not landed, so a load adds it back to `_pending_swarm`. At 1× a five-ship rule sends
an array every fifth of a flight; at 1B× it fills the swarm in a frame, where it used to send one.
`verify_supply_routes`.

**A standing Supply Run flew empty for ever.** The rule had no manifest and `_auto_launch` had
nothing to pass — the same launch, the same cost, nothing delivered, which is the quietest kind
of broken rule. A launch rule now carries `cargo`, the automation panel has a manifest editor
for it (shown only for a mission with a hold, offering what the chosen *origin* actually
holds — a rule naming something that world never dug would never fire), and it goes through the
same `_on_launch_requested` path the manual panel uses. That path charges the cargo's own mass
in extra rockets and refuses the launch if the origin cannot cover the manifest, the fuel, the
vehicles and any structure or payload **summed per good** (a hold of the propellant the launch
burns has to be there twice over), so an over-ambitious hold simply waits, exactly as a rule that
cannot afford its rockets already does. Only a mission with a hold carries one: a manifest sent
with any other mission is dropped, not flown.

**And it could only carry four or five things, or in a standing order only energy.** Both
manifest pickers read one map, `Game._build_launch_stock()`, and that map was a *whitelist* of
the goods a launch is **priced** in: `Rocket`, the propellants, and the bills of materials of
the structures a carrier mission flies. Pricing was all it was ever built for; pointing the
cargo editors at it meant the hold could be filled with airframes and fuel and not one thing a
colony would actually ask for — no steel, no water, no food.

In a *standing* order it was narrower still, and this is the part that reads as a different bug.
On a world that has not stockpiled rockets or propellant every key in that map is zero, and a
picker skips a zero — leaving `energy` as the only offer, because it is the civilisation-wide
reserve and so the one entry that is never empty. Which is also the one thing that cannot
usefully be shipped: it is in `GLOBAL_POOLS`, so `_deduct_stockpile` takes it from the pool at
launch and `_add_stockpile` hands it back to **the same pool** on arrival. A round trip to
nowhere, paid for in rockets.

The executor was never the limit — it ships any compound by key and always could, which
`verify_automation_cargo` had been proving with steel the whole time. So the map now reports
what each world **holds**, with the cost keys still written explicitly at zero so a gate reads a
definite number rather than a missing key, and copied rather than aliased so a panel cannot
write the inventory through it. The map has an entry for every origin the launch panel can pick
(`_launch_origin_ids()`: the home worlds and every planet and moon), each read through its
inventory key, so a moon reports its planet's stores. That is a couple of dozen bodies, not the
fifteen thousand worlds in `compound_inventory`. A full copy over the dozen home worlds measured
0.38 ms with every one holding all 95 compounds; the moons, each copying its planet's stores,
at most about double that. The UI pass builds it once for both panels instead of twice.

What stays out is in `MissionData.HOLD_EXCLUDED`, asked through `MissionData.can_hold()` by both
pickers *and* by the launch itself, so what the player is offered and what the game will fly are
one rule. The executor filters rather than trusts because a manifest can arrive from a standing
order saved before the rule existed: the pool entry is dropped and the rest of the hold flies,
where refusing outright would strand a rule whose manifest the player can no longer see. Not a
theoretical case — the mass is counted in **grams**, so a reserve-sized figure asks for more
lift than there are rockets and the rule silently never fires.

### Standing defence, and three lists instead of one

The panel kept every active rule in one column underneath the forms that make them. By the time
a civilisation has standing orders worth having it holds a couple of dozen, build and launch
rules interleaved, and the only way to find the one you wanted to switch off was to read all of
them. Forms are now on the left and active rules on the right, partitioned by `rule.type` into
**Building**, **Launches** and **Defence** — each with its own empty note, so a category with
nothing in it says which category is empty rather than leaving one blank line in a shared list.

**A defence rule answers the interception warning instead of raising it.**
`_raise_strike_threat` opens by asking `_auto_defend(body, kind)`: if a rule covers that body
against that kind of thing and the shot can be paid for, the projectile is destroyed, the event is
announced to the timeline, and the clock never stops. An asteroid is fought over instead (below),
and `_auto_engage_asteroid` fights it the way the player would with lasers alone.
`_raise_strike_threat` reports that it was destroyed and `_check_incoming_attacks` leaves it out
of the list it carries over; erasing it from inside the function, while the caller was walking
that same list, skipped the next projectile and put the destroyed one back to be paid for again.
`_defence_covers` matches the body and the two flags separately, so a world can be set to burn
down rocks and still be asked about a missile. The world is one of the eight in Sol or
`AutomationPanel.DEFEND_ANY` — projectiles are aimed at interstellar colonies as well, and by
the time that is happening there are more of them than a dropdown can name one at a time. An interception is a decision with one sensible
answer whenever the shot is affordable, and being stopped to make it every time across a million
years is the opposite of automation.

It is an answer, not a promise. `_auto_defend` re-checks `_has_orbital_laser()` and the energy
the shot costs, and declines if either is missing — which puts the warning back up, because then
there is a real decision again, and a standing order that silently did not fire is worse than
being asked. For strikes that check is belt-and-braces: `_can_intercept` already gated on the
array, the charge and the projectile being a missile or a berserker swarm before the threat was
ever raised, so a laser strike — which arrives with the light announcing it — is not something a
rule can promise to stop. For asteroids, which are warned about whether or not a shot exists, the
check is the whole of it. `_can_intercept`, `_raise_strike_threat` and `_auto_defend` all
decline a target that is no longer there
(`_strike_target_stands`: Earth unless it is gone, a colony while it is still ours), so a second
projectile behind the one that destroyed a colony is neither offered nor paid for; it lands on
empty space.

### An impactor's approach is fought over

A rock is found `IMPACT_WARNING_DAYS` (150) out, and the warning is a fight over that window
with the clock stopped. The days are a countdown inside the warning, not game years: the whole
approach is a few months of the year it was found in. `_new_impact_engagement` holds it in
`_pending_threat`, with the target and toll as before and the fight's state:
- `day`, how far into the window it has got;
- `laser_ready`, the day each Orbital Laser can fire next, one entry per laser standing;
- `shots`, how many have been fired;
- `early`, true until anything has been done;
- `news`, what the last attempt came to, shown at the top when the warning comes back.

**Diverting it** (`_on_threat_divert`) is offered only while `early` holds, because a push has
to start far out. `_divert_plan` prices it. It takes `DIVERT_ROCKETS` rockets and propellant for
`DIVERT_ENERGY_FACTOR` times the energy that puts them in orbit, paid in the densest researched
propellant there is enough of, so the same push is kilotonnes of chemical propellant or grams of
antimatter. The fleet is spent either way. The result is known `DIVERT_DAYS` later, and a failed
push leaves the lasers that much less time.

**Every laser can shoot until it arrives.** `_asteroid_shot` fires the laser that is ready first
and moves `day` on to when it is. A shot breaks the body up `LASER_HIT_CHANCE` of the time, and
the laser then needs `LASER_COOLDOWN_DAYS` (60) to recharge. One laser gets three shots at a rock
found 150 days out, and three lasers get nine, which is what a second laser is for. A miss, or a
failed push, brings the warning back with the news and the next shot priced; once nothing can
fire before it arrives, Brace is the only answer. Every outcome is rolled from the year the rock
was scheduled for and the shot's number (`impact_divert`, `impact_laser`), so reloading meets
the same misses. A laser's cooldown lives only in the fight: the approach is months, the next
rock tens of thousands of years away.

A standing order (`_auto_engage_asteroid`) fires every laser as it recharges and never diverts,
which spends a fleet the rule did not ask for. If every shot misses, the warning goes up saying
so, with no diversion left and nothing to fire.

**The array keeps its own charge.** A shot used to be paid from the energy reserve as it stood
when the check ran. At deep-time speeds one frame is millions of years, and the star lifters,
the mixing array and the rest of the sinks in `_process` spend whatever the grid made before the
frame ends, so the reserve the impact check found was often exactly 0 and no laser ever fired.
Now `_charge_lasers` runs right after the grid's output goes in, ahead of every sink, and moves
up to a shot per laser (`laser_charge_cap`) from the reserve into `_laser_charge`. Every shot,
at a rock or a projectile, is paid by `_spend_defence_energy`: the charge first, the reserve for
the rest; `_defence_energy` is what can be paid. A laser lost takes its share with it (the
charge is clamped to the cap). Saves fold the charge back into the reserve, and a load starts
the array empty, so the save format is unchanged.

The grid keeps running while the clock is stopped on a warning: `_new_impact_engagement` records
the grid's rate per day (`grid_rate`), `_charge_over_approach` adds what it made between
`charged_day` and the shot, and `_next_shot_day` is the later of the laser being cool and the
charge reaching a shot. With no grid either, no shot can be charged, and the warning says so.

**Arrivals a frame reaches together happened years apart.** `_charge_to_year` brings the charge up
to a given year from the grid's output since `_laser_charged_year`. The impact check charges to
the year the rock was due, and `_check_incoming_attacks` takes the projectiles due this frame in
arrival order, charging to each one's year. Each arrival year gets a shot per laser, not one per
pass: a salvo of six arriving over centuries used to lose all but the first to the "one decision
per pass" rule, each hit wiping a third of Earth's buildings and the lasers with them. It was then
one shot per arrival year whatever the array, so three charged lasers let three of a four-missile
salvo land — and a fast-mode frame launches everything it fires in one year, so salvos arrive
together far more often at speed. `_strike_shots` counts the shots fired at one year's arrivals,
by a standing order or the warning's Fire, and lasts between passes. Without a standing order the
first raises the warning; another arriving that year while a laser is left, and anything arriving
later, waits in the list for the answer rather than landing.

**Every card names what struck.** A projectile that lands is reported by kind — "Laser strike",
"Berserker swarm" or "Relativistic impact" — and with the reason the array let it through
(`_why_not_intercepted`): a laser strike arrives with the light that announces it and nothing can
intercept one, it was let through, no laser stood, every laser had fired at that year's arrivals,
or there was not a shot's charge. Every landing used to read "Relativistic impact", so in deep time,
where every hostile has lasers and a laser is two in five of what it fires, Earth was sterilised
again and again under a standing order with the array charged, and the cards blamed a missile.

**What is in orbit is out of reach.** `_orbiting_structures` names the buildings on a world whose
lane (`Planet.lane_type_of`) is one of `Planet.INFRA_LANES`, except ground lanes on rocky worlds.
A rock that lands, a nuclear war and a relativistic strike on Earth raze the surface and leave
those, Orbital Lasers included; they used to go with the rest, so one rock that got through left
nothing to shoot the next with.

### Events that are places

`Game._announce()` takes an optional `extra` dictionary merged into the notification. A `"star"`
key makes the timeline card clickable: `TimelineCanvas` wires the card's `gui_input`, the click
travels up through `TimelinePanel.star_focus_requested` to `Game._on_timeline_star_focus`, which
opens the star map via `SidebarControl.show_star_map()` (an outright open, not the sidebar
button's toggle) and calls `StarMapPanel.focus_star()`.

`focus_star()` selects the object and brings it into view. The map is a Sol-centred log-radial
orrery with no pan, so that means setting `_zoom` to put the object's log radius at
`FOCUS_VIEW_FRAC` of the view radius, and turning `_yaw` so it sits out along screen-right rather
than behind Sol's glyph at the centre. Pitch is left alone — it is how the player has chosen to
look at the galactic plane.

Timeline cards are not saved, so this only applies to events raised in the current session.

### The autonomous swarm

Once `relativistic_navigation` and `self_replicating_industry` are researched, probes replicate on
their own: each arrival founds a colony, is added to `_vn_seeds`, and launches `VN_REPLICATE_COUNT`
more from where it landed. `_vn_resume()` revisits existing lineages round-robin so a branch that
hit the in-flight cap is not finished for good.

**Target choice is greedy, and deliberately left that way.** Each colony takes its own nearest
unclaimed star and marks it en route, first-come-first-served by queue position — so a colony
processed earlier can claim a star that a nearer one, not yet reached, would have been better
placed to take. Measured over a 2 800-colony swarm: median probe flies 58 ly to a star another
colony sits 26 ly from.

Handing the claim to the nearer colony was tried and reverted. Deferral only pays if the colony
deferred to actually goes, and here it usually does not — most "nearer" colonies are interior
lineages that will not come up for thousands of years, so the star waits while the deferring
lineage burns a slot in the time budget for nothing, and the flights that do happen get *longer*.
Colonies 2808 → 1307, p99 flight 183 → 321 ly; restricting deferral to colonies queued to act the
same tick recovered 118 of the 1501 lost. Fixing it properly needs global assignment — matching
stars to colonies rather than letting colonies grab — which is a different algorithm with a real
per-tick cost. `VN_HOP_LIMIT_LY` (250 ly) caps a single hop to an individual star as a guard rail;
it measured as neutral on colonies and frontier, and **clusters are exempt**, since a cluster is
the destination a swarm reaches precisely because nothing nearer is left.

**Clusters fill the slots the stars leave over**, rather than competing with them by distance.
Mixed into one distance order, a cluster 300 ly out displaced a star 400 ly out — and with the
shell streamed there are eight thousand clusters where there were six hundred, so every lineage
anywhere always had one in reach. `_nearest_uncolonised` therefore collects stars first and only
then tops the result up from its own cluster buffer, which both matches what the exemption above
always described and makes "no star in reach" answerable from the result.

**A colony surveys from where it is.** `_nearest_uncolonised()` searches the neighbourhood
generated around the colony (`VN_SURVEY_LY`, via `StarChunks.stars_near`) *as well as* the
Sol-resolved list. Searching only the latter — which is bounded by the player's telescopes and
trimmed to the nearest `MAX_RESOLVED` to **Sol** — meant a colony could only target stars visible
from Earth, so the swarm saturated the observation range and stopped: 434 ly against a 467 ly
range, held for fourteen thousand years. The two sources must not double-count the home cell,
which the procedural field owns, so generated stars inside it are skipped.

Beyond `DETAILED_RADIUS_LY` (2500 ly) of where Sol is now, arrivals stop becoming individual
worlds and fold into statistical regions instead, which then spread on their own.

**There is no cap on how many probes may be in flight.** There was — `VN_MAX_INFLIGHT`, twelve —
and it was the whole throughput of the swarm however large it grew, so expansion ran flat (in
fact decaying, as flights lengthened) at a few hundred stars per thousand years instead of
compounding; and a colony that happened to arrive while those twelve were out launched nothing at
all and was never revisited. After fifteen thousand years, 369 colonies had never seeded anything.

What is bounded now is *work*, not population: `_vn_pending` is a queue of lineages waiting to
replicate, worked through under a **time** budget (`VN_LAUNCH_MS`). A lineage that does not get
its turn keeps it. The budget is time rather than a count because a replication costs anywhere
from under a millisecond (frontier colony, empty sky) to fifteen (deep inside the bubble, where
the search must look everywhere to conclude there is nowhere to go).

Four things make it affordable at tens of thousands of colonies, each of which was a bug first:

- The queue is worked **before** the arrival loop's early return. Working it only on the way out
  meant a swarm with nothing currently aloft never launched again — no arrival to trigger a
  launch, no launch to produce an arrival. A permanent dead stop.
- A lineage with no uncolonised **star** in reach is **retired** from `_vn_seeds`, so the settled
  interior is not re-searched forever. *Stars*, not targets: a cluster is reachable at any
  distance and the streamed shell always holds an uncolonised one somewhere, so counting cluster
  probes meant no lineage could ever be enclosed and this path was dead. A lineage whose only
  remaining target is a cluster still sends to it and then sleeps — the probe that lands founds a
  lineage of its own, out where the frontier now is. `_vn_replicate` returns the number of probes
  sent **to stars** for exactly this reason. A retired lineage can be woken again, because
  occupation reverses even though colonisation does not — see `_vn_wake_near_freed`.
- `_nearest_uncolonised` walks a spatial grid (`_star_grid`) rather than the whole resolved list,
  takes the caller's en-route set rather than rebuilding it per call, and uses the maintained
  `_col_star_set` rather than rebuilding `taken` from `colonized_stars` — that last one alone was
  a quarter of a million dictionary inserts per tick at sixteen thousand colonies.
- The local chunk survey is skipped when the colony is inside the home cell, where the procedural
  field already owns the volume and every generated star would be rejected anyway.

### Flight tracks are clipped and budgeted

Two separate costs, both measured before either was touched. The baseline matters: the panel
queues its own redraw every frame **only while something is in flight**, so a probe that also
calls `queue_redraw()` gets two draws a frame with flights and one without, and doubles every
figure. The first pass at this measurement did exactly that.

**The dash walker was stepping off-screen.** The map is log-radial, so a track between two stars
projects tens of thousands of pixels across a panel sixteen hundred wide — one measured at
40 367 px. `_draw_travel_dashes()` stepped the whole of it in 14-pixel periods regardless:
672 000 dash segments a frame for 800 flights at zoom 40, of which about 98 % were outside the
panel. `_clip_segment()` (Liang–Barsky) now trims the walk to the visible stretch, and
`_draw_probe_track()` returns early when none of a track is on screen.

`_dash_start()` is a separate function because of the one thing that fix could get wrong: the
walk has to resume on **whole periods from the pattern's origin**, never from the clip boundary,
or the dashes crawl along the line every time the view moves. That property is asserted rather
than commented.

**And a track that IS on screen is still a handful of draw calls** — about 45 µs each, which is
near the floor for what it draws. Three thousand flights is a seventh of a second a frame, and
the late-game swarm runs to tens of thousands, so there is no drawing them all.
`FLIGHT_TRACK_BUDGET` (250) keeps the nearest tracks by distance from the view's own frame, as
the BUDGET-th nearest distance rather than a sort — the same answer the star field and the
cluster shell already give. The cut is cached behind a movement tolerance *and* the mission
count, because Game pushes the mission list every simulated day.

Frame cost at 1600×900, measured with the panel driving its own redraws:

| flights | zoom 2 | zoom 8 | zoom 40 |
|---|---|---|---|
| 3 000, before | 141 ms | 163 ms | 155 ms |
| 3 000, after | 55 ms | 54 ms | 32 ms |

The remainder is the star field and the cluster shell: 200 flights and 3 000 flights now differ
by about 7 ms.

### The star pass is cached

Measured at six thousand stars, the per-star loop in `_draw` **was** the map's entire frame
cost: 31.5 ms, against 6.9 ms for a frame with the map hidden. It split three ways, almost
evenly — `_rel` + `_project` 11.3 ms, the name conversion and two dictionary probes 12.4 ms,
`_display_radius` + `_detail_alpha` 7.1 ms. Nothing else on the panel was material.

None of that depends on anything but the star, the camera, the frame origin, the selection, who
holds what, and the layer filter. So the whole pass — `_st_vis`, `_st_pts`, `_st_col` — is cached
behind a key of exactly those, the same treatment `_cl_pts` already gives the clusters, with the
frame origin on a movement **tolerance** rather than in the key (a Shkadov-driven Sol moves
`_ref_pos` every frame, and an exact compare would rebuild for a sub-pixel displacement).

Then `_st_held` / `_st_fac` resolve who holds each star **by catalogue index**, rebuilt only when
that changes, which takes the 12.4 ms of `str(s0["name"])` and two probes per star off every
frame on which anything anywhere is marked.

| at 2 000 colonies | before | after |
|---|---|---|
| static view | 38.2 ms | **6.9 ms** |
| while turning | 64.4 ms | **57.6 ms** |

The static case is the one that matters: a map is read far more than it is turned, and the map's
own share of a still frame went from ~31 ms to nothing measurable.

### Sending a flight used to cost a rebuild a frame

Reported as "the star map gets laggy again after the player sends a flight", and it was two
things, both doing work to animate something that animates itself.

**The cache was thrown away on every push.** `set_interstellar_state` bumped `_marked_version`
unconditionally, and that version is in the star cache's key — including the view-independent
half, which holds `_rel(pos)` for every star and is the expensive one to rebuild. The UI pass
calls `refresh_star_map()` while the map is open, so from the moment anything was in flight the
whole pass was rebuilt sixty times a second.

The version exists to catch *a colony lost and another gained between two frames*, which the
counts miss. It does not need to fire when nothing moved. The comment beside it warned off "a
value compare of six thousand entries every frame" — correct in isolation, but weighed against
the wrong alternative: at 4 000 colonies that compare is **0.33 ms** and the rebuild it prevents
is **37 ms**.

**The push itself is a full rebuild.** `refresh_star_map()` duplicates the whole colony roster,
walks every cluster in the shell and rebuilds the faction map. None of that is what makes a
flight move — each track carries its own window and the panel places it from `_flight_year`,
which its own `_process` advances every frame. So it is throttled to `UI_REFRESH_SEC` like the
panel refresh beside it, with a **separate** accumulator so a star-map rebuild and a BuildPanel
rebuild need not land on the same frame.

| at 4 000 colonies | ms/frame |
|---|---|
| before | **80.8** |
| conditional bump only | 50.8 |
| + throttled push | **15.0** |

`verify_flight_refresh` pins the part that matters: not "stop bumping", but bump *when it means
something*. A push that changes nothing leaves the version alone; settling a star, a faction
appearing, and a **same-size swap** all still move it. The swap is the case the version exists
for and the counts cannot see.

### The late game: what a refresh cost, and how often it ran

Reported later as "the star map lags while the game runs, especially late, and is fine paused".
Paused, nothing is pushed and the map only draws; running, the throttled push above was still
the cost, because what it did had grown with the roster and because it was not the only caller.
Profiled on a real run grown to year 2600 (4 937 colonies, 779 flights), statement by statement:

| per refresh | before | after |
|---|---|---|
| `_player_colony_intel()` — every colony's infrastructure | 53 ms | 0 (one star) |
| `held_region_map_cells()` — tile presence, each game year | 25 ms | 8 ms (10 000x only) |
| `_push_observation_range()` — every colony's reach | 21 ms | 1.4 ms |
| cluster alien pass — 16 000 clusters searched | 5 ms | 0.04 ms |

**The info box reads one colony.** `_colony_intel` is read by `_colony_infra_block()` for the
selected star alone, so the map is sent `_selected_colony_intel()` — the selection's entry or
nothing — on each refresh and from `_on_star_selected_info()` the moment the selection moves.

**Stars do not move, so neither do their region tiles.** `_refresh_tile_presence()` keeps each
colony star's tile (`_star_region_id`) and each shell cluster's (`_ensure_cluster_regions`, redone
with `patch_version`), and visits only the clusters with a share.

**A colony's reach changes rarely.** It moves when the colony is founded, when Sol moves and once
every `COLONY_TELESCOPE_YEARS` of its age. `_push_observation_range()` keeps the farthest reach
between calls, adds colonies founded since, and goes over the whole roster again only when Sol
has moved a light-year or the soonest telescope is due. A lost colony is left in: the range
never shrinks anyway.

**Simulation events mark, they do not push.** Nine call sites — the arrival checks, strike
resolution, a laser finished — called `refresh_star_map()` themselves, and the arrival checks did
it on every tick whether anything had arrived or not: at 10 000x, one and a half full rebuilds a
frame. They call `_star_map_changed()` now, which the four-a-second pass picks up; a change made
by the tick that stops the clock is pushed once by the paused branch of `_process`. The player's
own orders — launches, strikes, trades — still push at once.

**Territory is re-projected only when it moved.** `set_front()` and `set_held_regions()` bump
their versions on a real change, as `set_interstellar_state()` does, so `_draw_territory()` keeps
its marks between refreshes.

| year 2600, 4 937 colonies | ms/frame before | after |
|---|---|---|
| paused | 25 | 25 |
| 1x | 46 | 33 |
| 100x | 70 | 36 |
| 10 000x | 275 | 68 (45 with the map shut) |

What is left at 10 000x is real work: colonies are founded between most refreshes, and each one
changes a star's colour, so the star and cluster draw caches rebuild with them. `verify_star_map_refresh`.

### Turning: the other half of that sentence

"A map is read far more than it is turned" was true and was also an excuse. Turning still cost
**60 ms a frame — 16 fps** — because the cache key holds `_zoom`, `_yaw` and `_pitch`, so every
frame of a drag threw the whole thing away and rebuilt it. Profiled per section at 6 060 stars
and 8 401 clusters:

| turning, per frame | | |
|---|---|---|
| star rebuild | 32.4 ms | |
| cluster rebuild | 23.7 ms | |
| everything else | 4.1 ms | unchanged from a still frame |

The drawing was never the problem and the point count was never the problem. The field already
goes out as **one** batched `draw_multiline_colors`, which measures 0.7 ms; a still frame costs
4.4 ms in total. The 56 ms was GDScript, and two measurements said what kind:

- Truncating the star loop after its first half — the part before anything is transformed — cost
  12.0 ms of the 32.4. **A third of the loop was recomputing values that cannot change when the
  camera turns.**
- A synthetic loop doing nothing but project, cull and append over the same stars cost 5.5 ms.
  So of the 32.4, only ~5 was the projection; the rest was overhead around it.

And one number explained the shape of it: **6 059 of 6 060 stars survived the cheap culls and
were projected, and 607 landed on screen.** The distance and detail-band tests were discarding
one star in six thousand, so essentially the whole catalogue paid full price every frame.

**So each pass is split in two.** An inner cache (`_sv_*` for stars, `_cv_*` for clusters) keyed
on the catalogue, the frame origin, the selection, who holds what and the filters — *not* on
zoom, yaw, pitch or panel size — holding `_rel(pos)`, the distance, `_display_radius`, the
resolved status colour and the tier flags in parallel `Packed*` arrays. The outer cache is
unchanged and still keyed on the camera; its rebuild now only runs the detail band, the
projection, the screen cull and the tier choice.

What that moved off a turning frame, per point: a `sqrt` for the distance, `_rel`'s three dot
products plus a `sqrt` and a `log`, `_display_radius`'s `log`, and — the one that does not look
expensive until you read it — `_status_color_of`, which is a **linear scan of `STAR_CLASSES`
comparing strings**, run twice per star because `_star_shown` scans it again. A useful
consequence of caching the tier: a star past `STATUS_COLOR_LY` is known to be a bare status
point from its distance alone, so it never reaches `_star_state()` or `_star_screen_radius()`.

**Then the frame constants.** `_project` and `_detail_alpha` were called once per point — fifteen
thousand times a frame — and both re-derived the same handful of frame-fixed numbers on every
call. `_persp` is the worst of them: it recomputes the view radius (itself a call), the camera
distance and the near plane per point, for three values that are constant for the whole frame.
Hoisting those out of the loops and writing the arithmetic **inline** was worth more than the
cache split:

| turning, per frame | original | split caches | + hoisted and inlined |
|---|---|---|---|
| star rebuild | 32.4 ms | 11.5 ms | **5.1 ms** |
| cluster rebuild | 23.7 ms | 13.1 ms | **4.7 ms** |
| **total** | **60.2 ms** | 28.8 ms | **13.8 ms** |
| | *16 fps* | *35 fps* | ***72 fps*** |

Inlining a formula in two places is a real hazard, and `verify_starmap_project` is the price of
admission: `_project` and `_detail_alpha` remain the definition of record, every other caller
still goes through them, and the test compares the inlined arithmetic against both across five
views and 635 points. A y-sign flip or a dropped near-plane clamp fails it by tens of thousands
of pixels.

Its tolerances are split on purpose. Held to 0.001 px everywhere, it **failed by 64 px** — on a
synthetic test point projecting to a coordinate of 773 187 520, where that is a relative error of
8e-8 and nothing but single-precision rounding. Real catalogue positions agree to ~1e-4 px. So
anything that could actually be drawn is held to a hundredth of a pixel, and the absurd-depth
cases — which exist to exercise the near-plane clamp, and do catch its removal — are held to a
relative tolerance instead.

**One trade accepted.** The cluster loop used to test the detail band *before* calling `_rel`,
which its comment says "buys a third of a rebuild at a deep zoom". The inner cache transforms all
8 401 regardless, so recentring is marginally dearer than it was — but that runs when Sol moves
and the outer loop runs sixty times a second. The band test still comes first in the outer loop,
so the *projection* is still skipped at a deep zoom.

What is left on a turning frame is 1.8 ms of rings, galaxies and landmarks and 1.4 ms of the
per-star overlay loop, both of which a still frame pays too.

**Two ways this can go silently wrong**, both covered by `verify_starmap_cache`:

- **Who-holds-what enters the key as counts.** A colony swapped for another at the same count
  would be missed, which secession makes an ordinary event rather than a theoretical one.
  `_marked_version` is bumped by both pushes that can cause it. Without it the test fails with
  the colony marker still sitting on the old star.
- **The holder arrays are indexed by catalogue position**, and `all_stars()` filters the
  procedural field by *live* distance from Sol — so a travelling star rebuilds the catalogue,
  dropping some stars and gaining others, and can come out the same length. Length is therefore
  not enough: they are also keyed on `catalogue_version()`, which the catalogue already bumped
  on every rebuild for `_refresh_lod_cuts`.

### Star labels

A star is named if it is in the frame's chosen set — `NAME_RANGE_LY`, `NAME_BAND_INNER` and
`STAR_NAME_BUDGET` (16) — and inside the detail band, or if it is selected. **What is living
there does not enter into it**, which is why `_star_label_shown()` takes neither a colonised flag
nor a faction. The signature is the claim: a label cannot depend on who settled a star or who
lives there, because the rule is given no way to ask.

Both exemptions were real and both outgrew their reasoning. A colony was named everywhere
because one cannot act on a system one cannot identify — true until the swarm settled tens of
thousands of them. A known civilisation was named everywhere because there were a handful and
they are what the player is deciding about — true early, and not true of a galaxy the simulation
has been filling in for a million years. Either alone buries the map under its own labels, the
few worth reading among them.

**The highlight is not the name.** A colony keeps its green ring and a civilisation its red,
blue or yellow one, unconditionally: that costs one ring and says somebody is there. Only the
text is budgeted, and the colour carries the distinction without it.

**The selection is named whatever the band says**, which it was not before. That is the escape
hatch the whole rule needs: a star outside the name range has no label now, so clicking it has
to produce one or there is no telling which dot the info box is describing.

`verify_star_labels` specifies the rule exactly rather than sampling it — for an unselected star
the answer *is* "in the chosen set and inside the band", for every combination — so there is no
room left for an exemption to hide in.

### The star map's layer filter

Checkboxes in the map's top-right corner decide what is drawn: **Stars** (with a class each for
Ours, Allied, Friendly, Neutral, Unfriendly, Hostile, Unknown and Uninhabited, or in the species
and intel views their own lists), **Clusters**,
**Galaxies**, **Our regions** and **Rival front**. All on by default, so a filter nobody touches
changes nothing.

**Uninhabited is a class like the others**, and it is the one that makes the feature work: the
inhabited classes are a few dozen stars against six thousand empty ones, so without it the
filter cannot answer "show me only my holdings".

**The checkbox list is the legend.** The map has always been colour-coded by what is in a system
and nothing on screen said which colour meant what. `STAR_CLASSES` carries the id, the label and
the colour, `star_class()` decides which one a star is, and `_status_color_of()` is now a lookup
through the same table — so the swatch beside a checkbox is necessarily the colour the map paints
that star, rather than two lists that happen to agree today.

**A hidden object is also unclickable.** Filtering the draw alone leaves a star that can be
selected out of apparently empty space, with the launch panel then open on a target that is not on
screen. `_try_select()` and `_cluster_pickable()` apply the same filter, and turning off a layer
or a class drops a selection that falls in it. "Hidden" is everything the draw leaves out, not
only the filter: stars are picked (`_nearest_drawn_star()`, for left and right clicks alike) from
the star pass's own view cache — filter and `STAR_RENDER_MAX_LY` — under the same zoom-band test,
and a cluster or landmark faded out of the band is not clickable either.

Three things the filter has to be careful about:

- **The cluster sort is cached** (`_cl_key`), so the layer state is part of that key — otherwise
  hiding clusters would redraw the last cloud it built.
- **`_marked_stars` short-circuits the per-star lookups** while nothing anywhere is colonised or
  claimed. That optimisation is preserved: with nothing marked every star is Uninhabited, so one
  checkbox answers for the whole catalogue and the loop is skipped outright rather than testing
  six thousand stars for an answer that cannot vary.
- **The filter is not saved.** It is a way of looking at the map rather than a property of the
  run, and a save that came back with half the galaxy missing would read as a bug.

### The star map's views

Four buttons above the filter choose how stars are coloured: **Stars** (the map as it always
was — a body in its own light, its rings and every far point in its class colour), **Alignment**,
**Species** and **Intel**. The other three paint every inhabited star, body and point alike, by its
class, its species or how much is known of it (`_view_color`), grey out the uninhabited (`VIEW_EMPTY_COL`, at a quarter
opacity), and draw an inhabited star too small to be a body as a 4 px dot (`VIEW_DOT_PX`) in a
batch of its own over the background: a two-pixel point says nothing in a view whose subject is
who lives where.

The filter under Stars follows the view. Stars and Alignment list the alignment classes — where
each system stands with us, its attitude or the standing over it — with our own systems as
**Ours**: "Human" is a species, not where a system stands with us, and a human state that broke
away is listed by its attitude like anyone else. Species lists the species instead
(`_refresh_species_boxes`): **Human** first (our systems and every human state), then each species
seen, most systems first, each in its colour, the ones past `SPECIES_BOX_MAX` sharing one
`SPECIES_OTHER` box. Each is a filter as well as the legend: in the species view an inhabited star
answers to its species' box (`species_shown`), in the others to its class. **Uninhabited** is one
box all four views share.

Intel lists our systems as **Ours**, then four levels, most known first (`intel_class`):
**Probed** (a recon probe has reported, so everything is known as it is now), **Resolved** (the
telescopes resolve everything, arsenal included, as it was when the light left), **Partly
resolved** and **Detected** (found, and whose it is, but nothing resolved). The thresholds are
`FactionIntel.readout`'s, so a level is how much of the system's readout is a figure rather than
"unknown". The levels are worked out from the pushed `_alien_intel` only while the intel view is
up (`_update_intel_levels`), and the star pass is rebuilt only when a system changes level: the
readouts themselves change with every push as the years pass. Game pushes `star → race id` (`_displayed_species`) and the names with
the faction map. Like the filter, the view is not saved. Switching bumps `_filter_version`, and a
species push bumps `_marked_version`, so the cached star pass rebuilds for either.

### The band: one size of hardware, and a gap wider than it

Every orbital structure is drawn from a model authored on its own in Blender, and they came out
over a 2.5× spread of sizes — 0.178 world units for a relay satellite against 0.453 for a ring
store. The draw loop then **divided the body's scale back out**, so a structure was that fixed
size around everything: around Mercury, whose radius is 0.161 units, one orbital habitat was
twice the width of the planet it orbited. The lanes meanwhile were spaced 0.04 of the body's
scale apart, which is 0.013 world units at Mercury and 0.188 at the Sun — in every case closer
than the hardware flying in them was wide. Every lane's structures stood inside its neighbours'
and what kept them apart was the angle between their orbital planes, which the lane table said
in as many words.

Three numbers replace that, all in `planet.gd`:

| | |
|---|---|
| `INFRA_SIZE_FRAC` (0.070) | a structure's longest dimension, as a fraction of the body's scale |
| `INFRA_SIZE_MAX` (0.060) | and never more than this in world units, however big the body |
| `INFRA_LANE_PITCH` (4/3) | lanes are this many structures apart, so hardware fills three quarters of the gap |

Each model is normalised by its own AABB (`infra_model_norm`), so re-exporting one at a different
size in Blender changes nothing. The instance basis carries that scale and **nothing cancels the
body's scale any more** — a structure is a fixed fraction of what it orbits, which is what keeps
it inside a gap that is also a fraction of what it orbits.

**The cap is what buys the inner system its room.** Twenty lanes a structure-and-a-third apart
is a band 19 steps wide (it was twenty-one until the Radiator Swarm's lane went), and around the Sun that band has to fit between the Dyson swarm at 3.63 and
Mercury's perihelion at 8.58. Capping the star's hardware rather than everyone's lets the
fraction be three times what it could otherwise be: Earth's structures are 0.0485 world units
across rather than 0.0156, and the Sun's are the same 0.060 as Jupiter's.

**The Sun's band already reached Mercury's**, by 4% of the distance between them, once an orbit,
for the whole run — its outermost lane stood at 8.367 and Mercury's own band reaches 0.573 inward
from 8.578. Nothing measured it, because `verify_infra_band` compared the Sun's lanes against
Mercury's *centre*. The tightest pair now has 1.32 world units of clear space.

**The band grows with the Sun but does not shrink with it.** The Sun's lanes are children of the
drawn star, so a star lifted lighter drew them inward, into the swarm's shell under about
0.9 M☉. `Planet._sun_lane_hold()` scales them back up to the base size whenever the star is drawn
smaller, the same floor the swarm takes in `init_planets._sun_visual_mult()`.

**Moving the planets out does not help**, which is worth recording because it is the obvious
first idea. `ORBIT_RADIUS_MULT` is the one lever on how far apart the bodies are, and the Dyson
swarm is placed in AU through the same log map — so the swarm moves out with Mercury, into the
inner edge of the very band being made room for. The swarm reaches the band's inner lane at a
multiplier of about 42.3, a 32% bump, long before the Sun's budget improves enough to matter.

**A moon is not a lane but it flies through them.** Every planet's first moon orbited at 1.3 scale
units, through the middle of a band running 1.020 to 1.780 — eight or nine shells of hardware,
twice an orbit. `_create_moons` now starts them at `infra_band_outer()` plus the largest moon's
own radius and the jitter below it, which is a different radius per body because the band is.

The belt's lanes ring the Sun rather than a body, so they have no scale to be proportional to:
`asteroid_belt._infra_size()` takes three quarters of its own lane gap, which is the same rule
arriving at a much bigger number because its lanes are half a world unit apart.

### Two kinds of lane model

Most lane models are `tools/build_models.sh` output: one surface, no material, UV-unwrapped,
authored to the band's conventions, and coloured by a baked albedo map the lane lays over them as
`material_override`. Ten are not: the Space Telescope, Orbital Laser, Orbital Vault, Orbital
Battery, Orbital Habitat, Orbital Compute Core, Star Lifter, Core Mixing Array, Thermal Radiator
and Orbital Rectenna come straight from Blender
(`build_*.py` and the `.glb` files in the project root) as several objects with flat named
materials — gold foil, blue cells, white tankage — in metres, each pointed as suited it.

They are listed in `Planet.LANE_MODEL_IMPORT`, and `_merge_model()` turns them into lane meshes on
load: every object merged into one mesh with a surface per material; turned so the axis that
belongs radially outward is +Y (the laser's barrel looks out, the telescope's tube reaches out,
the lifter's funnel points at the body it orbits, and so do the core mixer's lances and the
thermal radiator's sunshade, which face the star with everything else trailing in their shadow;
the rectenna's receiving face looks out and its output boom points at the body it powers); centred; and scaled to 0.3 units on its longest
side, the size the band's own models are authored at. Two effect meshes are left out — the
laser's beam and the lifter's plasma stream, drawn as if permanently firing — and emission is
stripped from every material, because everything is lit by the sun. The lane lays no override
over them (`lane_material_override`). The merge applies only the turn through `SurfaceTool` and
scales by hand afterwards, because `append_from` carries a transform's basis onto the normals and
would have shrunk them to a fiftieth of a unit.

**The telescope points the way it looks, not the way it sees.** Chandra's aperture is at the end
with the sunshade door, the bus and the arrays; behind them runs the long thin optical bench, the
instruments at its tip. Turned the true way, aperture out, that bench reached in at the planet,
and a long thin tube is what reads as where a telescope points: every one in orbit looked aimed
at the ground. So it is turned the other way, the tube reaching out and the door against the body.

Since lanes size a model by its longest dimension, these read smaller than the compact old
hulls: the compute core's solar wings are four times its module stack. `verify_lane_models`
holds both kinds to their contracts, including which way the laser, the lifter, the mixer, the
radiator and the rectenna face. The three older build-script models those last three replaced
(`models/orbital_core_mixer.glb`, `orbital_thermal_radiator.glb`, `orbital_rectenna.glb` and their
maps) are no longer loaded by anything.

### Orbital structures are right-handed

`Planet.infra_orientation()` builds each orbital structure's basis: up-axis outward, +Y radial,
which is the contract the models are built to (the depot hull is taller than it is deep for that
reason). `Basis(x, y, z)` is right-handed only when **x × y = z**, and it was built the other way
round — `radial.cross(t1)` instead of `t1.cross(radial)` — giving every instance a determinant of
−1. That is a mirror, and a mirrored instance transform reverses the effective winding of
everything it draws, so the renderer culls the near faces, keeps the far ones, and the structure
is shaded from the inside.

It was wrong for **every** lane and visible on exactly one, because a mirrored box is a box:
`rod`, `cyl`, `flat`, `box`, `dish` and `ring` are all symmetric enough to hide it, and the
Orbital Vault is the only lane that draws a modelled hull. The Dyson swarm's collectors
(`init_planets.gd`) had the same sign error, invisible for the same reason — a flat panel
mirrored about its own plane is the same quad in the same place. They are a model now
(`dyson_swarm_panel.glb`: one solar sheet with a grid on its face, a plain gold blanket behind),
merged and turned by the same `Planet._merge_model()` as the lane models so its cells face the star, and scaled
evenly to the old box's width — the box stays as the fallback for a checkout that has not
imported the model.

**The sideways axis comes from the orbit, not from a world axis.** `infra_orientation()` takes
the lane's orbit normal and uses the along-track direction — which is what a satellite bus
actually does, and more to the point is defined everywhere on the orbit. Built from a fixed
world reference it is not: the previous version used UP, switching to RIGHT once a structure came
within 0.95 of straight overhead, and at that threshold the whole frame snapped about the radial
axis. Five of the twenty-one lanes are inclined steeply enough to cross it, four times an orbit,
turning as much as **171°** in a single frame — a structure visibly spinning part way round its
orbit and back.

No fixed reference avoids this; there is no continuous non-vanishing tangent field on a sphere.
The fix is a reference that moves with the orbit. The orbit normal is constant per lane and never
parallel to the radial, so their cross product never vanishes. (The Dyson swarm never had this:
its lane basis is computed once per lane and the per-panel axes are continuous in the orbit
angle.)

**The belt's lanes were a second copy of this, and kept both faults.** A planet's structures
circle the planet; the belt's circle the **Sun**, out among the rocks on their own heliocentric
lanes, so `asteroid_belt.gd` builds its own per-instance transforms — and when the two faults
above were fixed in `planet.gd` the belt went on drawing every structure mirrored and
world-referenced. The whole belt was shaded from the inside: sun-facing hulls came out black
(measured at 11/255 against 136/255 after the fix, same frame, same light).

The belt now goes through `Planet.infra_orientation()` like everything else, with the plane
normal from `AsteroidBelt.infra_plane_normal()`. Its lanes *look* like a vertical bob about the
ecliptic rather than a tilted orbit — `y = r·sin(th − node)·sin(incl)` — but that expands to
`sin(incl)·(x·cos(node) − z·sin(node))`, linear in x and z, so each lane is a planar curve with a
constant normal after all: its angular momentum, `(−sin(incl)·cos(node), 1, sin(incl)·sin(node))`.
That sign, and not its opposite, is the one that leaves a structure facing the way it travels.

**The bug is not reachable through the MultiMesh it feeds.** A headless run has no renderer:
`MultiMesh.set_instance_transform()` keeps nothing and `get_instance_transform()` hands back the
identity, so an assertion that stands structures up and reads their transforms back passes
whatever the maths does. That is why the orientation is a named static function instead of four
lines inside the draw loop — `verify_infra_band` checks `infra_orientation()` directly: over 72
directions for determinant, radial +Y and orthonormality, and around every lane's full orbit at
0.5° resolution for continuity. Both checks were confirmed to fail with their respective bugs put
back — the first version of the handedness check read the transforms back off the lanes and
passed either way.

The belt is checked through `AsteroidBelt.infra_transform()`, which is the whole of what its draw
loop calls, for the same reason: all 21 lanes swept at 1° resolution for determinant, radial +Y,
orthonormality, continuity, that the frame lies flat in its lane's plane, and that the sideways
axis runs *with* the motion rather than against it. Put the old four lines back and the first and
last of those fail (determinant −1, along-track −1); hand it a plausible normal that ignores the
lane's node and the along-track and flatness checks fail.

### Founding stock

Every lineage used to be identical. `EvolutionTreeData.planet_variant()` handed each diverged
world the same `COMPUTE_PER_INDIVIDUAL`, so "H. sapiens martian" and "H. sapiens terran" differed
by an epithet and a tree node and nothing else — the genealogy was recorded carefully in
`_colony_parent` and then carried no consequence. A civilisation of ten thousand colonies was one
population in ten thousand places, which means **one survival number**: whatever kills a colony
kills all of them.

A **stock** (`stock_data.gd`) is two choices made when a colony ship departs, plus the variation
it ends up carrying.

**How many go** is a shipping cost against genetic variation. A founder group is a sample of the
population it leaves, and a small sample loses the long tail of rare alleles — not inbreeding
depression (a hundred thousand people are far past that threshold) but a smaller pool for
selection to work from, and a smaller effective population, which drifts faster. So a light seed
is cheap, becomes its own lineage sooner (`_stock_split_threshold` scales the 500k–1M year timer
by variation), and realises less of whatever it was selected for. A broad seed costs four times
the launch and is the opposite.

**What has been written into them** is a SET of engineered traits (`TRAITS`), as multipliers on
four figures that already existed: `growth`, `life`, `compute` and `capacity`. High Intelligence
thinks at 1.7× and breeds at 0.8×; Rapid Maturation is the opposite; Vacuum Tolerance fits 1.7×
as many people on the same rock and is good at nothing else. Every row pays for itself somewhere
— `verify_stocks` asserts each has a gain, a cost, and is not beaten on every axis by another,
because a dominant choice would produce exactly the monoculture the feature exists to break.

**`MAX_TRAITS` (3) is what makes it a choice.** The multipliers all trade, but a genome that
could hold every trait would still come out ahead holding every trait: the costs do not stack
faster than the gains. With a cap the player is choosing between minds, bodies and numbers
instead of accumulating, and the cap reads as something real — how much of a genome can be
rewritten before it stops holding together.

**Settlers are drawn from the origin world, so the origin decides what they are made of.** The
standing order (`colony_stock`) says how many go and which sequences are spliced into them;
`StockData.found()` takes the sample out of `stock_of(origin)`. Splicing the founders before
they leave costs nothing beyond *holding the sequence* — this is editing, not filtering — but
the group is still a SAMPLE, so its variation can never exceed the parent's and a cheap seed
expresses an edit less fully whatever is written into it.

**A von Neumann probe carries the stock of the lineage that launched it.** That is what makes the
swarm's genetic geography follow the shape of the expansion rather than a menu, and it is the only
way the mechanic reaches the tens of thousands of colonies the player never sees. The standing
order is civilisation-wide for the same reason: nobody curates 34 000 colonies.

**Nothing can be ordered that the civilisation does not hold.** A ship is spliced for a sequence
or it is not, and you cannot splice what nobody has written — so the trait menu is live only for
what is in `lineage_archive` or writable with Synthetic Biology. In 1945 that is nothing, which
is correct: the trait system opens when the civilisation can either write a sequence or has been
sent one.

Two implementation notes:

- **Stocks are tracked for interstellar colonies, the evolution tree is not.** `_colonized_year`
  is only written for solar-system worlds, so the tree's node-per-world display stays the ten
  bodies `PLANET_EPITHET` can name while the mechanical layer follows the swarm to every star.
  Thirty thousand nodes would not be a tree.
- **Thinking and living became properties of a population**, so human compute is
  Σ(pop × that world's stock) rather than one headcount times one figure.
  `_combine_production()` is documented as O(1) and must stay that way, so the weighted sums are
  accumulated by `_update_population()`, which already walks every world once a tick — and the
  per-world growth factor is memoised on the stock's growth multiplier, because stocks are a
  small discrete set and `exp()` per world would be thousands of calls a tick.

**Diversity is a property of the founding event, so it is stored, not derived.** A record without
one reads as a native population at full variation, which is what every world of a save written
before stocks existed was. `StockData.normalise()` is the gate: loading validates rather than
copies, so a renamed id or a hand-edited file still comes out as something the accessors can read
(hence `custom: true` in the save schema for both keys). A save naming one of the three life
histories traits replaced — `fecund`, `balanced`, `enduring` — comes back **unedited**: those
were selected rather than written and have no trait equivalent, and `load_game` filters the
archive to match so a loaded run cannot offer to splice something that no longer exists.

**A set of traits costs one hash lookup, not one per trait.** The record carries `tkey`, the
joined ids in `TRAITS` order, and `StockData.mult_table()` holds the worked-out product for all
42 legal sets — warmed behind a flag rather than a size test, since `mults_for()` fills entries
in lazily and a half-filled table would have the hot loop silently reading baseline multipliers.
So `_update_population` costs exactly what it did when a stock was a single row. Canonical
**`TRAITS` order and not tick order**, or two populations holding the same three traits would
hash to different keys and be different stocks.

### Everything is lit by the sun, and only by the sun

The scene carried an ambient fill of 0.4 and a faint self-emission on almost every material —
orbital structures, moons, asteroids, Dyson collectors — each justified as keeping a small dark
body readable where no light reached it. Together they meant **nothing on screen was ever
actually dark**: there was no night side anywhere in the system.

Ambient is now 0 and the emissions are gone. The one `OmniLight3D` at the sun is the whole of
the lighting. The sun's disc is unshaded and drawn in its own colour (`Planet.sun_disc_color`),
because it is the light source, and the
disassembly shader keeps its `heat` term, because a planet glowing from its own exposed mantle
is real incandescence rather than fill. The Shkadov sail briefly made a third — standing on the
photosphere it runs near 1300 K and really would glow — and does not any more: it is a
silhouette against the star, which is what the rule says and what it would be.

Measured by sweeping the camera around a planet and summing frame luminance: **0.0 at 135°, 180°
and 225°**, full brightness sunward.

**The disc is a live photosphere** (`sun_surface.gdshader`). Convection cells boil and renew,
spots come and go in the belts either side of the equator, the surface turns, and the limb darkens
and reddens. The CPU's share is one float a frame:
- **One continuous pattern, in 3D.** The cells are worked out in the shader from the surface's own
  3D position: a lattice of cell centres fills space (`cell_scale` lattice cells per radius, 20
  today) and the sphere slices through their Voronoi cells. Nothing is laid onto the sphere, so
  there are no seams and nothing pinches at the poles. They used to be read from a flat cellular
  map laid on three ways (triplanar), which showed seams where the projections met, and drifted by
  two copies of the map taking turns, which swapped whole patches of the pattern for others.
- **Boiling, not swapping.** Each centre goes round a small loop of its own (`ORBIT`), at its own
  whole number of times per animation loop, about every 16 s at 1×. As centres move towards and
  away from the surface the cells swell, shrink and come and go, continuously. Centres stay in
  their own lattice cells (`JITTER` / 2 + `ORBIT` < ½), so the 27 lattice cells around a point
  always hold its nearest two.
- **Plates, not a gradient.** The cells are flat plates with thin, hard, dark lanes between them:
  anything within `LANE_EDGE` of a cell's edge is lane, anti-aliased over one pixel. The distance
  is measured along the surface, the gap between the nearest two centres' distances divided by how
  fast it grows along the surface; the gap alone made a lane wide wherever a boundary met the
  surface at a glancing angle.
- **The cost.** About 0.8 ms for a whole 2.8-megapixel screen of it on an RTX 2070, against about
  0.05 ms for the texture version (the scratch benchmark drew 24 screen-filling layers). A Sun the
  usual size on screen is a tenth of that or less. Where a cell is under a few pixels (`FADE`) the
  cells fade to their mean and are not worked out at all, so a distant Sun costs nothing for them,
  and while fast-forwarding none of the surface is.
- **The spots.** Read from one smooth 256² seamless map made once by FastNoiseLite
  (`Planet.sun_spot_map`), laid on triplanar; being smooth it blends without a seam.
- **Brighter than the star's colour, clipped per channel.** The disc is drawn `GAIN` (1.4) times
  `sun_disc_color` and clipped at 1. Under the linear tonemapping the clip is per channel: today's
  Sun's cream goes white-hot, while a red giant, whose green and blue are a few percent of its red,
  keeps its hue. The old emissive disc was up to 16× over and clipped a red giant to yellow.
- **At the game's own speed.** `Planet._advance_sun_surface` moves the shader's `phase` by
  delta × the speed multiplier, and not at all while either pause flag is up. At 1× the cells
  go round every 16 s and the surface turns in 85 s; at 20× that is 0.8 s and 4 s. The phase wraps at
  1 so it never loses float precision. Every motion in the shader is a whole number of cycles per
  loop, each cell centre's included, so the wrap is seamless.
- **Too fast to follow, it is drawn as its average.** Past the speed at which a cell would renew
  in under `SUN_MIN_RENEW_SECONDS` (0.5 s), so from the 100× tier up, `sun_blurred` sets the
  shader's `blurred`. The disc is then the star's colour times `CELL_MEAN`, the cells' measured
  average tone, so it neither brightens nor darkens, with the limb darkening kept. It works none of it out,
  so the fast-forwarded Sun is the cheapest one. The phase is held while blurred. When the fast
  forward ends, by slowing down or by pausing (a paused frame is a still, and sharp at any speed),
  the surface comes back at a random place in the loop: a different surface, since the one it left
  is long gone. The pick uses the Sun's own RandomNumberGenerator, so drawing never moves the
  global one.
- **It follows the star.** `_update_sun_appearance` sets the colour, a cell size that grows with
  the square root of the star's size (a red giant shows a handful of huge cells), and for a white
  dwarf faint cells and no spots.

The cells flow by the usual two-layer trick. Two copies of the map drift along the flow half a
cycle apart, each shown alone for most of its cycle and crossfaded over the other around its
reset. Each reset starts from a different place in the map, so the pattern renews rather than
repeats.

**The sun emits from its surface, not from a point at its centre.** One light at the centre of a
body of radius 2.35 is lighting the system from inside the star, and a point source lights
exactly half of everything with a hard terminator at 90° — identical at Neptune and hanging just
off the photosphere, which is the one place it is most wrong.

Godot has no sphere area light for diffuse. `OmniLight3D.light_size` widens only *shadow*
penumbra, and shadows are off here (an omni shadow at `omni_range = 4096` is a system-sized
cubemap). So the extent is built out of lights: `SUN_LIGHT_COUNT` of them on the photosphere at
the octahedral axes, each carrying a sixth of the energy, sized from the sun's own mesh so the
two cannot disagree. The scene's central light is freed rather than left as a seventh source.

**The light is the star's.** Each lamp keeps the energy and colour it was built with as metadata,
and `Planet._sync_sunlight` scales them by the star whenever it repaints: energy by the fourth root
of the luminosity, capped at 1.6, and colour by the star's colour against today's, scaled so its
strongest channel is 1. Today's Sun gives exactly the lamps as built. The giants light the planets
red and brighter, a white dwarf at about a fifth and a brown dwarf at a twentieth; before this,
Earth looked the same under all of them. The disc used to be lit by these lamps with an emission of
up to 16 on top, and under the scene's linear tonemapping every channel clipped: the red giant
was drawn yellow and the star after the helium flash white. A star is never drawn smaller than
`SUN_MIN_VISUAL_MULT` (about Earth's drawn size), since a white dwarf at its true ratio was under a
pixel.

**Measured, because the honest size of this is small.** A probe sphere just outside the
photosphere has a lit share of 0.262 under a point source and 0.268 under the shell; at Earth
the brightness profiles are identical to within noise. Both are correct. The wrap region is lit
by one or two of the six at grazing incidence, so it is a dim penumbra rather than a bright
extension — which is what a sphere source does — and at Earth the sun's angular radius is 6°, so
there is nothing to see. This is a correctness fix, not a visual transformation.

Two things that looked like faults and were not:

- **The first render came back black everywhere.** The camera pivot had put the camera on
  Earth's night side, which is now genuinely dark. The light reaches Earth comfortably — 21.9
  units against a range of 4096 with no falloff.
- **The `OmniLight3D` looked misplaced.** The scene file has the sun at (-3.64, -0.12, 0.01)
  while the light sits at `WorldRoot` origin, which reads as lighting the system from a point
  beside the sun. At runtime both are at the origin — the scene transform is overridden — so a
  function written to "fix" it was deleted rather than shipped with a comment asserting
  something false.

`verify_lane_models` has now had its material contract change twice in one session, and both
prior versions are recorded in its header: the lane colour as flat emission (which made a laser
dish uniformly pink whatever its map said), then emission routed through the albedo map (which
fixed the colour and left the real problem untouched).

### What makes an engineered plague likely

The old model was `base x (1 + 0.4·biotech_nodes) x (1 + 2·ai) x (2 / (1 + worlds)) x (BASE_LE /
le)`, and four things were wrong with it:

- **The colony count divided the odds, and `_trigger_pandemic` was already dividing the toll by
  it.** At five worlds that is 0.33 × 0.2 — expected losses fell about fifteenfold for settling
  the system. The direction was wrong anyway: more settled worlds, trading and travelling, is
  more coupling between reservoirs, not less. Colonies blunt the **toll**; they do not make an
  outbreak less likely.
- **Population never appeared.** Two billion and twenty billion gave identical odds, in a game
  that tracks people one at a time and models what a world can hold.
- **Life expectancy stood in for public health**, but `le` here is driven by the longevity
  splice — so engineering people to live longer made them less likely to catch a plague.
- **A count of unlocked research nodes never falls.** A civilisation that learned bioengineering
  a thousand years ago and stopped was as exposed as one editing genomes this year.

Now, over the solar system — which is where a plague spreads, since `_trigger_pandemic` reaches
Earth and the in-system colonies and leaves the interstellar ones alone:

| term | from | at |
|---|---|---|
| `editing` | splices running **now** (`st["splice"]`) | 7.9% baseline |
| `uniformity` | population-weighted `diversity_of()` | **16.6%** on minimal founders |
| `crowding` | `pop / _world_capacity` | 15.6% at 4× population |
| `traffic` | `active_launches` | 19.0% with 40 flights up |
| `surveillance` | `track_compute("pandemic")` | −20%+ fully allocated |

`uniformity` is the largest term on purpose: it is the one the rest of the game has been
building toward. A population spliced into one optimised genome is a monoculture, and the
founding-stock choice — until now a trade of launch mass against capability — is also a bet
about disease.

`surveillance` is the lever the UI already implied. The compute slider labelled "Epidemiological
modelling" bought foresight and nothing else: the player could watch an outbreak coming and do
nothing about it. It saturates, so pointing everything at it never reaches zero.

**`PANDEMIC_BASE` moved 0.03 → 0.017.** The new terms multiply to about 1.8 for an ordinary
standard-diversity civilisation, so holding the old base would have doubled the rate as a side
effect of a rewrite that was not supposed to change how often this happens. 0.017 puts that
civilisation back where it was; everything above it is the player's own doing.

### Alignment, and the fourth way a run ends

`ai_investment` was the strongest compute lever in the game and a one-way ratchet. Autonomy was
a pure function of the sliders, so it had no memory — set one back and the risk vanished the
same year — and `existential_risk` was `autonomy x 0.6`, a number that could not be driven to
zero and fed nothing but a happiness penalty and the pandemic odds. The three catastrophes were
an asteroid, a plague and a war, so the quantity the game is named after could not end a run.
The player took the slider to 100 because compute is the win condition, watched the figure
climb, and there was never anything on the other end of the decision.

**Two stocks, both ratchets.** Capability and understanding are not settings:

| | moves | falls |
|---|---|---|
| `_ai_capability` | closes `AI_CLOSE_RATE` of the distance to `PoliticsData.ai_autonomy(policies)` each check | never |
| `_ai_understood` | gains `AI_ALIGN_GAIN x` the alignment slider each check | never |

Capability that exists does not stop existing when the budget is cut, and understanding once had
is kept. `AI_ALIGN_GAIN` is deliberately the slower of the two: at equal budgets capability
outruns understanding, so **racing ahead is the default and catching up is the work**. Four
checks (~200 years at the mean gap) take capability most of the way to whatever is being asked
for; a full alignment budget needs about thirteen to cover it.

**The exposure is the gap**, and the per-check probability is that gap squared above a floor —
convex, so the difference between a small gap and a slightly larger one is small and the
difference between a large one and a slightly larger one is not. Level, the probability is
**exactly zero and stays there**.

Both of those matter for the same reason: a run reaches 10¹⁰⁰ years and this is checked every
20–80, so **any** non-zero per-check probability is a certainty given enough checks. That is
why the floor sits above the autonomy the *default* policy asks for — at 0.20 a civilisation
that never touched the AI sliders had a 61% chance of ending this way inside 100 000 years and
none at all of surviving a million, which is not a risk the player chose. Leaving the page
alone is exactly safe; the exposure starts where the deliberate investment does, and closing
it again is what alignment buys.

**Alignment is paid for in compute** — `compute_mult` loses up to 30% — and it does **not**
reduce `ai_autonomy`. Safety work does not make a system less capable; it makes it better
understood. Subtracting it from capability would have made the slider a way to un-build what was
built, which is the thing the whole model exists to deny.

**The politics page shows both numbers**: `72% → 0%`, where it is now and where the settings
take it. The stocks walk towards a setting over centuries, so a page showing only the settled
figure would report a slider as having already worked — and the lag between moving it and the
stock answering is the whole of the decision. Game pushes `ai_exposure()` and both stocks into
the page from the throttled UI pass, and the settled figure is `PoliticsData.settled_risk` from
where the stocks stand: capability never falls, so a cut budget settles at the capability already
built, and any alignment budget at all closes the gap in the end. (`existential_risk`, the same
sum from nothing, showed investment cut to zero settling at 18% while the live figure sat at 78%
for ever.)

**It is the one ending that holdings do not blunt.** A war is fought between Earth powers, an
impactor hits one world, a plague crosses on traffic — every other threat in this game is
survived by being somewhere else, and that is deliberately the shape of them. A system that
improves itself has no blast radius to be outside of, so a civilisation across a hundred stars
ends exactly as one on Earth does. `verify_ai_runaway` asserts it with three settled stars on
the roster, because the temptation to make this work like the other three is the temptation to
give every risk in the game the same answer.

There is **no forecast track** for it either, where the other three each have one. A projection
of a system built to be better at projecting than its makers is not a thing the civilisation
gets to have. The warning is the risk row on the politics page, which is driven by the player's
own settings and visible from the first year.

The ending empties the roster before `trigger_game_over`, because the extinction screen reads
live state for its final figures and a headcount of two trillion under that header is a
contradiction. `_last_catastrophe` is recorded on the way out so the run record names it
(`no_mouth`, after Harlan Ellison).

### A colony's probes are built with a colony's star

`_vn_launch` charged `ResearchTree.resources["energy"]` whoever launched — so a probe assembled
four hundred light-years out, by a colony that may already have declared for itself, came out of
Sol's reserve in the same instant it left. The line directly below the charge already knew
better: it records `from_star` precisely because *"a replicated probe leaves the colony that
built it, which is halfway across the map from Sol"*.

**The audit is the useful part, because the gap was much smaller than it had been described as.**
Of the twenty-odd places energy is spent, every other one is the player acting from the solar
system — a launch, a laser, a message, a trade's freight, orbital defence — and those correctly
bill the home grid. Production was already solar-only, because an interstellar colony has no
`planet_buildings` entry to contribute one. One branch, not a system rewrite.

**And it was never a brake.** A probe costs 16.2 MJ against a starting energy *storage cap* of
301 TJ: eighteen million probes, before the research that makes any of it reachable. What paces
replication is `_vn_work_queue`'s round-robin and time budget, which this does not touch. So this
is a correctness fix and not a rebalance — stated in `verify_energy_locality`, because removing a
cost invites the question of what it was holding back and the answer is nothing.

Nothing is charged to the colony in its place, deliberately: a colony's economy is already an
abstraction over its age, and an energy ledger per colony would be fifteen thousand new entries
modelling something no mechanic reads.

**A regression this uncovered.** `_on_vn_probe_requested` builds its mission itself and never
calls `_vn_launch`, so moving the `we_are_bob` hook into `_vn_launch` had quietly stopped the
probe the player sends *by hand* — the one the achievement is named for — from earning it. Both
paths grant it now; `grant_achievement` is idempotent.

### A colony's probes are drawn from the colony

Late in a run the map showed a stream of probes and missiles leaving the Sun that the player had
never sent. Nothing was leaving it; two things were being drawn or announced as if they were.

**The probes were the swarm.** Each flight records the colony it left (`origin`), and the map drew
its track from there — when `_target_pos` could place that colony. It can place only the stars it
resolves around Sol and the clusters in its shell, and a frontier colony hundreds of light-years
out is neither, so the track fell back to Sol's position. The swarm's frontier sends mostly to the
clusters beyond it, which the map *can* place, so the late game drew thousands of lines from the
Sun to the far clusters. `_vn_launch` now records where it left from as well (`origin_pos`, three
numbers, which JSON keeps), and `StarMapPanel._mission_source` decides a track's start: Sol for
an empty origin, the map's own position for a colony it resolves, the recorded one for a colony it
does not, and *no track* for a flight with neither — never Sol's. A flight from an older save
has its colony looked up once by `Game._mission_origin_pos`, which `_star_lookup` can do for any
star including a chunk star, and keeps it on the mission.

**The missiles were the doctrine.** Tit for Tat, the default, answers every strike with a salvo,
and Pre-emption and Dark Forest open fire on what they detect. `_apply_doctrine` fired through
`_on_missile_requested` like the dialog does, and that posted the same "Relativistic missiles
launched" card, so the timeline could not tell a standing order from a command. It passes `why`
now (`"answer"` or `"first"`) and the card is "Doctrine: missiles launched", naming the doctrine,
the system and the reason, and saying the Contact Doctrine is set in the Automation panel. What
the doctrine does is unchanged. `verify_flight_sources` checks both.

### Interstellar flights fail

The interstellar medium is not empty: roughly one hydrogen atom per cubic centimetre and a dust
grain now and then. A hull crossing it sweeps that up, and every grain arrives carrying
(γ−1)mc² — at γ=4 a microgram grain lands with the energy of a hand grenade, and the ship has no
warning because it is arriving very nearly with its own light. So the hazard is linear in the
distance swept and in the energy per impact, which is where the (γ−1) comes from.

| | loss |
|---|---|
| 4.4 ly at γ=4 *(Alpha Centauri)* | 0.9% |
| 50 ly at γ=4 | 8.8% |
| 250 ly at γ=4 *(`VN_HOP_LIMIT_LY`)* | **37%** |
| 250 ly at γ=1.5 *(the slow boat)* | 7.4% |
| 10 ly at γ=70 *(top of the slider, next door)* | 34% |

**The speed slider is the point.** It was a trade of energy against travel time; it is now a
trade against arriving at all, and the cheap slow crossing is the safe one. The swarm absorbs its
losses by numbers — two probes a colony, so a third failing slows the frontier rather than
stopping it.

**`loss_chance` lives in `StarMapPanel` beside `plan_flight`, not in Game**, because the launch
dialog has to quote it. That was not the original plan: the first version put the model in Game,
and a test assertion that "nothing is a guaranteed loss" failed — correctly, a 2 000 ly crossing
at γ=60 is hopeless. The model was right and the assertion was wrong, but it exposed the real
hole: a hopeless flight gave no warning. A risk the player cannot see before committing is a
trap rather than a decision, so the dialog quotes the figure Game then rolls against.

**Rolled once, at launch, recorded on the mission.** Two reasons that are not interchangeable:
the outcome has to survive a save, and a per-tick roll would turn a long flight from a risk into
a certainty. The roll is per kind of craft as well as per star and year, so a colony ship and a
recon probe sent to one star together are not lost or saved together.

**The player is told nothing until the silence.** The craft is drawn on its projected course for
the whole crossing, because that is what is believed — the same rule the lagged colony reports
follow. There is no telemetry to receive. The expected arrival passes and the sky stays quiet,
and that is the entire observation. A craft the player sent by hand is reported overdue; a
replicated probe's loss is silent, for the reason the swarm's arrivals already are.

### The ending says what ended it

The three catastrophes have no ending of their own. An asteroid, a plague and a nuclear war each
kill a great many people, and the run ends later when there is nobody left — under one cause,
with one description. So all three produced the same six words: *"No humans remain on any
world."*

`_last_catastrophe` records what landed and when; `_collapse_ending()` names it. The **interval**
is reported rather than elided, because a collapse three centuries after a war is a different
fact from one in the same year and stating the number is the whole of the difference. An
unrecognised kind falls back to the plain cause rather than producing a blank header.

**One place owns the window.** `_recent_catastrophe()` is asked by both the extinction screen and
the achievement, so the two cannot drift into naming a war on one and not the other.

`_last_catastrophe` is **saved**, which reverses an earlier decision. It was left out as "a few
years of context, not run state" while only an achievement read it; the screen reads it now, and
a run reloaded from the wrong side of a war would have ended unable to say there had been one.

**The test gap this exposed is the general one.** The first version of `verify_ending_cause`
exercised `_collapse_ending()` directly and never checked that the collapse site *calls* it —
reverting the trigger to its old hard-coded cause passed every assertion. It now drives a real
collapse and reads what the screen was given. Two things about the population model make that
harder than it looks, and both are worth knowing:

- Zeroing `world_pop` does not empty the galaxy. A world left in the roster at zero people still
  has a carrying capacity and grows back out of it — the population bottoms out near a million
  and climbs. The roster has to be **emptied**.
- One tick is not enough. The headcount is delta-tracked and only published whole when a
  population cycle closes, so a single call leaves the previous total standing.

### The run record

`Game.run_summary()` returns `[[label, value], …]`; the ending screen and the records page both
render it, and `run_summary_text()` is the same thing for the clipboard — two runs get compared
by someone pasting them side by side, which is the whole reason the peaks are kept.

**Peaks, not final state, and that was already settled.** `game_over_screen._build_stats_text`
had worked it out and said so: the final population and colony count are *"deliberately
absent"*, because at the end they are both zero. A run that held six thousand stars for a
billion years and one that never left Earth finish identically, so the last moment cannot tell
them apart. The high-water marks are therefore kept **as they happen** — the stats graph is
downsampled and the year a record was set is not recoverable from it afterwards. Four compares
on the year tick, nothing walked.

`stars_at_front` is the figure the whole rival-front feature exists to produce: how much of the
galaxy was yours when somebody else's probes turned up. Captured the year the front's light
**arrives**, not the year it started — what the player had when they found out is what they can
be held to — and never moved again. It defaults to `-1`, not `0`, because "the front was never
seen" and "it arrived before we had anything" are different facts.

**Rows are omitted rather than zeroed.** A run that never met the front and a run that lost
everything to it are different runs, and a table of blanks reads as a form. The consequence is
that two summaries are not always the same shape, which is correct: they are records of
different runs.

**The voice is the constraint, not decoration.** VOICE.md: the game reports, it does not
narrate. There is no "you held" and no closing sentence, because a summary that told the player
what their run amounted to would be making the conclusion for them. `verify_run_record` asserts
the absence of second person and of the banned editorial vocabulary, which is the only part of a
voice guide a test can hold.

`_build_stats_text` and its two formatters were deleted: both of its lines are now rows.

### Achievements

`achievements.gd` holds the table; `Game.achievements_earned` maps id → **the year it was
earned**, not a flag, so a run summary can say when. One schema row saves it.

**Granted two ways, and which one a given achievement gets is not arbitrary.** Anything with a
MOMENT is hooked at that moment, because the moment is the only place the fact exists — by the
next tick a seceded colony is simply gone and there is nothing left to notice. Anything that is
a THRESHOLD on state the game already keeps is swept once a year instead, on **both** clocks:
fast mode is where a run actually crosses the deep-time thresholds, and an achievement only the
day clock could grant would be unreachable in the era it is about.

The sweep deliberately touches no per-colony state. The roster is fifteen thousand entries, so
anything about colonies is granted where a colony changes instead — and the trait achievements
are checked where a splice lands rather than by walking every stock record a year.

**Three hooks were placed wrong first, and each was wrong in an instructive way.**

- `harsh_mistress` went on `_announce("A state breaks away")`, which is inside `_spread_aliens`
  and fires when an **alien** polity fragments. A player achievement wired to an alien event.
- Moving it raised the real question. Granting it when the colony secedes would announce the
  news the instant it happened — which is the one thing the light-lag exists to withhold. It now
  fires when the post arrives, in `_tick_colony_news`, and `no_reply` with it when that news is
  `ACH_LATE_NEWS_YEARS` stale.
- `we_are_bob` went on the probe announcement, which only covers the probe the **player** sends;
  a replicating swarm launches thousands through `_vn_launch` without one. It is now at the point
  in `_vn_launch` past which no launch can be refused.

**The endings needed a memory.** Every ending goes through `trigger_game_over`, but the three
catastrophes have no ending of their own — they kill people and the run ends as "Population
collapse" — so the cause cannot be named unless something remembers it. `_last_catastrophe`
records what landed and when (only when it reached somebody), and the ending is only blamed on
it within `ACH_CATASTROPHE_WINDOW_YEARS`. `_collapse_ending` then names the collapse after the
catastrophe ("Impact", "Pandemic", "Nuclear war"), and `_grant_ending_achievement` treats all
four names as a collapse. It was first left out of the save as a few years of context for an
ending; it is saved now, because the extinction screen reads it too (see "The ending says what
ended it").

**The page lists what has NOT been earned, except the failures.** The milestone groups are the
only place the game says out loud what it expects you to do, and a player opening the page in
their first minute should come away knowing that settling the system, replicating, enclosing a
star and taking a planet apart are all things that happen here. The failures are hidden until
earned, their group is omitted entirely while empty, and they are left out of the `N of M` count
— otherwise the total quietly tells the player how many ways there are to lose.

**A GDScript trap worth recording:** `-1 << 40` as a "never happened" sentinel is a *parse
error* — negative operands to `<<` are rejected. And because a parse error aborts `_run` before
`quit()`, the suite reports it as a bare `TIMEOUT` with no diagnosis. Two tests timed out before
the cause was found by loading `Game.gd` directly. Relatedly: piping Godot's output through
`grep` loses everything when the process is killed, so a hang must be captured to a file.

**The top bar reports the solar system, not the galaxy.** Three of the four readouts always did,
by accident of where they come from: Matter, Energy and Heat are summed off `planet_buildings`,
and an interstellar colony has no entry there — its infrastructure is the abstracted
`_colony_infra_at`, and what it mines goes into its own stores to be traded for
(`_advance_colony_economy`). Compute did not, because it is driven by population and
`_pop_weighted_compute` walks every world. Measured: forty colonies multiplied the figure driving
research by **139**, and a late-game roster is thousands — the solar system's own contribution
rounds to nothing against them.

That contradicted the rest of the design rather than merely inflating a number. The light-lag
that makes a colony ungovernable — every order describes a four-hundred-year-old situation — also
means it cannot be thinking for you now. So `_pop_weighted_compute_sol` accumulates the same
stock-weighted sum restricted to the solar system, keyed off the `is_star` flag the population
loop already has in hand, and `_combine_production` reads that. The galaxy-wide sum is still
kept; it is a real number, just not this one.

**The consequence is real and intended: late-game research now runs on the solar system's minds.**
A civilisation that wants more thinking has to build it where it lives, or trade for what the
frontier makes.

`verify_solar_pool` asserts both directions, and the second one is the point — an in-system colony
must still count, or "exclude the colonies" would have been a blanket exclusion that passed every
other assertion. Getting that assertion to mean anything took two tries: Earth grows by about nine
million people over the test's sixty ticks and Mars only holds six, so a before/after comparison
of the solar sum is satisfied by Earth alone. It now measures the sum **minus Earth's own people**
against what Mars actually holds.

**Capacity is applied in two places on purpose.** `_world_capacity()` folds in
`_stock_cap_mult()` for every caller that asks it — the stats page, the forecast, the colony
panel — but `_update_population`'s common case never calls it: an interstellar colony with
nothing built on it reads the shared `colony_k` instead, and that is most of the roster. The
loop applies the same figure itself from the record it already has in hand. The two have to
agree or the number the player reads is not the number growing.

**Both of the Launch panel's code-injected editors have to be MOVED, not just added.**
`_build_cargo_ui` and `_build_stock_ui` run early in `_ready()` and `add_child` appends to the
end of the panel's VBox — which is after the launch button and the active-launch list. The
cargo manifest had been sitting down there, below "Active Launches", since it was written. Both
are now moved up to `fuel_section.get_index()`, the same idiom the date and fuel sections
already use, which puts each against the Cost line it explains.

Two layout properties matter in a fixed 400px column, and `verify_stock_selector` measures the
rects rather than trusting a screenshot — a panel sitting flush against the window edge looks
exactly like one whose last control is cut off. (It measures them with the panel **shown**: a
hidden Control is never laid out, and asking one where its children are reports an overflow
that is not there.)

- A `Label`'s minimum width is its whole line, so an unwrapped title longer than the column
  pushes the column open from the inside rather than merely overflowing.
- `OptionButton.fit_to_longest_item` is on by default and reserves the width of the longest
  *entry* whether it is showing or not; `clip_text` is what lets the showing one give way once
  it has. Both are needed. It matters most for the cargo dropdown, whose entries are whatever
  the origin world is holding — a width this panel cannot know in advance.

### One palette, and it is the statistics and politics pages'

There was no theme resource and no palette. Every page picked its colours at the point of use, so
the same thing was spelled a different way on every page. A dim explanatory line was written
eleven ways — `0.62,0.62,0.70` · `0.62,0.68,0.80` · `0.65,0.65,0.72` · `0.68,0.72,0.78` ·
`0.70,0.72,0.78` · `0.70,0.75,0.85` · `0.72,0.76,0.84` · `0.74,0.78,0.88` · `0.75,0.75,0.75` ·
`0.60,0.66,0.76` · `0.6,0.6,0.66` — a good reading six ways, a bad one seven, and several of
those differences are below what anyone could see anyway. None of them meant anything: no page
chose its grey to say something another page's grey did not.

`UIPalette` is the whole set, and the values are not new. They are the ones the **statistics and
politics pages** were already using, which is where the look everything else is being brought to
came from; the roles are named after what those two pages use them *for*, so a page that needs
"the colour of an explanatory line" asks for `DIM` instead of inventing a grey. Three surfaces
(`SURFACE`, `RAISED`, `BORDER`), six weights of text (`TITLE`, `VALUE`, `TEXT`, `HEADER`, `DIM`,
`DISABLED`), four readings (`GOOD`, `WARN`, `BAD`, `NEUTRAL`), and the statistics page's seven
series colours, so that a resource is the same colour wherever it is named — science was green on
the graph, one blue in the research tree, another in the build panel and a third on the timeline.

The amber is the one role the reference pages had no reading for, so it is taken from the
statistics page's compute series: `WARN` and `COMPUTE` are deliberately the same colour, and
`verify_menu_palette` allows that one pair and no other.

**Colour that carries meaning is not in it.** A star's spectral class, a world's crust and mantle,
a compound, a polity's banner, the category hues in `BuildingData`, `PoliticsData` and
`GameEvents` — those are data about the thing being drawn, not the colour of the window it is
drawn in. The test's `DATA` list names the scripts that hold them; everything else in the project
is swept for spelled-out colours, and a greyscale literal is allowed through as what it is, an
opacity rather than a hue.

Three things had to happen, and the third is the one that looked like success while doing nothing.

- **The pages.** `Game._restyle_menu_panels()` paints every menu panel `SURFACE` with a `BORDER`
  outline. Only the colours and the corners are written: `UIPalette.repaint()` reads the content
  margins off the theme's stylebox and writes them back, because those margins are what space a
  panel's children and a fresh `StyleBoxFlat` has none. The planet panel's six tab pages are
  given a **clear** fill instead — each covers the wrapper's content area exactly, so painted
  they hid the wrapper's outline behind themselves and bordered they would have drawn that
  outline six times, once per tab. The wrapper's frame is split across two styleboxes so it goes
  round the whole thing: the tab strip carries the top, left and right, the page below it carries
  the left, right and bottom, and the seam where they meet is the one edge neither draws, so the
  open tab joins to its page across it.
- **The controls.** Everything nobody had styled by hand — every button, dropdown, text field,
  list, slider, scrollbar, popup and dialog — was drawn in Godot's **default** theme: translucent
  neutral greys. On a navy UI those read as grey-brown boxes you could see the solar system
  through, and there are far more of them than there are hand-styled labels. `UIPalette.theme()`
  builds one `Theme` from the palette, and every box in it is a **recoloured duplicate** of the
  default theme's, so the margins, border widths and sizes that lay the controls out are exactly
  what they were. Two surfaces do nearly all of it: `RAISED` for a thing you press, `SURFACE` for
  a thing you type in or read a list out of, with a faint edge so it is visible on a page of the
  same colour. A slider's knob is an icon, not a box, and the default draws it white at 75%
  opacity at rest (37% disabled), so the track showed through it; `_knob` repaints the default's
  fully opaque hover disc in `TEXT` at rest, `TITLE` under the cursor and `DISABLED` when disabled.
- **Getting the theme to them.** A theme flows down the **Control** tree. The whole game UI hangs
  off `CanvasLayer`s, and a `CanvasLayer` is not a Control, so it cuts that chain: a theme set on
  the root `Window` reaches a Control parented straight to the window and nothing else — measured,
  not assumed. `GameSession` sets it on the root *and* hooks `node_added`, giving the theme to
  each Control whose parent is not a Control; everything inside such an island inherits as usual.
  Hooking the signal rather than sweeping once means a dialog built later — the save dialog, the
  encyclopedia, a trade offer — is dressed on the way in instead of having to remember to ask.
  Godot has no runtime setter for the project theme, which is the only thing that would have made
  this unnecessary.

Four views still paint their own background in `_draw` rather than carrying a panel: the star map,
the galaxy map, the galaxy debug grid and the evolution tree. Their fills come from `UIPalette`
too, except the star map's, which is deliberately **black** — it is a view of the sky. The test
pins that list, so a page that paints nothing at all shows up as a new name rather than as a hole.

Two colours in the game are not the palette's, both on the extinction screen: the header red and
the cause orange. `UIPalette.BAD` is the colour of a reading going the wrong way, which is not
what that is — it is the end of the run, and the one moment the UI is allowed to raise its voice.

**The statistics page's own legend was inverted**, which only showed up once everything else had
been brought onto it. The seven toggles start pressed, and `font_pressed_color` was white while
`font_color` was the series colour — so every button started white, the legend was blank, and a
line's colour appeared exactly when that line was switched *off* the graph and no longer drawn.
The two are the other way round now, with a series that is off reading `DISABLED`.

### The chrome: the frame, and the four readouts

**The light-blue border only ever showed two of its eight edges.** The top bar and the sidebar
button strip are plain containers that cannot take a background, so each is drawn over an opaque
backing `Panel` whose `StyleBoxFlat` supplies both the fill and the outline. A `StyleBoxFlat`
draws its border at the panel's **own** edges — so growing a bar's rect by the 6 × 4 backing
margin, which is what gives the content breathing room, moved those edges off the screen. Both
bars sit flush against the window: the top bar spans the full width at y = 0, the sidebar runs
down x = 0. What was left visible was the top bar's bottom border and the sidebar's right
border, which read as two lines across the middle of the screen rather than an outline around
anything.

Two things were needed and the first alone is a trap.

- **Clamp the backing to the viewport** (`_fit_bar_bg`). Pull the edge back on screen and the
  border comes with it, because the border is drawn at the edge.
- **Inset the bar stack by the same margin.** After clamping, the top bar's left border measured
  *0%* visible: `TimeBox` is a `PanelContainer` painting its own opaque stylebox flush at x = 0,
  directly over a 1px border at x = 0. The sidebar's left edge was 76% — the gaps are between
  buttons. So `VBoxContainer3` is inset by `BAR_BG_PAD` on the **left and top**, which is where
  the bars are flush and their children paint. Right and bottom are left alone deliberately: the
  top bar's children are left-aligned and the sidebar's buttons stop well short of the bottom,
  so the backing is all that paints there and those borders were already clear.

The seam needs nothing. The sidebar's backing still reaches up into the top bar's and draws its
top border there, but the top bar's backing is opaque and drawn after it — both were moved to
index 0, which left the top bar second and therefore on top — so the line is covered and the two
read as one L of chrome sharing a single edge.

Three things are measured off each other rather than set twice, because a pair of constants that
have to agree is a pair that will drift:

- **The corners are square** — the bars', and the menu panels' with them. A 4px radius on an
  edge flush with the window reads as a nick out of the frame, and a rounded page inside a square
  frame reads as two different UIs. The panels carry a backing three different ways: a plain
  `Control` with a `PanelBackground` behind it (square where it is built), a `PanelContainer`,
  and the planet panel's `TabContainer` — the last two take theirs from Godot's default theme,
  which rounds it by 3px. `Game._restyle_menu_panels()` overrides that per panel, on a
  *duplicate* of the stylebox (`UIPalette.repaint()`): the one the theme hands back is shared by
  every `PanelContainer` in the game, down to the row backings inside the pages, and squaring it
  in place would square all of them from whichever panel asked first. It sweeps the sidebar's
  own children rather than a list of names, so a page added later is square without anything
  being remembered. The same sweep is what paints them (see the palette, above).
- **A page MEETS the sidebar's border, on the same line.** The pages are siblings of the button
  strip in an HBox, so what separates them is the container's separation — 4px from the theme,
  while the strip's *backing*, which is the thing carrying the border, hangs `BAR_BG_PAD.x` = 6px
  further right. At 4 every page opened 2px inside the sidebar's outline and drew over the middle
  of it. At the overhang exactly it would start one pixel *past* that outline, which now that
  every page draws an outline of its own is two parallel lines a pixel apart. The separation is
  one less than the overhang, so a page's own left border lands on the sidebar's right border,
  and since the backings sit at index 0 the page is drawn over it: one line, in one colour. The
  menus touch the chrome rather than floating beside it.
- **Every page fills what is left of the window.** The compute and automation pages set a
  `custom_minimum_size` and no expand flag, so the HBox handed them their minimum — 620 and 820
  of a 1920 window — and they stopped two fifths of the way across. Invisible while the pages
  were translucent; once they were opaque navy it read as a panel that had failed to load. The
  minimum is a floor now and both expand, like every other page.
- **The buttons are exactly as wide as the clock above them, in a gutter the same on three
  sides.** The clock and the button strip are the only things in the top-left corner and they
  start at the same x, so anything other than the same width there reads as one of them having
  been mis-measured. What used to be lined up was the sidebar's *backing* against the clock's
  right edge — the same alignment seen from the other side, and it left every button 6px short
  of the box above it, which is what the eye actually reads: filled rectangles, not the line
  drawn around them. The strip is sized from `TimeBox`'s measured rect
  (`_match_sidebar_to_clock`), the backing hangs `BAR_BG_PAD.x` past the buttons — the same
  gutter it keeps on their left — and the pages that meet that border follow it out. Writing
  `custom_minimum_size` emits `resized`, which re-enters the layout pass, so it only writes a
  real change; otherwise the two bounce every frame.
- **And that gutter is kept above the first button.** The strip's top is exactly where the top
  bar's border ends, so the buttons started *on* that line: air to their left and right, none
  above. A `VBoxContainer` has nowhere to put a margin, so the gap is a spacer child — sized to
  the pad *less the strip's own separation*, which is already part of the gap a spacer makes.
  The backing paints behind it, so what it adds is chrome rather than a hole.
- **The planet panel keeps one margin from the chrome on both sides** (`PLANET_PANEL_GAP`). Its
  top was a hard-coded 52, from when the bar ended there; the backing now reaches 58, so the
  panel had been starting four pixels *inside* the chrome. It is measured off the backing and
  re-measured each layout, and the panel's **height** is carried across the move — setting the
  top without the bottom silently shortens it once, permanently, which is the kind of loss a
  test comparing the height against itself can never see.
- **The launch panel rides the same line.** It carried the same stale 52 and is placed from the
  same measurement now (`_layout_menu_panels`). It opens against the same edge of the screen as
  the planet panel, and two panels sharing an edge six pixels out of step read as one of them
  having slipped. Only its top is written: its bottom is anchored to the window.

**The four resource readouts were panels that moved.** Each was a `PanelContainer`, so a bar that
is already a panel carried four more sunken boxes bolted onto it. They were added straight to the
top bar's HBox, so they packed against the speed buttons and left the right half of the bar
empty. And each was as wide as its text.

That last one is the same `Label` rule as the bullet above, in the place it does the most damage:
a `Label` reports a minimum size that fits its whole string and a container honours it, so
`9.4 TJ / 301.0 TJ` made Energy wider than its neighbours and **every** readout jumped sideways
when a figure crossed into another SI prefix. These are numbers that change constantly and change
width by nature, on a bar across the top of the screen.

So: a `MarginContainer` with no stylebox at all (the bar behind it is the surface); one
`ResourceRow` that expands, with all four sharing it at equal stretch ratios; and `clip_text` on
every label so the text is out of the minimum-size calculation entirely. The clock's spacer
became a fixed 16px gap — a second expander would have split the leftover space with the row and
reproduced the bunching.

`verify_top_bar_chrome` measures the rects. Worth knowing why it asserts the *minimum* sizes and
not only the laid-out widths: at 1920 wide an equal quarter of the row is ~478px, wider than
anything a figure can spell, so the boxes stay equal on expansion alone and the width assertions
cannot fail. It is on a narrow window, where the share drops below the text, that the minimum is
what decides — so that is what the test pins.

**The selector is in the Launch panel**, under the Cost block it explains — a colony ship's
vehicle count is mostly the people in it, and `_mission_rockets()` folds the founder group's
mass multiplier in for that mission only. It is shown for a Colony Ship and nothing else, since
no other mission carries anybody. Game owns the order and the panel only asks: the dropdowns are
moved by the push that comes *back* from `set_colony_stock()`, guarded by `_stock_quiet` so the
push is not mistaken for the player touching the control, which would otherwise loop. A refused
order therefore leaves the dropdowns where they were rather than showing a selection the
simulation never accepted. `stock [founders] [traits…]` in the dev console does the same job —
naming any trait replaces the whole set, and `none` clears it.

**A menu of checkboxes, not a dropdown**, because a stock holds a *set* now and a dropdown can
only say one thing. It keeps the one-row layout the 400px column has room for: the button shows
what is ticked, the sequences are behind it, and `hide_on_checkable_item_selection` is off so
picking three traits is three clicks rather than three trips. A sequence nobody holds is
**greyed** rather than silently snapping back, which would read as a bug.

### The menus make a noise

`models/freesound_community-menu-select-sound-100466.mp3` is one take of somebody using a menu:
a blip at 0.045 s, a second of silence, five more between 0.907 and 1.549 s, and a different,
lower one at 1.624 s. **That is two sounds, not seven.** The six are the same 523 Hz waveform —
they correlate at 0.99–1.00 against the first once the lag between them is taken out, and share
their four strongest partials — and only the last is another, an octave below at 262 Hz, which
correlates at 0.07. The right channel carries the same hits a shade quieter with nothing hidden
in it. `tools/cut_ui_sounds.py` measured that and cuts and cleans the samples. Re-running
it prints the table again and writes the same bytes; the .wav files are committed, so nobody needs
ffmpeg.

**Eight samples**: `sounds/ui_move_1..4.wav` are four separate takes of the repeated blip and
`sounds/ui_select_1..4.wav` the one low hit four ways, each with one small treatment — as it is, a
tighter decay, a softer attack with a longer decay, a faint second harmonic — envelope and
overtone rather than EQ, because both blips are near-pure sine tones and filtering them changed
nothing measurable. Every one is a single blip: one attack, one decay to silence.

**Cleaned.** The old cuts started on 16 ms of mp3 pre-echo (the take's silence is digital zero,
so the smear ahead of the attack was the coder's, and it made the click late), and stopped at
122 ms while still ringing at −46 dBFS. Each now starts half a millisecond before its attack,
follows its decay down 54 dB before a 15 ms fade, loses DC and anything under 40 Hz, and is
stored as 16-bit PCM — the importer's default, QOA, is lossy, and grain in a quiet tail is what
the cleaning removed.

**One kind of control, one sound.** Each kind has a sound of its own — one sample, one pitch, one
level, in `UISound.SOUNDS` — set on a player of its own once and never changed. Nothing is drawn
at random and nothing plays later on its own, so a tab sounds like a tab every time and like
nothing else:

| kind | note | what it is |
|---|---|---|
| `TOGGLE` | C6 | a check box, a switch, a button that stays down |
| `TAB` | G5 | a tab; one of a radio group of buttons (the speeds) |
| `ROW` | E5 | a list or tree row, a fold, a link, a timeline card, a star, a world, a launch row |
| `MOVE` | C5 | going somewhere — sidebar pages, research nodes, a dropdown opening — **the default** |
| `ADJUST` | G4 | a slider let go of, a spin box's arrow |
| `PICK` | E4 | an entry chosen out of a dropdown (and the two tree pickers that stand in for one) |
| `SELECT` | C4 | doing something — build, demolish, launch, research, trade, automate, save, confirm |
| `BACK` | G3 | leaving — cancel, close, back, dismiss, quit, a click outside a dialog |
| `DENIED` | G3 | a press on a switched-off button: the tighter sample, 5 dB down |

**All one chord.** Every note is a C, an E or a G — the C major triad, both samples being Cs
already — in just tuning (4:5:6), since between pure tones an equal-tempered third beats. Any two
of them make a third, fourth, fifth, sixth or octave, so every run of presses in any order is a
sequence of tones of one chord, and there is no dissonance to resolve. Lighter things sit higher,
weightier ones lower.

**One press, one pulse.** A click can reach more than one signal — a tree heading clicked is both
selected and folded, a button's handler may play something itself — so `UISound.play()` sounds
at most one note a frame, the first.

The class of a control says its kind (`UISound.kind_of()`); what it cannot say is whether a plain
button goes somewhere, does something or leaves, so a button says `SELECT` or `BACK` with
`UISound.mark()`. A mark is read up the ancestor chain, so marking a panel marks the plain buttons
in it, and a control's own mark wins over everything. A dropdown's button is in toggle mode, to
stay down while its menu is open, and is told apart from a real toggle by its class.

**Controls are connected through `SceneTree.node_added`, not at the places they are built.** Half
the buttons in this game are made in a rebuild — every recipe row, research node, cargo line and
star-map entry is thrown away and made again when its panel refreshes — so a list of call sites
would have been a list to keep up to date for ever. What answers a click: `BaseButton`
(`pressed`, and `gui_input` for a click on a switched-off one), a `TabContainer`'s `TabBar`
(`tab_clicked`, **not** `tab_changed` — the game switches tabs itself and that is not a click),
the `PopupMenu` a dropdown opens (`index_pressed`), an `ItemList`'s rows (`item_clicked`), a
`Tree`'s rows (`item_mouse_selected`, `button_clicked`) and its fold arrows (`item_collapsed`, but
only in a frame the tree took a click or a key in — building a tree folds things too), a slider let go of
(`drag_ended`, only when the drag moved it — a sound per step of a drag is a machine gun), a
`SpinBox`'s arrows (a press on the box itself; one on its text goes to the LineEdit inside), a
link in a `RichTextLabel` (`meta_clicked`), and an `AcceptDialog`'s title-bar close
(`close_requested`). The few things clicked that are not controls — a timeline card, an evolution
node, a star or region on a map, a world in the 3-D view, the dim backdrop behind the
encyclopedia and the star map's dialog — call `UISound.play()` themselves, and the two tree pickers
(`LaunchBodyPicker`, `CargoPicker`) take `UISound.own_sound()` and play `PICK` and `ROW`
themselves. `CargoPicker` is the goods menu wherever goods are chosen: the Supply Run, its
automation rule, and both sides of a trade proposal, where energy and science get an
"Energy & Science" heading ahead of the Inventory's and the panel fills the right-hand column
(`column`: what is held on the offer side, the partner's price per unit on the request side).

Two things the wiring has to get right, both of them asserted in `verify_ui_sound.gd`:

- **Nothing is connected to `mouse_entered` or `focus_entered`.** A menu that sounds when the
  pointer crosses it is a menu that sounds continuously.
- **A control that re-enters the tree is not wired twice.** A button is safe either way, since
  Godot refuses a second identical connection — but most of the rest are connected through a
  lambda, and a fresh lambda is never equal to the last one, so without the `ui_sound_wired` mark
  they would gain a connection every time they moved.

The players are `PROCESS_MODE_ALWAYS`: the pause menu is a menu too, and the game is paused behind
it. Each rings up to four notes at once, so a quick run of presses rings on rather than each
cutting the last off.

### Pickers that drive a hidden OptionButton

The launch panel's origin and target, and the Supply Run's hold — in both the launch panel and
a standing automation rule — are chosen from a `Tree` in a popup rather than a flat dropdown:
bodies with each moon folded under its planet (`launch_body_picker.gd`), and cargo filed under
the Inventory tab's headings, by name, with what the origin holds of each (`cargo_picker.gd`).
The hold used to be one list of the origin's whole inventory sorted by **formula**, so "Al" sat
between "Aerogel" and "Algae" and the thing worth sending was somewhere in a scroll of sixty.

Both **drive** the OptionButton they replace rather than replacing it. The option stays, hidden,
holding the selection by its original item text, so every reader of `get_item_text(selected)` and
every listener on `item_selected` is untouched; a pick is `option.select(i)` plus the
`item_selected` the option would have sent itself. The cargo picker looks the option up by key at
pick time rather than by a stored index, because the panel can repopulate it under an open menu.

**Picks hang off clicks and Enter — `item_mouse_selected` and `item_activated` — not
`item_selected`.** That one fires when the highlight *moves*: on every arrow key, so the menu
picked and shut on the first press of one, and not at all for a click on the row already
highlighted — which is the current pick, so choosing what was already chosen left the menu open
and silent where every OptionButton closes and clicks. `verify_cargo_picker.gd` drives both with
real mouse and key events pushed into the popup; a programmatic `select()` would not have shown
either fault.

### The wheel stays in the window it is over

**A STOP control does not stop a scroll.** `mouse_force_pass_scroll_events` is on by default, so
a wheel event goes on up the parents of the control under the mouse until one accepts it, and
from the top of a CanvasLayer to `_unhandled_input`. A page, list or scrollbar takes a notch's
press, to scroll, and not its release, and the camera zooms on the release (`camera_3d.gd`). So
every notch over the encyclopedia zoomed the planet behind it, and so did every notch over its
dimmed backdrop, which was meant to swallow exactly that. The two full-screen overlays, the
encyclopedia and the trade window, turn the flag off on their backdrop and their window, and stop
every wheel event that reaches them; the sidebar pages each accept wheel events in `_gui_input`
for the same reason. `verify_overlay_wheel.gd`.

### Opening the Infrastructure tab

It froze the game for about two seconds, and it was two things.

**Symbols the UI font does not have.** Godot's built-in font (Open Sans) has no arrows,
triangles, ⚙ or ✕, and with nothing else to try, every piece of text containing one made Godot
ask the operating system which installed font had it — afresh each time, about five milliseconds
a label, some thirty times plain text. The tab has a "↑" on every upgrade button and a "▶" and
"⚙" on every card. `UIPalette.font()` gives the **engine's** font the two fonts that search was
landing on anyway (DejaVu Sans, and Noto Sans Symbols2 for ⛓) as fixed fallbacks, which are
consulted before the search is reached. It has to be the engine's font, in place: a control lays
its text out once as it enters the tree, *before* its theme reaches it, with the engine's font, so
a fixed copy handed to the theme sped up the second layout and left the first, which was the slow
one. The search stays on as the last resort, so an uncovered character is still drawn — slowly —
and `verify_ui_font.gd` sweeps every string literal for characters outside ASCII to make sure
none takes that path.

**Building what nobody has opened.** The list built every level of every building — about 3 200
controls — for a tab that opens with every card folded. A card's levels are now built the first
time it is opened (`BuildPanel._fill_card`), from the latest entries `apply_counts` has handed the
family, so a card opened an hour later is current. `apply_counts` used to decide a rebuild was due
by counting rows against the catalogue; with cards unopened that never matches, and would have
rebuilt the list on every refresh, so it compares the catalogue's **shape** — every level's name and
availability — instead.

Together: 1.9 s to about 35 ms.

**One card open at a time, and an orbital one points at its lane.** Opening a card shuts the one
open before it (`BuildPanel._set_open`): the list is long, two open cards are two screens of
levels, and the card being read is the building in focus. The panel says which that is —
`focus_changed`, the one open card while the panel is on screen, nothing when it is shut, hidden
behind another tab or closed — and Game hands it to the body (`Planet.highlight_infra`). If the
body has a lane for it, that lane's structures are washed light green through their
`material_overlay` and the lane itself is traced in a light blue line; a building with no lane
there, including the two ground types on a rocky world, lights nothing. The line is what makes it
findable: a structure is 7 % of its body across, a few pixels from anywhere the whole planet fits
on screen, and before the first is built there is nothing to wash. Both are unshaded, against the
sun-only rule, because they are the panel pointing at the scene rather than part of it. The open
card survives a rebuild of the same world (research landing, the tab coming back) and is dropped
for another. The belt's lanes ring the Sun under a key of their own, so Planet's lane loops leave
them alone, and are found through `_lane_node()`. `verify_build_focus.gd`.

### Colonies have an economy, and can be shipped to

Interstellar colonies could not be traded with at all: the star map's Trade button was greyed
for anything colonised, and there was nothing on the other side anyway. A colony held no
inventory and produced nothing, and `trade_holdings()` returns the **civilisation-wide** energy
and science pools for every world — so a trade would have moved a number to itself.

**A colony mines its own system, unasked.** `_advance_colony_economy()` gives a slice of the
colonies another span of output each tick, into `compound_inventory` keyed by the star's name —
the same per-world store Earth and the planets use, so this needed no new machinery. Output is
population × `COLONY_YIELD_PER_CAPITA` × maturity, where maturity is the Dyson swarm the colony
has already been growing from its founding year. Which three materials a system yields is rolled
from its own name, so every colony has a character and the galaxy is worth shopping around in;
the systems are not modelled in enough detail to derive a real composition, and inventing one
per star would be a worse lie than an honest roll.

They stockpile without being told to because that is the only thing that makes sense at eight
hundred years round trip: a colony cannot be managed, only traded with, and what it has when a
request arrives is whatever it has been doing since anyone last looked.

**The economy itself is not where the cost was.** `_advance_colony_economy()` is a round-robin
slice and measures flat at 0.5 ms whether there are two hundred colonies or twenty thousand.
What slowed down was `_update_population()`, which walks every inhabited world every **day**: the
stock lookup added to it called `StockData.normalise()` seven times per world — `stock_of` once
and each of the three multiplier accessors twice, via `realisation_of` — each allocating a
dictionary and scanning the id tables linearly. At twenty thousand colonies that was **677 ms a
tick**.

Four changes, each measured:

- `normalise()` hands back a record that is already well formed **as it is**, allocating nothing.
  That also matches what the callers want: the adaptation pass and `direct_lineage` both mutate
  what they are given and write it back, which is a no-op once they are the same object.
- `found()` and `baseline()` return **complete** records, so they hit that fast path. Built
  short, they were rebuilt on every read — which is why the first version of the fast path never
  fired.
- The id tables are **indexed, not scanned** (`_by_founders`, `_by_strategy`).
- `_update_population` works the three multipliers out **inline**: `stock_of` is a plain lookup
  rather than a re-validation, and the one float `realisation_of` would re-validate a whole
  record to read is read directly. Nothing in the loop allocates.

677 ms → **69 ms** at twenty thousand colonies, against a 37.6 ms floor measured with the stock
work stubbed out entirely — so the feature went from ~640 ms to ~31 ms of that tick.

**At 1x the clock advances four simulated days a second** (`TIMESCALE_BASE` = 0.25 s/day), so a
day that costs 50 ms is 200 ms of work a second — sustained judder, not an occasional hitch.
That is what a late game felt like, and the per-day loops are where it was.

**The colony economy made an old O(worlds) walk expensive.** `_player_item_count()` sums one
crafted item across every world's inventory; `compound_inventory` held ten worlds before colonies
had an economy and fifteen thousand after. It is called twice a simulated day through
`_mc_staffing()` alone — `_refresh_stats` and `_process_production` — and three more times
whenever the star map refreshes.

It is now driven from `_home_worlds()` (Earth plus the in-system colonies) rather than filtered
out of `compound_inventory`, because walking fifteen thousand entries to reject all but ten costs
the same as walking them to add them up. That is also the **correct** answer, and the trade
system is the proof: a consignment from a colony exists precisely because what it has mined is
not yours until it has been flown home. Counting those stores as on-hand would say a robot four
hundred light-years away is on the factory floor. The count and `_consume_player_item` walk
`_home_stores()`, which is `_home_worlds()` mapped onto inventory keys and de-duplicated: a
colonised moon is listed by its own id, but its goods are under its planet's key. What can be
spent is exactly what was reported. `_mc_staffing` counts the solar system's people for the same
reason, not `current_population`. `_mc_staffing` 7.9 → 0.002 ms; `_refresh_stats` 8.4 → 0.14;
`_process_production` 8.4 → 0.22.

**The population pass is sliced.** A colony is grown once per cycle of `POP_SLICES` (8) ticks
with the whole cycle's span at once, which is **exact**: logistic growth in closed form composes,
so `k/(1 + (k/p − 1)e^−rt)` over 8t is what eight steps of t give. It holds only where *k* held
across the span, so solar-system worlds — whose capacity moves as things are built on them — are
still grown every tick; there are ten of them.

The weighted sums accumulate across the cycle, each world contributing **once**, and are
published when it closes, so there is no running total to drift and no resync. A colony's visit
is its contribution; a solar-system world is visited every tick and so contributes on the closing
tick — counting it on each visit inflated the headcount eightfold, which is what
`verify_population_slice` caught. The headcount itself is carried by the deltas of what actually
changed and so stays current every tick; the weighted figures lag by up to one cycle, which is a
fraction of a percent on quantities that move on geological timescales.

`_update_population` 43.7 → 16.6 ms, `_consume_food` 5.4 → 0.01 ms (driven from the fed worlds
for the same reason as the item counts). A simulated day at fifteen thousand colonies: **67 → 17.5
ms**.

**The day tick's own loops were the rest of it.** `_update_population()` and `_consume_food()`
walk every inhabited world every simulated day, and at twenty thousand colonies they were
rebuilding the same answers each time:

- `_inhabited_worlds()` builds a fresh Array *and* a fresh Dictionary of every world per call —
  ten milliseconds a tick to restate what `world_pop` already says. Both loops now walk
  `world_pop` itself; entries are only reassigned, never added, so iterating while writing is
  safe, and anything to drop is collected and erased afterwards.
- The stale-entry prune was a second full pass over `world_pop.keys()`. It is folded into the
  pass that was walking those worlds anyway.
- `_total_population()` was called **three** times a tick for one figure — once for a bool
  ("is anyone left anywhere", which a tick-old number answers just as well), once at the end of
  `_consume_food` (starvation only ever takes people, and only from the few worlds fed from a
  stockpile, so the difference is known without counting again), and once in `_refresh_stats`
  for `galaxy_population`.
- `_consume_food` turns interstellar colonies away **first**, before reading a population and
  clearing a famine record for tens of thousands of worlds it was about to skip.
- The strategy table and the diversity constants are hoisted out of the loop: a static call and
  a constant read on another class are not free in GDScript at twenty thousand iterations.

Per simulated day at twenty thousand colonies: `_update_population` 677 → **48 ms**,
`_consume_food` 11.3 → **3.9 ms**, `_refresh_stats` 4.1 → **0.07 ms**.

What remains is the per-world floor — about a dozen dictionary operations and fifteen float ops,
~2.4 µs each. Cutting it further means visiting a slice of worlds per tick rather than all of
them, which the closed-form logistic makes *exact* (it composes over Δt), but which needs a
parallel key array to slice a Dictionary and running totals with a periodic resync, since the
weighted compute and life sums need every world. That is a different kind of change and has not
been made.

**A consignment is not a negotiation.** Whether the star is a colony of ours branches the whole
trade path: there is no alignment to reveal, no standing to earn and no accept ratio, because
there is nobody over there to haggle with. It goes by what Sol believes (`_believed_colony`), as
the map does, so a colony that seceded before the news is in is still shipped to as ours. A
proposal records `own` when it is sent, so one to a colony destroyed or seceded while it was in
transit still comes back as a consignment, to a colony that is gone or no longer answers.

**It is settled when it lands, one crossing out** (`_deliver_consignment`), not when the reply is
home: the colony takes what is sent, its loyalty answers, and the request is filled from its
stores as they are that day — both halves for real, the request **filled as far as it goes**
rather than refused, because nobody over there decided anything. A colony that seceded or died
after the goods landed still sends back what was collected; one that was gone first returns them.
The reply home (`_resolve_own_colony_trade`) only unloads. Energy, science and minerals cannot
be sent (`own_consignment_refusal`): they are pools the whole civilisation shares, so a
"consignment" of them landed back in the pool it left, and bought loyalty for the price of the
transmission.

**Mass costs energy to move, and that is what stops this being teleportation.** A message is
cheap; a consignment is kinetic energy per gram at a fraction of *c*.
`CONSIGNMENT_ENERGY_PER_GRAM_LY` is charged on both directions up front — the far end cannot be
asked to find the energy, because by the time it hears the request this civilisation may not
have any. Energy and science weigh nothing and are not freighted at all; they are a
transmission, already paid for. The consequence is the point: bulk material trade between stars
is unaffordable on a planetary grid and becomes ordinary once a star has been enclosed, which is
exactly when a civilisation could really do it.

Diplomacy stays shut for your own colonies — Contact, Alliance and Declare war have nobody to
address — and the button reads "Ship…" rather than "Trade…".

### Writing a sequence: Synthetic Biology

Until the research, the only sequences a civilisation has are the ones its colonies worked out
over three hundred thousand years of isolation and sent home — `lineage_archive` is the only way
to hold one.

`can_engineer_lineages()` (gated on `synthetic_biology`) is the difference between being *given*
a sequence and *writing* one: any trait in the table can be written from first principles and
put into any world, without waiting on anybody's colony.

**What it does not buy is instant people.** The sequence is information; getting it into a
living population is still a couple of generations of germ-line work, so an engineered splice
takes exactly the `SPLICE_YEARS` a traded one does. Having the answer was never the slow part.

The control lives on the **Population tab** of the planet panel ("Applied genomics"), the
in-system counterpart to the star map info box's splice dropdown for a colony. It is **hidden**
rather than greyed before the research: a permanently disabled control teaches less about why
the trait system works the way it does than one that is not there yet.

`splice_block_reason()` is the single test behind the offered options and the action, so the tab
cannot offer a splice the simulation would refuse — and the refusal before the research names
both ways out, the research and a colony that worked the sequence out.

### Trading sequence data with your own colonies

A colony four hundred light-years out is yours on the map and autonomous in every way that
matters: the round trip is eight hundred years. What can usefully cross that gap is not ore — it
is **information**, which has no mass and is the whole of what a written sequence is. Genetic
data is the one cargo interstellar distance does not make absurd, which is why this is the shape
the trade takes.

**The clocks are the design.** `_advance_lineages()` gives a slice of the settled worlds another
span each tick, and three things happen on wildly different timescales:

- **Variation recovers** by mutation toward what a native population carries
  (`DIVERSITY_RECOVERY_YEARS`, 3 Myr). A thin founder group is not thin forever; it just spends a
  geological age being so.
- **A splice in progress finishes**, in `SPLICE_YEARS` — **40 years**, scaled a little by the
  population's variation. This is the point of traits being spliced rather than bred: the system
  this replaced moved a population by *selection* and took 2 Myr to do it, which a run measured
  in millions could manage perhaps twice. At decades it is something the player does and then
  sees.
- **A distinct colony writes a sequence of its own**, one per `DISCOVER_YEARS` (300 kyr) however
  many of them a single visit of the sliced pass spans, picked by a
  deterministic roll on the world and the year so a reloaded save discovers the same thing. This
  is the slow clock that is left, and deliberately the only one: **having** a trait is the scarce
  thing now, not distributing one. A colony with its own laboratories and nobody to share with is
  the only way a sequence enters the game that nobody wrote — and it is what gives the player
  something to ask for. A colony founded already carrying `MAX_TRAITS` never writes anything,
  which is the quiet cost of shipping a fully specialised seed: it has no room left to be
  surprising.

**The discovery is announced once per sequence, not once per colony.** Fifteen thousand colonies
will write Extended Lifespan thousands of times over a few million years, and every one after
the first is a second copy of something the player already knows they can ask for. `_trait_news`
(transient, not saved) holds the ones already reported, and nothing is reported at all once the
archive holds it.

**Distance is the price.** `request_lineage()` costs `2 × dist_ly` years, request out and data
back at *c*. In-system worlds answer instantly, which is correct rather than a special case. One
request per **world**, not per trait: everything that colony has written comes back in the same
transmission, because splitting it would be eight hundred years apiece for no reason.

**What comes back is the sequence.** Holding it in `lineage_archive` lets a colony ship be
founded carrying it and lets any settled world be spliced for it (`splice_trait()`). One splice
at a time per world — a second request replaces the first and starts the rollout again, because
half of one edit is not half of another.

**The offer lives on the system itself**, in the star map's info box, under the colony
infrastructure block — next to the distance that prices it. The button carries the wait rather
than hiding it in a tooltip, because the wait *is* the price: "Request lineage data (8.7 yr round
trip)" on a near colony, most of a millennium on a frontier one. Below it a dropdown lists what
can be spliced into the selected world.

Game is the authority for both halves. The panel emits `lineage_requested` /
`lineage_direct_requested` and shows whatever comes back, so an offer the simulation would refuse
is never clickable — and `lineage_block_reason()` is the single test behind both the greyed
button's label and `request_lineage()`'s refusal, rather than two copies of the rules that drift
apart.

Two implementation notes:

- **The pass is a round-robin slice** (`ADAPT_PER_TICK`, 64 worlds) because the roster runs to
  tens of thousands. Each world is credited with the span between *its own* visits — `dt × n /
  visited`, against the number **visited** and not against the cap, or a two-world civilisation
  advances thirty-two times too slowly.
- **`StockData.normalise()` carries `splice` / `splice_done` / `discover` through**, because it
  is the gate every stock passes coming off disk. Dropped there, a world two thirds of the way
  through a rollout would start again on every load.

**Traits are keyed by string id, deliberately.** The intended next half of this is trading
sequence data with other civilisations — a trait written by a population that lives somewhere you
do not. A trade has to name what it delivers across a save file, a light-delayed message and a
version boundary; a string does that and a row index does not. The multipliers in `TRAITS` are
stated explicitly rather than derived so that there is something to put a number against.

### Allegiance, and what you know about it

Two features that are one. A colony four hundred light-years out cannot be governed: every
order describes a four-hundred-year-old situation and every answer is four hundred years old on
arrival. An exchange is eight hundred years. What a distant colony has instead of a government
is a memory of one.

So **loyalty drifts at a rate proportional to distance** (`allegiance.gd`), and
`GOVERNABLE_LY_YEARS` sets the scale — a colony holds for roughly `GOVERNABLE_LY_YEARS /
dist_ly` years unattended:

| distance | unattended |
|---|---|
| 10 ly | ~200 000 yr — effectively permanent |
| 100 ly | ~20 000 yr |
| 500 ly | ~4 000 yr |
| 1 000 ly | ~2 000 yr — barely held |

**Genetics does not enter into it.** A colony spliced into something Earth is not drifts no
faster than one of unedited stock: what loosens the tie is the light-lag, and a sequence in the
genome does not lengthen it. (It once did, by the Jaccard distance over spliced traits; that
made splicing a political liability it had no business being.)

**The lever is supply.** A consignment landing with something in it restores `CONSIGNMENT_GAIN`, which is what gives
the colony economy a purpose beyond the materials it moves — a civilisation that trades with its
frontier keeps it. Nothing here is a hard timer: a supplied colony never falls and an ignored one
always does, and the distance decides how much attention "not ignored" means.

**Secession is immediate in the simulation and late in the readout.** At zero loyalty the colony
leaves `colonized_stars` on that tick, stops producing and growing, and becomes a state of its
own through `Polities.splinter_of()` with humanity as the parent race — the same route an alien
polity that outgrew its own light-lag already took. Its temperament is rolled; it **parts
friendly**, so it does not fire on us, accepts an alliance and trades at par. What it thinks of us
afterwards is what passes between us — a strike puts it at war like anyone — and the states that
break from it in turn roll their own. Its **lineage goes with it**: `_world_stock`
is erased, so a world that spent 300 kyr working out a sequence nobody else has takes it along.
That is the real cost of letting a colony drift.

But the player does not know. `believed_colonies()` is `colonized_stars` **plus every colony
whose declaration has not reached Sol yet**, and that is what the star map is given — so a
system that stopped being yours two centuries ago is still drawn as yours, because that is still
the last thing anybody heard. The simulation is always truthful; the UI is lagged. The gap is the
feature.

**What it has become arrives with the news.** When the declaration lands (`_secession_heard`),
the system is detected and its temperament and attitude confirmed, so the map draws it Friendly
(or Hostile, if we have struck it since) from that moment rather than Unknown: it is a human state,
and it says in our languages what it is. The same goes for any system a human state settles later.
`_note_detected` confirms a `_human_settlement`'s traits on detection, however it was detected, where an alien system
stays unknown until contact. A state destroyed before the word lands is never shown, and
`_sync_human_intel` brings an older save's heard secessions and detected human systems into line
on load.

**The post.** `_colony_news[star]` holds the report in hand (`at`/`pop`/`loyalty`/`gone`) and the
one still crossing (`tx`/…), both in one record because a late run holds fifteen thousand of
them. A colony broadcasts continuously, so the next sample is taken as soon as the last lands —
which makes the report between one and two light-crossings old, and its age is shown rather than
hidden ("as of 430 yr ago"). Advanced on a round-robin slice (`ALLEGIANCE_PER_TICK`) like the
economy and lineage passes. A seceded colony has left the roster that slice walks, so its last
report is landed by `_land_secession_news`, which keeps only the declarations still in transit.

**Deterministic things need no post.** `_colony_infra_at(star, obs_year)` grows the Dyson swarm,
telescopes and lasers from the founding year, so any past state can be computed without storing
it — exactly how `_alien_intel` has always lagged a neighbour's infrastructure. The player's own
colonies simply never used it, and now do: a frontier system is described as it looked when the
light left it.

### Somebody else's probes

The swarm is **exponential**. Every fixed-size antagonist in this game — a set number of
neighbours, an asteroid every few hundred thousand years, a salvo of missiles — becomes
proportionally smaller as it grows, and past a few thousand colonies none of them is a
consideration. A second self-replicating civilisation is the only opponent that stays the same
size relative to the player for ever, because it is running the same process.

The front itself is cheap: the galaxy is already a ~900-cell hex grid that saturates and
diffuses (`_update_regions`), and this is that automaton with one seed at the galactic centre.
**What did not exist was denial.** `_consider_target` asked only whether *we* had taken a star,
so a volume could be entirely somebody else's and the swarm would still fly into it. Now
whoever reaches a volume first holds it, both ways:

- the front's share of a cell is capped by `1 − _player_share(id)`, and a share it already
  holds is never cut back to that cap
- our regions grow only to `(1 − front_share(id)) × colonizable`, and do not spread into a
  cell past `DENIED_SHARE`
- `front_denies_pos()` rejects stars **and clusters** in cells past `DENIED_SHARE`

Which turns the swarm's greedy nearest-star rule from an invisible heuristic into a decision:
the nearest star stops being the right answer when the contested boundary is somewhere else.

**The rates are set from the crossing time, not picked.** Cells are 3 753 ly apart, so
`SPREAD_RATE = 2.5e-5` is one cell per 40 000 years — a front advancing at 0.094 c, which is
what a replicator that must decelerate, land, mine and build the next generation manages.
`CLAIM_RATE` is deliberately comparable, so a cell locks in ~50 000 years against 40 000 to
reach the next one and the contested band stays one or two cells deep. **That band is where the
game is**: faster and the front is a wall, slower and it never holds anything.

Sol sits ~26 000 ly out, which is about seven cells of runway:

| Setup | cells | solid | contested | nearest |
|---|---|---|---|---|
| Empty | 0 | — | — | — |
| Distant | 1 | 1 | 0 | 26 000 ly |
| Underway | 37 | 19 | 18 | 16 358 ly |
| Entrenched | 169 | 127 | 42 | 3 753 ly |

A head start is **filled, not simulated** — and as a *gradient*, since a cell `ring` out was
only reached `head − ring × YEARS_PER_CELL` years ago. One flat share made the whole radius a
wall; the gradient makes the interior solid and the frontier barely touched. `verify_vn_front`
asserts Sol's own cell is never denied at setup, because a head start that covered it would make
the run unplayable from the first frame.

**Its signature is light-delayed** like everybody else's, so a front seeded 26 000 ly away is
26 000 years old before Sol hears anything — and is already much nearer than where it appears.
That gap is the reveal, and it comes free from the rule already applied to alien signatures.

**`front_denies_pos` rejects on distance before it touches the hex grid.** `_region_id`
rotates into the galactic basis and rounds onto the lattice, and this is called for every
candidate star inside `_consider_target` — thousands of times per replication, tens of
replications a year. Added unguarded it took `verify_vn` from 189 s to 209 s against the suite's
240 s limit, and over it before the guard existed. Nothing nearer to Sol than the front's own
nearest cell, less a cell's reach, can be inside it; that is almost every candidate for almost
all of a run. The surrounding code defers its transforms for exactly this reason.

**`verify_vn` pins itself to an empty galaxy** (`setup = {"front": 0}`). Everything it measures
is how the swarm routes through unobstructed space — frontier distance, excess over the nearest
colony, whether an enclosed lineage retires — and a front taking the inner disk changes what is
being measured rather than testing it. `verify_vn_front` covers the interaction instead.

Four things that were wrong first time and are worth not repeating:

- `SPREAD_RATE` at `1e-3` was **3.75× lightspeed**, and a 200 000-year head start filled the
  whole galaxy including Sol's cell before the game began.
- The spread roll was salted on `front_year`, which never changes — so a cell either spread on
  its first tick or was frozen out of ever spreading. It is salted on `year`.
- `front_active()` tested `front_year >= 0.0`, and a head start puts the origin a long way BC.
  It seeded 883 cells and then reported no front. Hence `front_on` as its own flag.
- The denial went into the innermost targeting loop with no cheap rejection in front of it, and
  the only thing that caught it was a pre-existing test running out of time.

Advanced on a round-robin slice (`FRONT_PER_TICK`) like the economy, lineage and allegiance
passes: a full pass over 883 cells measured 2.5 ms, a quarter of the whole per-frame simulation
budget, for a process that moves on a clock of millennia. Sliced, 0.44 ms.

**The span is not allowed to change the pace.** `claimed_after` is the closed form of the
saturating claim, a visit credits a cell the time since its own last one (on the front's own
clock, so a cell seeded mid-sweep is not handed the whole sweep), and a cell pushes as many times
as `SPREAD_RATE × share × span` has earned (`FrontData.pushes`) rather than once at a chance
capped at a half. The statistical regions push by the same count. A million years of front
measures about the same in 45 000-year fast-mode ticks as in 5 000-year ones (201 cells against
167, averaged over four start years), where the capped roll gave 79 against 188.

**Drawn as territory, under everything else.** `front_map_cells()` hands the panel POSITIONS and
shares, never hex ids — Game owns the region grid and the map has no business knowing what a hex
is. The marks go down before the clusters and stars, so a star inside the front still draws as a
star over the stain saying who holds the volume around it. Cached behind the same camera key the
star and cluster passes use, with the frame origin on the same movement tolerance.

**Solid is exactly what is closed.** A cell past `FrontData.DENIED_SHARE` draws in
`FRONT_HELD_COLOR` and is the same test `front_denies_pos()` applies, so the map cannot paint a
volume as takeable that the targeting refuses. Contested cells draw dimmer, and only alpha is
scaled per mark — which is what lets `verify_vn_front` assert every mark carries the rgb of one
constant or the other.

**Our own regions are drawn the same way, in green.** Before, the front was the only territory on
the star map: pulled back to galactic scale, the regions humanity had settled showed as nothing,
though the galaxy map painted them green. So the race could be seen from one side only.
`held_region_map_cells()` hands over every tile we hold any of, in the front's shape, at the
galaxy map's own share (`frac`: the statistical region, or the colonies and clusters standing in
the tile, whichever is more), so the two maps paint the same tiles. Both layers go through
`_draw_territory()`, so the rule is one rule: solid past `DENIED_SHARE`, fainter below, alpha
rising with the share and fading with the detail band. Only the colours differ. The held green is
`STATUS_COL_HUMAN`, the colour our own stars already draw in, and the fainter one is that green
greyed the way the front's contested colour is its held one greyed. Ours goes down after theirs, so
a tile the two are splitting shows our mark over their stain. Each layer keeps its marks in its own
`TerritoryMarks`, so switching one off neither clears nor reuses the other's cache.
`verify_star_map_regions` covers it.

**An undetected front draws nothing.** `front_map_cells()` returns empty until `front_seen`, so
the first the player gets is the announcement; the stain appears afterwards. And it is a
galactic-scale object — the nearest cell is thousands of light-years out — so like the clusters
and galaxies it is only in band once the map is pulled back. At the default neighbourhood zoom
it is correctly culled, which the test asserts in both directions so the behaviour is recorded
rather than discovered.

**The galaxy map shows it too, on its own hexes.** The front spreads over the region grid, and the
galaxy map *is* the region grid, so there it needs no projection. Each tile carries a `front` share
in `galaxy_region_grid()`, patched in place on every read like the settled fraction, and
`galaxy_region_info()` gives the share to the tile's info row. The same rules apply as on the star
map: nothing until `front_seen`, the star map's two colours (`GalaxyMapPanel.front_fill()` borrows
them, so the maps cannot disagree), and solid exactly where `FrontData.denies()` closes the tile. It
draws under our own green because the two split one tile between them, and the legend appears
only while there is something on the map for it to explain. Before this the galaxy map drew a
tile the front held outright the same as an empty one. `verify_galaxy_map_front` covers it.

### Clusters are not stars

A cluster is a Voronoi territory of the home tile holding thousands of stars, too far to resolve
one by one. It is settled a share at a time (`cluster_colonized`) and **inhabited** a share at a
time (`cluster_aliens`) — the share seeded from the canon civilisation density over the cluster's
own volume, scaled by how crowded the setup screen asked the galaxy to be (`alien_density_scale()`
— "Alone" puts nobody in any cluster). `Game.is_cluster()` tells one from a star.

**No diplomacy with a volume of space.** Trade and alliance are refused outright: there is no
counterparty, only many. (They were already unavailable because a cluster never enters `_intel`;
what would have enabled them is populating clusters with aliens, so the refusal is now explicit
and carries a tooltip saying why.)

Weapons work, because they hit a *share* rather than a system — `_resolve_cluster_strike()`:

- **Relativistic missiles** each pick systems at random out of thousands. Most of a cluster is
  empty rock, so most salvos find nobody, and the card says so. This is the honest answer at
  cluster scale rather than a softened one: missiles are a system weapon.
- **Berserkers** spread rather than strike, so what they take scales with how much there is to
  eat (`cluster_alien_share` + `cluster_colonized`), a roll, and the number sent — with
  diminishing returns, so more always takes more but never all: 1 seed ≈ 2%, 20 ≈ 35%, 100 ≈ 83%.
  They are indiscriminate: the player's own share of that cluster burns with the rest.
- **Lasers** are one beam at one point, and say so.

### Reaching it

`missions.gd` defines mission types and, crucially, **what may fly where**: each carries a
`targets` rule (`any` / `world` / `surface` / `star`), and `MissionData.allows_target()` /
`allows_arrival()` are the single source of truth. Both panels grey out what those functions
refuse, and `Game._on_launch_requested` enforces them again because automation and the console
call straight in.

Flights are drawn by `satellite.gd`. A craft carrying a structure to the Sun flies to the berth
its cargo will occupy in the orbital lane (`Planet.infra_slot_world_pos`) and vanishes there —
aiming at the body's centre would send it through the star.

---

## 7. Invariants worth protecting

These are not style preferences; each was a bug.

1. **Nothing that must happen over time belongs *only* in `advance_day()`.** It never runs in
   fast mode, which starts at 1000x — year 2100, well inside a normal run. UI refreshes go in
   `_update_hud()` or the throttled pass; anything on the year clock needs a call in
   `_on_years_advanced_fast()` as well. Three bugs have had exactly this shape: two hidden panels
   and, until now, every in-system flight, which stayed aloft forever above 100x.
2. **Roster-derived state must be rebuilt after a load**, before the first unpaused frame — a load
   leaves the game paused and `_process` returns early while paused. Related: anything reading the
   roster during a load must run *after* the roster is restored. `_sync_star_shades()` sat two
   hundred lines too early and synced against whatever was in memory from before the load.
3. **A polity has one temperament and one attitude.** Register it once; further stars join it.
   Regenerating per star produced a "Compact" that was aggressive at one of its own systems.
   And a star that has an alignment has a government: the loader used to seed all four faction
   maps for a legacy save and blank three of them on the next lines, leaving neighbours armed or
   peaceful with no polity and no species behind them.
4. **The setup screen's counts are civilisations, not systems.** One government may hold many
   stars.
5. **A pristine Sun must reproduce the original curve.** `regression.gd` asserts this against
   values captured before stellar engineering existed.
6. **The chunk cache may not be keyed on the year.** The year changes what is *visible*, not what
   exists; keying on it threw the whole cache away every tick.
7. **Generated names must not mislead about what they name.** A name says what a polity is — its
   temperament, exactly (`name_matches_alignment`) — and never what it thinks of us, which is a
   separate trait learned by contact. A Covenant that shoots at us is a peaceful state that hates
   us, which is true and can be found out; an aggressive-sounding Dominion is aggressive, whoever
   it is friendly to.
8. **A decision the player could reload to re-roll goes through `_roll()`.** The global RNG is
   unseeded and its state is not saved, so before this, reloading a save before a plague re-rolled
   it — worth 300 million lives on a single asteroid strike in testing. See "Repeatable rolls"
   in §2.
9. **Nothing is spent above a `return`.** `_on_launch_requested` charged a structure mission's
   whole bill of materials three refusals before the point of no return, so a carrier that could
   afford its station but not its rockets destroyed the station and flew nothing — and because
   the launch never happened, the fleet was never at strength and a standing automation rule did
   it again every tick. Every deduction now sits below every check, in one block. A comment in
   that function claiming "nothing is spent" was true for the mission it was written about and
   false for the one added later.
10. **A world appears in `_home_worlds()` once.** The list is Earth (while it exists — a gone
	Earth is left out, so the list can be empty) followed by the in-system colonies, and callers
	*sum over it*: a duplicate makes `_player_item_count` report twice the
	stock on hand (so `_consume_player_item` "succeeds" having spent half of it) and
	`_consume_food` feed the home world twice. Earth got into `colonized_planets` because the
	launch panel offers Earth as a target and treats `origin == target` as a local orbit
	insertion — right for every mission except the one that settles a world. Refused at the
	request, refused again at the arrival, de-duplicated in the list, and stripped on load.
11. **Stockpiles and reserves are floats, never `int()`.** `int()` saturates to `INT64_MIN`
	above 2^63, and these are gram and joule figures: a developed civilisation passes 9.2e18 J
	long before anything else, at which point the launch panel was told it held a large
	*negative* reserve and refused missions the origin could pay for many times over.
	`_build_satellite_stock` already documented this; `_build_launch_stock` had to learn it.
12. **Nothing expensive goes in a default-argument position.** `Dictionary.get(key, default)`
	evaluates its default **eagerly**, present key or not. `_update_population` carried
	`stats.get("current_population", _total_population())` with a comment explaining that
	re-summing the roster for a bool had cost four milliseconds a tick — and it still did,
	every frame, because the call ran whether the key was there or not. At fifteen thousand
	colonies that was 15 of the tick's 17 ms spent computing a figure that was then discarded.
	An optimisation written as a default argument is not an optimisation. Branch it.
13. **One warning at a time.** `_check_incoming_attacks()` and `_check_asteroid_impact()` run
	four lines apart in the same tick body, and a fast tick spans thousands of years. The second
	warning used to replace the first and record *its* pause as "what the clock was doing
	before", so answering could never start the clock again. Both raisers now stand down while
	`_pending_threat` is set, and the asteroid check stands down **before** advancing its
	schedule, so the rock is postponed rather than skipped.

14. **A policy's description is the specification.** The politics page is the only account a
	player gets of what a slider does, so a sentence promising an output no formula produces is a
	false reading — and an effect no sentence mentions is worse, because the player cannot even
	disagree with it. Tax Rate claimed to stifle compute from the day it was written and
	`compute_mult` never read it. `verify_policy_effects` measures every promise and pins every
	policy's whole reach.

15. **A flight plan does not change between striking it and flying it.** The transfer arc's far
	end used to be re-read from the target's live position every frame, so the trajectory swung
	round behind the planet as it orbited — the craft arrived, but there was never a path to
	show, only a bearing. It is aimed once instead, at where the target *will be*
	(`Planet.position_in_days`, exact for a Keplerian orbit), which makes `_arc_point` and
	`_lane_point` pure functions of `p`: the line drawn along them is the path, and sampling it
	two hundred times to draw that line costs the flight nothing.

16. **A launch's craft lives exactly as long as the launch.** It is freed when the launch
	completes, when it frees itself at the far end, and when a run is replaced — and a loaded
	save puts one back for every flight still in transit. An `"orbit"` arrival used to park and
	stay, so every mission ever flown left a dot circling its target, and the dictionary that
	tracked them was written and never read.

17. **Nothing per frame walks a roster entry by entry.** A developed world holds thousands of
	structures and tens of kinds, so anything a frame asks about a roster asks `_planet_tally()`
	and works per kind. A count taken by walking the list looks harmless where it is written
	and is not: `_swarm_built()` was one loop, reached a dozen times a frame through
	`_combine_production()`, and it was most of the sandbox's frame.

18. **Nothing rebuilds a whole index to learn about one change.** An index keyed on a version
	that moves every frame is rebuilt every frame. Split it by how often each part changes (the
	star index against the cluster index), make sure the version only moves when the content can
	have changed (`set_sky_frame` with Sol at home), and take a count when it is needed rather
	than after every change (the conquest count in `_alien_wars`).

---

## 8. Testing

The suite lives in `tests/`, with its own README. There is no framework: each test is a
`SceneTree` script and the harness is Godot itself.

```bash
tests/run.sh              # everything
tests/run.sh polities     # by name
```

A test loads `node_3d.tscn`, awaits some frames, pokes `Game` directly and prints `FAILS: n`.
Six traps, all of which have cost time:

- **`class_name` types are unreachable** from a `--script` runner when the class depends on an
  autoload. Use `load("res://x.gd")` or reach the node and call through it.
- **A script error aborts `_run()` before `quit()`**, so the run hangs until the timeout instead
  of failing. A test that "times out" is usually a typo'd method name.
- **The harness runs at thousands of frames a second**, so "await 150 frames" may be 0.025 s of
  simulated delta — nowhere near a 0.25 s UI throttle. Drive throttles directly.
- **Announcements are drained** into the timeline within a frame or two; check
  `_pending_event_notifications` immediately, not after awaiting.
- **Pin the RNG before the scene loads.** `Game._ready` does `galaxy_seed = randi()`, so anything
  touching generated stars or polities is a coin toss without `seed(...)` first.
- **An event card pauses the game and the tree.** A loop driving the simulation must clear
  `SolarSystem.paused`, `ui_paused` and `get_tree().paused` every iteration. And a craft is moved
  by the satellite node's own `_process`, so the tree has to really process frames — calling
  `Game._process()` by hand advances the simulation but never the craft.
- **A stylebox can be right on a control that never draws it.** `get_theme_stylebox("panel")` on
  a plain `Control` returns an error-pink fallback rather than null, so an assertion about a
  page's background passes on a box nobody renders. `verify_menu_palette` reads the backing
  `Panel` where there is one, the control's own box where the control is a `PanelContainer`,
  `TabContainer` or `Panel`, and otherwise records the page as drawing itself.

Godot's string formatting has no `%e` or `%g`. Use `%f`, `str()` or `Units.format_si`.

New `class_name` scripts are not visible until the project is rescanned:
`godot --headless --path . --import`.
