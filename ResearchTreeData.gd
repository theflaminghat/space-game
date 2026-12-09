class_name ResearchTreeData

# ── Cost scaling (match production magnitudes) ───────────────────────────────
# The hand-authored per-node costs below carry the *relative* curve (≈1.43× science per
# column).  Their raw magnitudes (science 18–4525) were trivially affordable, since science
# income is uncapped at ~population × 10^17 FLOP/s (≈2.3e26 FLOP/s at the 1945 start).  The
# multiplier lifts them onto the same scale as actual production, so research becomes a real,
# time-gated sink: an early node (science 30) costs 3e27 ≈ a dozen game-days of starting
# output, while late nodes (science ~4500) cost ~4.5e29 ≈ centuries — and production only
# grows ~4× (population 2.3e9 → ~1e10), so the escalation is felt.
#
# Science is the ONLY thing a project costs.  See the cost-philosophy note below for why
# there is no energy charge.
## Science costs are paid down out of research output (see ResearchTree.tick), so this scale is
## what sets how long a project takes.  A fresh 1945 civilisation produces ~2.3e26 FLOP/game-day.
const SCIENCE_COST_SCALE: float = 1.0e27

## Compounding surcharge per tier of depth, applied ON TOP of the hand-authored costs (which
## already climb ~1.75× a tier).  The authored numbers alone make the last tier ~450× the first;
## this lifts that to ~9 000×, so the far end of the tree is a civilisational undertaking rather
## than a slightly longer wait.  Depth is read off the laid-out position, which the prerequisite
## push above has already finalised, so a node that got shoved right pays for the depth it
## actually sits at.
const TIER_COST_GROWTH: float = 1.35

## Lane names for the encyclopedia, keyed by lane × 10 (a node's position.y / LANE_ROW_SPACING × 10).
## KEEP IN SYNC with the lane constants inside build().
const LANE_NAMES: Dictionary = {
	0:  "Computation",
	5:  "Quantum Hardware",
	10: "Theory",
	15: "Forecasting & Astronomy",
	20: "Energy",
	25: "Energy Storage & Heat",
	30: "Materials",
	35: "Additive Manufacturing",
	40: "Industry & Automation",
	50: "Space",
	55: "Propulsion & Terraforming",
	60: "Biology & Medicine",
	70: "Civilisation",
}
## Row spacing build() lays lanes out at, so a node's lane can be read back from its position.
const LANE_ROW_SPACING: float = 100.0

# ── Repeatable research ──────────────────────────────────────────────────────
## How many times each repeatable node can be researched.  A node absent from this table is an
## ordinary one-shot discovery (max_level 1), and the counts here deliberately differ: a line of
## work with a lot of headroom left in it gets more passes than one close to its physical limit.
##
## These are the lines where another pass means something — better telescopes, better radiators,
## better forecasting models, better institutions.  Nodes whose value is the thing they UNLOCK
## rather than a boost are not here, because taking them twice would add nothing.
const LEVELS: Dictionary = {
	"radio_astronomy":      5,   # aperture and correlation processing: a long way still to go
	"thermal_management":   4,   # emissivity and heat cycles, up against the Stefan-Boltzmann wall
	"predictive_modeling":  3,   # better models of a chaotic system, with a hard ceiling
	"institutional_science": 3,  # how a civilisation organises its own thinking
	"machine_learning_systems": 5,  # the long climb from a FLOP being nearly useless to it not being
	"energy_storage":       3,   # round-trip efficiency, which cannot pass 1
}

## Science multiplier per additional pass.  Doubling each time means a five-level node's last
## pass costs sixteen times its first for the same boost increment, so there is a point on every
## line where the next pass is no longer worth the science — which is the decision.
const DEFAULT_LEVEL_COST_GROWTH: float = 2.0

## Per-node overrides of the curve above, for a line that should get cheap or expensive faster.
const LEVEL_COST_GROWTH: Dictionary = {}

# ── Cost philosophy ─────────────────────────────────────────────────────────
# Research has ONE currency: science, which tick() pours in over time.  A project therefore
# takes as long as it takes to think through, and the only way to go faster is to be able to
# think faster — compute, population, and the research-speed boosts.
#
# There is deliberately no up-front energy charge.  It made a discovery something you had to
# save up a lump of power for, which is not what research is, and it meant a grid having a bad
# afternoon could refuse to accept a project at all.  The power cost of a laboratory is real,
# but it is already charged where it belongs: the building's own upkeep, every day it stands.
#
# Science grows ~1.43× per column, and TIER_COST_GROWTH compounds on top of that.

static func lane_pos(
	col: int,
	lane: float,
	x_spacing: float,
	y_spacing: float,
	offset: Vector2 = Vector2.ZERO
) -> Vector2:
	return Vector2(col * x_spacing, lane * y_spacing) + offset


static func build() -> Array:
	const X_SPACING: float = 430.0
	const Y_SPACING: float = LANE_ROW_SPACING

	# Lane Y positions
	# 0.0  Computation / information
	# 0.5  Quantum hardware  (sub-lane)
	# 1.0  Theory / mathematics / physics
	# 1.5  Applied forecasting  (sub-lane)
	# 2.0  Energy / power systems
	# 2.5  Energy storage  (sub-lane)
	# 3.0  Materials / manufacturing
	# 3.5  Additive / digital fabrication  (sub-lane)
	# 4.0  Automation / industry
	# 5.0  Space infrastructure
	# 5.5  Propulsion / terraforming  (sub-lane)
	# 6.0  Biology / life support
	# 7.0  Civilization / governance / post-biological

	const COMPUTE:   float = 0.0
	const QCOMP:     float = 0.5   # quantum hardware sub-lane
	const THEORY:    float = 1.0
	const FORECAST:  float = 1.5   # predictive / applied math sub-lane
	const ENERGY:    float = 2.0
	const ESTORAGE:  float = 2.5   # energy storage sub-lane
	const MATERIALS: float = 3.0
	const ADDITIVE:  float = 3.5   # additive manufacturing sub-lane
	const INDUSTRY:  float = 4.0
	const SPACE:     float = 5.0
	const PROPULSION: float = 5.5  # advanced propulsion / terraforming sub-lane
	const BIO:       float = 6.0
	const CIV:       float = 7.0

## `_time` is vestigial: research is paid for in SCIENCE and nothing else (see the cost-
## philosophy note above), so a project takes as long as it takes to fill its requirement and
## there is no duration to carry.  ResearchNode has no field for it and nothing reads it.  The
## parameter is kept — underscored, so it reads as deliberately unused — only because 94 call
## sites below still pass a number for it positionally.
	var make = func(
		id: String,
		name: String,
		desc: String,
		prereqs: Array,
		cost: Dictionary,
		_time: float,
		pos: Vector2
	) -> ResearchNode:
		var n: ResearchNode = ResearchNode.new()
		n.id = id
		n.display_name = name
		n.description = desc
		n.prerequisites = prereqs
		n.cost = cost
		n.position = pos
		return n

	var nodes: Array = []

	# ════════════════════════════════════════════════════════════════════════
	# Column 0 — Foundations  (starting knowledge, always free)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"transistors",
		"Transistors",
		"Solid-state electronics enabling modern digital systems.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"numerical_methods",
		"Numerical Methods",
		"Computational mathematics for simulation, approximation, and engineering analysis.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, THEORY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"nuclear_power",
		"Nuclear Power",
		"Controlled fission for industrial-scale power generation.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"metallurgy",
		"Metallurgy",
		"Industrial knowledge of metals, alloys, and structural engineering.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"industrial_mechanization",
		"Industrialization",
		"Mass production through powered tools, standardization, and mechanized workflows.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, INDUSTRY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"early_rocketry",
		"Early Rocketry",
		"Liquid-fuel launch systems capable of reaching space.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"modern_medicine",
		"Modern Medicine",
		"Evidence-based medicine, sterile procedures, antibiotics, vaccines, and imaging.",
		[],
		{"science": 10},
		5.0,
		lane_pos(0, BIO, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 1 — Early post-war R&D  (science ~18–35)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"integrated_circuits",
		"Integrated Circuits",
		"Miniaturized electronics fabricated onto single chips.",
		["transistors"],
		{"science": 30},
		8.0,
		lane_pos(1, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"control_theory",
		"Control Theory",
		"Mathematical methods for stable feedback, guidance, automation, and regulation.",
		["numerical_methods"],
		{"science": 18},
		7.0,
		lane_pos(1, THEORY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"advanced_reactor_systems",
		"Advanced Reactors",
		"Improved reactor designs with safer control and better fuel utilization.",
		["nuclear_power"],
		{"science": 35},
		9.0,
		lane_pos(1, ENERGY, X_SPACING, Y_SPACING)
	))

	# NEW — Energy Storage
	# Lead-acid → NiMH → Li-ion progression; essential bridge between nuclear
	# power and a flexible grid.  Unlocks Power Grid and Dense Power Systems.
	nodes.append(make.call(
		"energy_storage",
		"Energy Storage",
		"Scalable electrochemical and physical systems for storing and releasing energy on demand — from portable batteries to grid-scale reservoirs.",
		["metallurgy", "nuclear_power"],
		{"science": 28},
		8.5,
		lane_pos(1, ESTORAGE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"advanced_alloys",
		"Advanced Alloys",
		"Specialized alloys for heat, stress, and corrosion resistance.",
		["metallurgy"],
		{"science": 25},
		8.0,
		lane_pos(1, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"mass_production_systems",
		"Mass Production",
		"Scalable manufacturing with quality control, interchangeable parts, and throughput optimization.",
		["industrial_mechanization"],
		{"science": 22},
		7.0,
		lane_pos(1, INDUSTRY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"orbital_mechanics",
		"Orbital Mechanics",
		"Predictive modeling of trajectories, transfer windows, and stable orbital operations.",
		["early_rocketry", "numerical_methods"],
		{"science": 28},
		8.0,
		lane_pos(1, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"advanced_biomedical_engineering",
		"Biomedical Engineering",
		"Medical devices, prosthetics, organ support systems, and diagnostic instrumentation.",
		["modern_medicine"],
		{"science": 25},
		8.0,
		lane_pos(1, BIO, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 2 — Big-science era  (science ~45–78)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"semiconductor_manufacturing",
		"Semiconductor Manufacturing",
		"Precision fabrication of increasingly dense and reliable microelectronic systems.",
		["integrated_circuits"],
		{"science": 65},
		10.0,
		lane_pos(2, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"information_theory",
		"Information Theory",
		"Formal treatment of communication, encoding, signal efficiency, and information limits.",
		["numerical_methods", "integrated_circuits"],
		{"science": 45},
		9.0,
		lane_pos(2, THEORY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — added energy_storage as prerequisite
	nodes.append(make.call(
		"grid_infrastructure",
		"Power Grid",
		"Large-scale power transmission, distribution, and load balancing.",
		["advanced_reactor_systems", "energy_storage"],
		{"science": 60},
		10.0,
		lane_pos(2, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"high_performance_materials",
		"High-Perf Materials",
		"Composites, ceramics, and structural materials for high stress and high temperature use.",
		["advanced_alloys"],
		{"science": 55},
		10.0,
		lane_pos(2, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"industrial_robotics",
		"Industrial Robotics",
		"Programmable machines for repeatable, high-precision manufacturing.",
		["mass_production_systems", "control_theory"],
		{"science": 72},
		11.0,
		lane_pos(2, INDUSTRY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"satellite_systems",
		"Satellite Systems",
		"Communication, navigation, and remote sensing infrastructure in orbit.",
		["orbital_mechanics"],
		{"science": 78},
		11.0,
		lane_pos(2, SPACE, X_SPACING, Y_SPACING)
	))

	# NEW — Advanced Propulsion
	# Nuclear thermal (Nerva program, 1960s) and ion drives (DS1, 1998) enable
	# practical deep-space transit and dramatically reduce in-space travel times.
	# Required for Reusable Launch (engine reuse tech) and Deep Space Logistics.
	nodes.append(make.call(
		"advanced_propulsion",
		"Advanced Propulsion",
		"High-efficiency in-space drives including nuclear thermal rockets and electric ion systems, enabling practical deep-space transit.",
		["orbital_mechanics", "advanced_reactor_systems"],
		{"science": 58},
		10.5,
		lane_pos(2, PROPULSION, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"medical_informatics",
		"Medical Informatics",
		"Digitized diagnostics, records, modeling, and data-driven clinical systems.",
		["advanced_biomedical_engineering", "semiconductor_manufacturing"],
		{"science": 55},
		10.0,
		lane_pos(2, BIO, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 3 — Late 20th century  (science ~78–128)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"microprocessors",
		"Microprocessors",
		"General-purpose programmable processors enabling widespread digital control and computation.",
		["semiconductor_manufacturing"],
		{"science": 100},
		12.0,
		lane_pos(3, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"statistical_modeling",
		"Statistical Modeling",
		"Probabilistic inference, estimation, forecasting, and data-driven decision frameworks.",
		["information_theory", "numerical_methods"],
		{"science": 78},
		11.0,
		lane_pos(3, THEORY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"superconducting_systems",
		"Superconductors",
		"High-field and low-loss electrical systems for advanced energy and scientific infrastructure.",
		["grid_infrastructure", "high_performance_materials"],
		{"science": 125},
		13.0,
		lane_pos(3, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"precision_manufacturing",
		"Precision Manufacturing",
		"Fine-tolerance fabrication required for high-performance electronics, optics, and machinery.",
		["high_performance_materials", "industrial_robotics"],
		{"science": 95},
		12.0,
		lane_pos(3, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"automated_logistics",
		"Automated Logistics",
		"Machine-coordinated transport, routing, warehousing, and industrial supply systems.",
		["industrial_robotics", "microprocessors"],
		{"science": 88},
		12.0,
		lane_pos(3, INDUSTRY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — added advanced_propulsion as prerequisite
	nodes.append(make.call(
		"reusable_launch_systems",
		"Reusable Launch",
		"Recovery-oriented space launch infrastructure that lowers the cost of access to orbit.",
		["satellite_systems", "precision_manufacturing", "advanced_propulsion"],
		{"science": 128},
		13.0,
		lane_pos(3, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"bioinformatics",
		"Bioinformatics",
		"Computational analysis of genomes, proteins, and biological networks.",
		["medical_informatics", "statistical_modeling"],
		{"science": 82},
		11.0,
		lane_pos(3, BIO, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 4 — Early 21st century  (science ~125–165)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"networked_computing",
		"Networked Computing",
		"Distributed information systems linking computation, communication, and remote services.",
		["microprocessors", "information_theory"],
		{"science": 145},
		14.0,
		lane_pos(4, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"materials_physics",
		"Materials Physics",
		"Advanced physical understanding of materials behaviour under extreme conditions.",
		["statistical_modeling", "high_performance_materials"],
		{"science": 132},
		14.0,
		lane_pos(4, THEORY, X_SPACING, Y_SPACING)
	))

	# NEW — Predictive Modeling
	# Bridges statistical modeling and materials physics; enables rigorous
	# engineering forecasting from climate models to structural failure analysis.
	# Boosts science production and feeds into Planetary Simulation.
	nodes.append(make.call(
		"predictive_modeling",
		"Predictive Modeling",
		"Rigorous mathematical forecasting of complex system behavior — from climate and economics to engineering failure modes and logistics optimization.",
		["statistical_modeling", "information_theory"],
		{"science": 128},
		13.5,
		lane_pos(4, FORECAST, X_SPACING, Y_SPACING)
	))

	# MODIFIED — added energy_storage as prerequisite (dense storage needs
	# advanced battery chemistry to validate high charge/discharge rates)
	nodes.append(make.call(
		"high_energy_density_power",
		"Dense Power Systems",
		"Power architectures suitable for large industrial systems, dense storage, and advanced transport.",
		["superconducting_systems", "energy_storage"],
		{"science": 162},
		15.0,
		lane_pos(4, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"extreme_environment_materials",
		"Extreme Materials",
		"Materials capable of surviving radiation, vacuum, large thermal gradients, and high energy flux.",
		["materials_physics", "precision_manufacturing"],
		{"science": 148},
		15.0,
		lane_pos(4, MATERIALS, X_SPACING, Y_SPACING)
	))

	# NEW — Additive Manufacturing
	# 3-D printing from powders, wires, and polymers; bridges precision
	# manufacturing and molecular manufacturing.  Dramatically reduces
	# waste and enables on-demand spare parts on orbital stations.
	nodes.append(make.call(
		"additive_manufacturing",
		"Additive Manufacturing",
		"Layer-by-layer construction from digital models, enabling complex geometries, rapid prototyping, and on-demand part production with minimal waste.",
		["precision_manufacturing", "industrial_robotics"],
		{"science": 142},
		14.5,
		lane_pos(4, ADDITIVE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"space_habitation_systems",
		"Space Habitation",
		"Environmental control, shielding, rotation, and support systems for long-duration living in space.",
		["reusable_launch_systems", "advanced_biomedical_engineering"],
		{"science": 162},
		15.0,
		lane_pos(4, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"genome_engineering",
		"Genome Engineering",
		"Deliberate editing and design of biological systems for medicine and adaptation.",
		["bioinformatics"],
		{"science": 138},
		14.0,
		lane_pos(4, BIO, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 5 — Near-future  (science ~188–262)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"high_performance_computing",
		"High-Performance Computing",
		"Large-scale compute infrastructure for simulation, optimization, and scientific modeling.",
		["networked_computing"],
		{"science": 205},
		16.0,
		lane_pos(5, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"plasma_physics",
		"Plasma Physics",
		"Applied understanding of high-energy ionized matter for fusion and advanced propulsion research.",
		["materials_physics", "high_energy_density_power"],
		{"science": 228},
		17.0,
		lane_pos(5, THEORY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"fusion_engineering",
		"Fusion Engineering",
		"Engineering capability for practical high-output fusion systems.",
		["high_energy_density_power", "plasma_physics", "superconducting_systems"],
		{"science": 262},
		18.0,
		lane_pos(5, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"nanostructured_materials",
		"Nanomaterials",
		"Fine-structure engineering of matter for tailored thermal, electrical, and mechanical properties.",
		["extreme_environment_materials", "materials_physics"],
		{"science": 198},
		16.0,
		lane_pos(5, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"autonomous_factories",
		"Autonomous Factories",
		"Largely self-coordinating production systems with minimal human intervention.",
		["automated_logistics", "networked_computing", "high_performance_computing"],
		{"science": 215},
		17.0,
		lane_pos(5, INDUSTRY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed reusable_launch prereq (reusable_launch is already
	# required by space_habitation, so it is covered transitively)
	nodes.append(make.call(
		"orbital_construction",
		"Orbital Construction",
		"Assembly, maintenance, and heavy construction techniques for persistent infrastructure in orbit.",
		["space_habitation_systems", "autonomous_factories"],
		{"science": 245},
		17.0,
		lane_pos(5, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"synthetic_biology",
		"Synthetic Biology",
		"Engineering of cells, tissues, and biological pathways for designed functions.",
		["genome_engineering"],
		{"science": 192},
		16.0,
		lane_pos(5, BIO, X_SPACING, Y_SPACING)
	))

	# NEW — Institutional Science
	# Formalised peer review, international consortia, coordinated funding
	# bodies (NSF, CERN, ESA-style organisations).  Historically the single
	# biggest multiplier on research output per dollar spent.
	nodes.append(make.call(
		"institutional_science",
		"Institutional Science",
		"Formal research institutions, peer review, international collaboration frameworks, and coordinated funding that multiply collective discovery rates.",
		["networked_computing", "statistical_modeling"],
		{"science": 208},
		17.0,
		lane_pos(5, CIV, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 6 — Advanced civilisation  (science ~305–425)
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"machine_learning_systems",
		"Machine Learning",
		"Data-driven adaptive systems for prediction, perception, optimization, and control.",
		["high_performance_computing", "statistical_modeling"],
		{"science": 305},
		18.0,
		lane_pos(6, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"quantum_information_theory",
		"Quantum Information",
		"Operational understanding of quantum systems for computation, sensing, and communication.",
		["information_theory", "materials_physics"],
		{"science": 348},
		19.0,
		lane_pos(6, THEORY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"space_power_infrastructure",
		"Space Power Grid",
		"Large-scale orbital or off-world energy generation, storage, and transmission systems.",
		["fusion_engineering", "orbital_construction", "high_energy_density_power"],
		{"science": 418},
		20.0,
		lane_pos(6, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"radiation_hardened_systems",
		"Radiation Hardening",
		"Hardware and structures designed for sustained operation in intense radiation environments.",
		["nanostructured_materials", "extreme_environment_materials"],
		{"science": 312},
		18.0,
		lane_pos(6, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"autonomous_industrial_coordination",
		"Industrial AI",
		"Planetary and orbital coordination of production, extraction, and logistics by intelligent systems.",
		["autonomous_factories", "machine_learning_systems"],
		{"science": 375},
		19.0,
		lane_pos(6, INDUSTRY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed autonomous_factories prereq (orbital_construction
	# already requires autonomous_factories, covering it transitively)
	nodes.append(make.call(
		"in_situ_resource_utilization",
		"ISRU",
		"Extraction and processing of local extraterrestrial materials for construction and support.",
		["orbital_construction", "radiation_hardened_systems"],
		{"science": 425},
		20.0,
		lane_pos(6, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"closed_loop_ecosystems",
		"Closed-Loop Life Support",
		"Recycling of air, water, nutrients, and waste for sustained independent habitats.",
		["synthetic_biology", "space_habitation_systems"],
		{"science": 355},
		19.0,
		lane_pos(6, BIO, X_SPACING, Y_SPACING)
	))

	# NEW — Global Governance
	# Planetary coordination frameworks for shared resource management and
	# long-horizon planning; prerequisite for civilisation-scale projects.
	# Historically: UN, WTO, IPCC, ISS partnership treaties.
	nodes.append(make.call(
		"global_governance",
		"Global Governance",
		"Planetary coordination frameworks for shared resource allocation, conflict resolution, and long-horizon civilizational planning.",
		["institutional_science"],
		{"science": 318},
		19.5,
		lane_pos(6, CIV, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 7 — Deep capability  (science ~520–770)
	# ════════════════════════════════════════════════════════════════════════

	# NEW — Quantum Computing (hardware)
	# Physical quantum processors exploiting superposition and entanglement.
	# Distinct from Quantum Information Theory (which is the formalism);
	# this node represents the engineering of reliable qubit hardware.
	# Boosts research speed and is required for Automated Science.
	nodes.append(make.call(
		"quantum_computing",
		"Quantum Computing",
		"Physical quantum processors that exploit superposition and entanglement to solve problems intractable for classical hardware.",
		["quantum_information_theory", "high_performance_computing"],
		{"science": 542},
		22.5,
		lane_pos(7, QCOMP, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"general_ai_assistance",
		"General AI",
		"Flexible AI systems capable of broad engineering, scientific, and industrial support.",
		["machine_learning_systems", "autonomous_industrial_coordination"],
		{"science": 520},
		21.0,
		lane_pos(7, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"high_energy_physics",
		"High Energy Physics",
		"Experimental and theoretical capability for extreme-energy particles, fields, and interactions.",
		["quantum_information_theory", "fusion_engineering"],
		{"science": 648},
		23.0,
		lane_pos(7, THEORY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"high_energy_particle_engineering",
		"Particle Engineering",
		"Engineering control of high-energy particle systems for manufacturing, science, and power applications.",
		["high_energy_physics", "space_power_infrastructure"],
		{"science": 718},
		24.0,
		lane_pos(7, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"field_stabilized_materials",
		"Field Materials",
		"Advanced materials designed to operate with extreme electromagnetic, thermal, and radiation loads.",
		["radiation_hardened_systems", "high_energy_physics"],
		{"science": 568},
		21.0,
		lane_pos(7, MATERIALS, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed field_stabilized_materials prereq; field materials
	# is reached via industrial_ai → radiation_hardening path.
	nodes.append(make.call(
		"self_replicating_industry",
		"Self-Replication",
		"Industrial systems able to reproduce large parts of their own production base from available resources.",
		["autonomous_industrial_coordination", "in_situ_resource_utilization"],
		{"science": 768},
		24.0,
		lane_pos(7, INDUSTRY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed autonomous_industrial_coordination prereq;
	# industrial AI is reached via multiple other paths in the tree.
	nodes.append(make.call(
		"precision_orbital_construction",
		"Precision Orbital Assembly",
		"High-accuracy assembly of large, delicate, or tightly toleranced orbital structures.",
		["orbital_construction", "field_stabilized_materials"],
		{"science": 662},
		22.0,
		lane_pos(7, SPACE, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed advanced_biomedical_engineering prereq; it is
	# covered transitively through genome_engineering → bioinformatics →
	# medical_informatics → advanced_biomedical_engineering.
	nodes.append(make.call(
		"human_adaptation_systems",
		"Human Adaptation",
		"Biological and medical systems for long-duration survival in altered, artificial, or hostile environments.",
		["closed_loop_ecosystems", "genome_engineering"],
		{"science": 595},
		21.0,
		lane_pos(7, BIO, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 8 — Civilisation transition  (science ~920–1252)
	# ════════════════════════════════════════════════════════════════════════

	# MODIFIED — added predictive_modeling as prerequisite (planetary-scale
	# simulation requires advanced forecasting frameworks as its foundation)
	nodes.append(make.call(
		"planetary_simulation",
		"Planetary Simulation",
		"Integrated simulation of climate, economy, infrastructure, logistics, and biosystems at planetary scale.",
		["general_ai_assistance", "high_performance_computing", "predictive_modeling"],
		{"science": 925},
		25.0,
		lane_pos(8, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"relativistic_physics",
		"Relativistic Physics",
		"Applied understanding of high-velocity systems, time dilation, and extreme-energy trajectories.",
		["high_energy_physics"],
		{"science": 1085},
		26.0,
		lane_pos(8, THEORY, X_SPACING, Y_SPACING)
	))

	# Its prerequisites push it to column 10, where Stellar Power also lands, and the node drawn
	# underneath could never be clicked — so the Antimatter Synthesis recipe and the antimatter
	# propellant were out of reach.  It sits a column further right, on a free spot of its own
	# lane, and is divided by TIER_COST_GROWTH so it still costs what it did.
	nodes.append(make.call(
		"antimatter_handling",
		"Antimatter Handling",
		"Containment, transfer, and controlled use of antimatter at nontrivial engineering scales.",
		["high_energy_particle_engineering", "field_stabilized_materials"],
		{"science": 1252 / TIER_COST_GROWTH},
		28.0,
		lane_pos(11, ENERGY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — replaced precision_manufacturing with additive_manufacturing
	# (additive manufacturing is the direct predecessor to molecular assembly)
	nodes.append(make.call(
		"molecular_manufacturing",
		"Molecular Manufacturing",
		"Fine-grained construction of matter at extremely small scales for ultra-precise products and systems.",
		["field_stabilized_materials", "nanostructured_materials", "additive_manufacturing"],
		{"science": 968},
		25.0,
		lane_pos(8, MATERIALS, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"distributed_autonomous_economy",
		"Autonomous Economy",
		"Large-scale economic coordination among autonomous industrial and logistical systems across many sites.",
		["self_replicating_industry", "planetary_simulation"],
		{"science": 1125},
		27.0,
		lane_pos(8, INDUSTRY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — replaced space_power_infrastructure with advanced_propulsion
	# (deep-space transit is more directly gated on propulsion than on power grids;
	# space power is reached transitively via precision_orbital_assembly)
	nodes.append(make.call(
		"deep_space_logistics",
		"Deep Space Logistics",
		"Sustained movement of materials, equipment, and habitats between distant off-world industrial zones.",
		["precision_orbital_construction", "in_situ_resource_utilization", "advanced_propulsion"],
		{"science": 1068},
		26.0,
		lane_pos(8, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"longevity_engineering",
		"Longevity Engineering",
		"Medical control of aging, degeneration, and long-term health maintenance.",
		["human_adaptation_systems", "synthetic_biology"],
		{"science": 1012},
		25.0,
		lane_pos(8, BIO, X_SPACING, Y_SPACING)
	))

	# MODIFIED — added global_governance as prerequisite (society must have
	# regulatory and ethical frameworks before widespread BCI deployment)
	nodes.append(make.call(
		"brain_computer_interfaces",
		"Brain-Computer Interface",
		"High-bandwidth links between nervous systems and digital systems.",
		["human_adaptation_systems", "general_ai_assistance", "global_governance"],
		{"science": 1125},
		26.0,
		lane_pos(8, CIV, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 9 — Endgame enablers  (science ~1500–2245)
	# ════════════════════════════════════════════════════════════════════════

	# MODIFIED — added quantum_computing as prerequisite (automated science
	# requires quantum-speed hypothesis evaluation and experiment design)
	nodes.append(make.call(
		"automated_science_systems",
		"Automated Science",
		"AI-driven experimental design, theory generation, simulation, and discovery workflows.",
		["planetary_simulation", "general_ai_assistance", "quantum_computing"],
		{"science": 1598},
		29.0,
		lane_pos(9, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"relativistic_navigation",
		"Relativistic Navigation",
		"Trajectory design, guidance, and error correction for extreme-velocity interplanetary and interstellar travel.",
		["relativistic_physics", "deep_space_logistics"],
		{"science": 1905},
		31.0,
		lane_pos(9, THEORY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed distributed_autonomous_economy prereq; economy
	# systems are reached transitively via orbital_construction → ISRU paths.
	nodes.append(make.call(
		"stellar_energy_harvesting",
		"Stellar Power",
		"Engineering capability for capturing and routing energy at massive orbital scales.",
		["space_power_infrastructure", "precision_orbital_construction"],
		{"science": 2198},
		33.0,
		lane_pos(9, ENERGY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"megastructure_materials",
		"Megastructure Materials",
		"Materials and structural systems suitable for immense orbital and stellar engineering projects.",
		# Stellar Power first: the swarm-scale radiator level, rectennas and relays this opens outclass
		# that whole rung, and without the prerequisite they could be reached ahead of it, leaving
		# the rung nothing to do.  The node moves a column right, and it and the eight that
		# moved with it are divided by TIER_COST_GROWTH so each still costs what it did.
		["molecular_manufacturing", "field_stabilized_materials", "stellar_energy_harvesting"],
		{"science": 2085 / TIER_COST_GROWTH},
		32.0,
		lane_pos(9, MATERIALS, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed precision_orbital_construction prereq; it is
	# covered transitively through megastructure_materials → field_materials →
	# radiation_hardening → … chain.
	nodes.append(make.call(
		"megastructure_fabrication",
		"Megastructure Fabrication",
		"Industrial methods for assembling structures on scales far beyond ordinary spacecraft or stations.",
		["distributed_autonomous_economy", "megastructure_materials"],
		{"science": 2245 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		33.0,
		lane_pos(9, INDUSTRY, X_SPACING, Y_SPACING)
	))

	# MODIFIED — removed closed_loop_ecosystems prereq; it is covered
	# transitively through deep_space_logistics → space_habitation → … path.
	nodes.append(make.call(
		"interstellar_preparation",
		"Interstellar Readiness",
		"Capability for building systems robust enough for precursor interstellar missions and settlement infrastructure.",
		["deep_space_logistics", "relativistic_navigation"],
		{"science": 2085},
		32.0,
		lane_pos(9, SPACE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"synthetic_biosphere_engineering",
		"Biosphere Engineering",
		"Design and long-term stabilisation of complex artificial ecologies for habitats and colonies.",
		["closed_loop_ecosystems", "longevity_engineering", "planetary_simulation"],
		{"science": 1898},
		31.0,
		lane_pos(9, BIO, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"digital_consciousness_frameworks",
		"Digital Consciousness",
		"Technical and philosophical basis for stable digital persons, cognition transfer, or equivalent mind emulation.",
		["brain_computer_interfaces", "automated_science_systems"],
		{"science": 2085},
		32.0,
		lane_pos(9, CIV, X_SPACING, Y_SPACING)
	))

	# ════════════════════════════════════════════════════════════════════════
	# Column 10 — Final civilisation capabilities
	# Extrapolated exponential growth; each node represents a Kardashev
	# Type-II level of organisational and energetic complexity.
	# ════════════════════════════════════════════════════════════════════════
	nodes.append(make.call(
		"stellar_scale_computation",
		"Stellar Computation",
		"Computation sustained by massive off-world energy and industrial infrastructure.",
		["stellar_energy_harvesting", "automated_science_systems"],
		{"science": 4185},
		42.0,
		lane_pos(10, COMPUTE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"post_relativistic_mission_design",
		"Interstellar Mission Design",
		"Integrated design of ultra-long-duration missions, settlement packages, and autonomous expansion architectures.",
		["relativistic_navigation", "interstellar_preparation"],
		{"science": 3598},
		39.0,
		lane_pos(10, THEORY, X_SPACING, Y_SPACING)
	))


	nodes.append(make.call(
		"self_healing_megastructures",
		"Self-Healing Megastructures",
		"Large engineered systems able to monitor damage, repair themselves, and maintain structural integrity over long timescales.",
		["megastructure_materials", "self_replicating_industry"],
		{"science": 3798 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		40.0,
		lane_pos(10, MATERIALS, X_SPACING, Y_SPACING)
	))

	# NEW — Planetary Disassembly
	# The other half of stellar engineering.  Star Lifting takes the Sun apart; this takes
	# everything else apart, and it is the cheaper half by four orders of magnitude per kilogram
	# — which is why a civilisation that has run out of places to build eats the planets first.
	# Needs the structures to build the machinery out of and the autonomy to run an operation
	# nobody is standing next to.
	nodes.append(make.call(
		"planetary_disassembly",
		"Planetary Disassembly",
		"Mass drivers, orbital catchers and autonomous excavation able to lift a world into orbit a layer at a time, and the logistics to do it for as long as it takes.",
		["self_healing_megastructures", "self_replicating_industry"],
		{"science": 4200 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		42.0,
		lane_pos(11, MATERIALS, X_SPACING, Y_SPACING)
	))

	# NEW — Star Lifting
	# Taking a star apart, slowly and on purpose: magnetic nozzles standing off the photosphere,
	# driving a controlled wind and catching it.  Needs the swarm-class structures to build with
	# (megastructure materials) and a star's worth of power to drive with (Stellar Power).  The
	# deepest energy node in the tree, and the first thing a civilisation can do to its own sun.
	nodes.append(make.call(
		"star_lifting",
		"Star Lifting",
		"Magnetic confinement and nozzle systems able to drive, shape, and collect a controlled stellar wind — removing mass from a star and banking it as hydrogen.",
		["megastructure_materials", "stellar_energy_harvesting"],
		{"science": 4600 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		44.0,
		lane_pos(11, ENERGY, X_SPACING, Y_SPACING)
	))

	# NEW — Solar Shading
	# Statites: sails held against gravity by the light they block, hovering sunward of the inner
	# worlds.  The cheapest thing on this branch and the only one that helps a living planet in
	# the short term — a thermostat for a world that has warmed itself.
	nodes.append(make.call(
		"solar_shading",
		"Solar Shading",
		"Light sails flown as statites — held in place by radiation pressure rather than orbit — arranged to intercept a measured fraction of the sunlight falling on the inner system.",
		["stellar_energy_harvesting", "high_performance_materials"],
		{"science": 2600},
		34.0,
		lane_pos(10, ESTORAGE, X_SPACING, Y_SPACING)
	))

	# NEW — Stellar Husbandry
	# The surgical end of stellar engineering: mixing unburnt hydrogen from the envelope down
	# into a core that would never otherwise meet it, so the star's clock runs back instead of
	# forward.  Deeper than lifting, and it gives nothing but time.
	nodes.append(make.call(
		"stellar_husbandry",
		"Stellar Husbandry",
		"Driven circulation reaching from a star's envelope into its core, feeding it unburnt hydrogen and carrying spent material away — extending a main-sequence life rather than merely outlasting it.",
		["star_lifting", "civilization_scale_coordination"],
		{"science": 5400 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		48.0,
		lane_pos(12, ENERGY, X_SPACING, Y_SPACING)
	))

	# NEW — Stellar Propulsion
	# A mirror hung on one side of the star, held up by the light it reflects.  The star feels the
	# recoil and starts to move, and keeps moving for as long as it burns.  Needs the sail work
	# that shading is built on and the megastructure materials to build at that size.
	nodes.append(make.call(
		"stellar_propulsion",
		"Stellar Propulsion",
		"One statite mirror flown at stellar scale, standing over the photosphere and turning the star's own radiation pressure into thrust on the star itself — a Shkadov thruster, which moves a solar system rather than anything in it.",
		["solar_shading", "megastructure_materials"],
		{"science": 5000},
		46.0,
		lane_pos(11, ESTORAGE, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"civilization_scale_coordination",
		"Macro Coordination",
		"Management and optimisation of industry, logistics, habitats, energy, and computation across vast distributed systems.",
		["megastructure_fabrication", "stellar_scale_computation", "distributed_autonomous_economy"],
		{"science": 4198 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		42.0,
		lane_pos(10, INDUSTRY, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"multi_habitat_support_architecture",
		"Multi-Habitat Support",
		"Integrated life support, logistics, and industrial support for many large habitats and colonies.",
		["synthetic_biosphere_engineering", "deep_space_logistics", "civilization_scale_coordination"],
		{"science": 3698 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		40.0,
		lane_pos(10, SPACE, X_SPACING, Y_SPACING)
	))

	# NEW — Terraforming
	# Deliberate long-term modification of a world's atmosphere, temperature,
	# and hydrosphere.  Requires biosphere engineering (to seed life), ISRU
	# (to source raw materials), and stellar power (to run planetary-scale
	# industrial processes over centuries).
	nodes.append(make.call(
		"terraforming",
		"Terraforming",
		"Deliberate and sustained modification of a world's atmosphere, temperature, and surface chemistry to support life or large-scale industry.",
		["synthetic_biosphere_engineering", "in_situ_resource_utilization", "stellar_energy_harvesting"],
		{"science": 2848},
		40.0,
		lane_pos(10, PROPULSION, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"post_biological_transition",
		"Post-Biological",
		"Stable coexistence or migration between biological, augmented, and digital forms of personhood.",
		["digital_consciousness_frameworks", "longevity_engineering", "brain_computer_interfaces"],
		{"science": 4398},
		42.0,
		lane_pos(10, BIO, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"distributed_civilization_models",
		"Civilization Architecture",
		"Governance, coordination, and social architecture for civilisations spread across habitats, worlds, and substrates.",
		["post_biological_transition", "civilization_scale_coordination"],
		{"science": 3995 / TIER_COST_GROWTH},   # moved a column right with megastructure_materials
		40.0,
		lane_pos(10, CIV, X_SPACING, Y_SPACING)
	))

	# NEW — Radio Astronomy (SETI)
	# Wide-field radio surveys + signal processing that can resolve a non-natural
	# electromagnetic signature from the noise.  UNLOCKS signature detection at all
	# (telescopes are inert until this is researched) and grants a "detection" boost.
	nodes.append(make.call(
		"radio_astronomy",
		"Radio Astronomy",
		"Wide-field radio surveys and correlation processing capable of resolving faint, non-natural electromagnetic signatures against the galactic background.",
		["information_theory"],
		{"science": 185},
		15.0,
		lane_pos(5, FORECAST, X_SPACING, Y_SPACING)
	))

	# NEW — Thermal Management
	# High-emissivity radiator engineering + heat-cycle optimisation.  Grants a
	# "heat_management" boost that raises how much waste heat the grid can shed before
	# power is curtailed (Game._recompute_production_cache).  Paired with the Thermal
	# Radiator building, which shares the space_power_infrastructure gate.
	nodes.append(make.call(
		"thermal_management",
		"Thermal Management",
		"High-emissivity radiator engineering and heat-cycle optimisation for shedding the waste heat of terawatt-scale industry to space.",
		["space_power_infrastructure"],
		{"science": 540},
		21.0,
		lane_pos(7, ESTORAGE, X_SPACING, Y_SPACING)
	))

	# ── Microchip grades ─────────────────────────────────────────────────────
	# Three processes, each a step closer to what thermodynamics allows a computer to be, and
	# each gated deeper in the tree.  Game.chip_grade() reads which of them is known; see there
	# for what the grade actually buys.
	#
	#   1  microprocessors      photolithographic CMOS, ~1e5 kT per logic transition
	#   2  adiabatic_logic      charge recovered instead of dumped; the Landauer bound itself
	#   3  reversible_computing no bits erased, so Landauer does not apply at all
	#
	# Level 3 is deliberately not "the physical limit".  A chip cannot reach one: the
	# Margolus-Levitin bound on operations per joule-second and the Bremermann bound on a mass
	# of matter sit many orders beyond any lithographic device, and reversible logic buys its
	# low dissipation by running slowly and spending the savings on error correction.  What
	# level 3 is, is the last rung physics leaves for something still recognisably a chip.
	nodes.append(make.call(
		"adiabatic_logic",
		"Adiabatic Logic",
		"Charge-recovery logic that returns a gate's energy to the supply rather than dumping it as heat, pushing dissipation per operation down towards the Landauer bound of kT ln 2 — the thermodynamic floor for erasing one bit.",
		["high_performance_computing", "superconducting_systems"],
		{"science": 700},
		24.0,
		lane_pos(6, QCOMP, X_SPACING, Y_SPACING)
	))

	nodes.append(make.call(
		"reversible_computing",
		"Reversible Computing",
		"Logic that erases nothing: every operation is invertible, so the Landauer bound does not apply and dissipation is set only by how fast the machine is driven and what error correction costs. The last rung physics leaves for a fabricated chip.",
		["adiabatic_logic", "quantum_computing"],
		{"science": 1_600},
		30.0,
		lane_pos(8, QCOMP, X_SPACING, Y_SPACING)
	))

	# ── Boost assignments ────────────────────────────────────────────────────
	var boost_map: Dictionary = {
		# Compute lane → how much SCIENCE a machine gets out of a FLOP.
		#
		# These used to grant "research_speed", which multiplied the civilisation's whole compute
		# pool — people included — so a better transistor made human beings think faster.  They
		# now raise the efficiency of MACHINE research only, which is what they are about.
		"integrated_circuits":        {"ai_research_efficiency": 0.10},
		"semiconductor_manufacturing":{"ai_research_efficiency": 0.15},
		"microprocessors":            {"ai_research_efficiency": 0.15},
		"high_performance_computing": {"ai_research_efficiency": 0.20},
		# The line that decides whether machines out-think their builders.  Five passes: with the
		# chip lane in hand the first of them already takes a machine past a person (0.85 -> 1.20
		# against a human 1.00), and the fifth ends at 2.60.
		"machine_learning_systems":   {"ai_research_efficiency": 0.35},
		"automated_science_systems":  {"ai_research_efficiency": 0.30},
		"quantum_computing":          {"ai_research_efficiency": 0.25},
		# Energy lane → energy production
		"advanced_reactor_systems":   {"energy_production": 0.10},
		"grid_infrastructure":        {"energy_production": 0.15},
		"superconducting_systems":    {"energy_production": 0.15},
		"fusion_engineering":         {"energy_production": 0.25},
		"space_power_infrastructure": {"energy_production": 0.35},
		# NEW — Energy Storage improves how effectively produced energy is used
		"energy_storage":             {"energy_production": 0.12},
		# Industry / materials lane → matter production AND automation.  "automation"
		# multiplies per-planet Manufacturing Capacity and lowers the labour each unit of
		# capacity needs (Game._automation_factor / _process_production); self-replicating
		# industry is the big jump that finally decouples output from population.
		"metallurgy":                 {"matter_production": 0.10},
		"mass_production_systems":    {"matter_production": 0.15, "automation": 0.5},
		"industrial_robotics":        {"matter_production": 0.20, "automation": 1.0},
		"automated_logistics":        {"matter_production": 0.20, "automation": 1.0},
		"autonomous_factories":       {"matter_production": 0.30, "automation": 2.0},
		"self_replicating_industry":  {"matter_production": 0.40, "automation": 5.0},
		# NEW — Additive Manufacturing reduces material waste → more output
		"additive_manufacturing":     {"matter_production": 0.20, "automation": 0.5},
		# NEW — Theory / forecasting lane → science production
		"predictive_modeling":        {"science_production": 0.20},
		# How a civilisation organises its own thinking — this one is about PEOPLE.
		"institutional_science":      {"human_research_efficiency": 0.12},
		"global_governance":          {"science_production": 0.15},
		# NEW — Detection lane (SETI) and waste-heat management, feeding the boosts
		# read by Game._telescope_power and Game._recompute_production_cache.
		"radio_astronomy":            {"detection": 0.5},
		"thermal_management":         {"heat_management": 0.6},
	}
	for n: ResearchNode in nodes:
		if boost_map.has(n.id):
			n.boosts = boost_map[n.id]

	# ── Repeatable research ──────────────────────────────────────────────────
	# Most nodes are a single discovery.  The ones listed here are a line of work that keeps
	# paying, and can be taken more than once: each pass costs LEVEL_COST_GROWTH times the last
	# and adds its boosts again, so a five-level node's final pass costs sixteen times its first
	# for the same increment.  That curve, not a cap, is what decides when pushing a line further
	# stops being worth the science.
	#
	# Only boost-granting nodes are listed, because a boost is the one thing a second pass can
	# meaningfully add — taking "Transistors" twice would mean nothing.  Nothing a node UNLOCKS
	# depends on its level: is_unlocked() is true from the first pass.
	#
	# Adding to this table is the whole cost of making another line repeatable.
	for n: ResearchNode in nodes:
		if LEVELS.has(n.id):
			n.max_level = int(LEVELS[n.id])
			n.level_cost_growth = float(LEVEL_COST_GROWTH.get(n.id, DEFAULT_LEVEL_COST_GROWTH))

	# ── Layout correction ────────────────────────────────────────────────────
	# Push every node right until its X > all prerequisites' X + X_SPACING.
	var id_to_node: Dictionary = {}
	for n: ResearchNode in nodes:
		id_to_node[n.id] = n

	var any_changed := true
	while any_changed:
		any_changed = false
		for n: ResearchNode in nodes:
			for prereq_id_v: Variant in n.prerequisites:
				var prereq_id: String = prereq_id_v as String
				if not id_to_node.has(prereq_id):
					continue
				var prereq: ResearchNode = id_to_node[prereq_id] as ResearchNode
				var min_x: float = prereq.position.x + X_SPACING
				if n.position.x < min_x:
					n.position.x = min_x
					any_changed = true
		# No two nodes on one spot.  The push above can land two on the same lane and column, and
		# the tree draws one over the other: the one underneath can never be clicked, and nothing
		# that needs it can ever be researched.  The later of the two moves a column right and,
		# like a node the push moved, pays for the column it ends up in — so a collision should be
		# fixed where it is authored, as antimatter_handling's was, and this is the backstop.
		var taken: Dictionary = {}
		for n: ResearchNode in nodes:
			if taken.has(n.position):
				n.position.x += X_SPACING
				any_changed = true
			else:
				taken[n.position] = true

	# Lift the hand-authored relative costs onto production-matched magnitudes, with a
	# compounding surcharge for how deep in the tree the node sits.
	for n: ResearchNode in nodes:
		var tier: float = maxf(0.0, roundf(n.position.x / X_SPACING))
		var depth_mult: float = pow(TIER_COST_GROWTH, tier)
		if n.cost.has("science"):
			n.cost["science"] = float(n.cost["science"]) * SCIENCE_COST_SCALE * depth_mult


	return nodes
