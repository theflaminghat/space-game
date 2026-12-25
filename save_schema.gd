class_name SaveSchema
extends RefCounted

## The save file's field list, in one place, walked in both directions.
##
## save_game() used to write about seventy keys by hand and load_game() to read them back by hand
## three hundred lines away, with nothing connecting the two.  A field added to one and forgotten
## in the other failed silently: the value was written every save, never read, and the only
## symptom was a setting that quietly reverted.  That is not hypothetical — star_mirror_coverage
## did exactly this, and a reloaded Shkadov thruster simply stopped working.
##
## So every field is declared once here, and both directions are generated from the declaration.
## A field that is not in this table is not saved, and one that is here is necessarily read back,
## because the same row does both jobs.
##
## FIELDS that need more than a value copied — a migration, a fallback for older saves, a UI
## rebuild — are still written out by hand in Game.gd.  They are listed here anyway, with
## `custom = true`, so that the table stays a complete inventory of the file and the coverage
## test can hold Game.gd to it.

# ── Codecs ────────────────────────────────────────────────────────────────────
# JSON has no types worth the name: every number comes back as a float and every container as an
# untyped Dictionary or Array.  These say what a field is, so the value that goes back into the
# game is the type the game expects rather than whatever the parser felt like.
enum {
	INT,          ## a whole number
	FLOAT,        ## a real
	BOOL,
	STR,
	VEC3,         ## stored as [x, y, z]
	RAW_DICT,     ## a Dictionary taken as it comes
	RAW_ARRAY,    ## an Array taken as it comes
	DICT_FLOAT,   ## { key -> float }
	DICT_INT,     ## { key -> int }
	YEAR,         ## a calendar year: an int below Years.FLOAT_AT, a float above (Years.held)
	DICT_YEAR,    ## { key -> year }
	DICT_STR,     ## { key -> String }
	DICT_TRUE,    ## a set: every key present maps to true
	DICT_DICT,    ## { key -> Dictionary }, each one duplicated
	ARRAY_DICT,   ## [ Dictionary, ... ], each one duplicated
	ARRAY_STR,    ## [ String, ... ]
	NESTED_FLOAT, ## { key -> { key -> float } }, empty inner dicts dropped
}

## Where a field lives.  Anything not named here is a property of the Game node.
const ON_GAME: String = "game"
const ON_SOLAR: String = "solar"

## A default of this means "the year we have just loaded" — several clocks start from it.
const DEFAULT_YEAR: String = "@year"

## The current save format.  Nothing reads it yet: every field carries its own default, so an
## older file simply loads with those.  It exists so that the day a field has to CHANGE meaning
## rather than merely appear, there is something to branch on — which per-field defaults alone
## could never express.
const VERSION: int = 1


## One row per key in the save file.
##
##   key     the name in the JSON
##   prop    the property it lives in, when that differs from the key
##   on      ON_SOLAR for the star's own state; Game otherwise
##   kind    the codec above
##   default what an older save without the key gets
##   custom  true when Game.gd handles it by hand; listed here for the inventory only
const FIELDS: Array[Dictionary] = [
	# ── The clock.  First, because several defaults below are "the loaded year". ──
	# Month and day carry a `sample` (see achievements below): load_game puts a date off the
	# calendar back on it, so a generic probe of 700 002 would come back as December.
	{"key": "year",  "kind": YEAR, "default": 2026},
	{"key": "month", "kind": INT, "default": 0, "sample": 7},
	{"key": "day",   "kind": INT, "default": 0, "sample": 13},

	# ── The star ──
	# Mass and the lifted running total are custom: mass goes through set_star_mass(), and the
	# total is merged with maxf() because it carries slivers the mass is too coarse to hold.
	{"key": "star_mass_msun",     "custom": true},
	{"key": "star_lifted_msun",   "custom": true},
	{"key": "star_age_offset",    "on": ON_SOLAR, "prop": "star_age_offset_years",
		"kind": FLOAT, "default": 0.0},
	{"key": "star_drift_ly",      "on": ON_SOLAR, "kind": VEC3, "default": null},
	# The same journey as a 64-bit scalar; the vector above saturates past ~1.8e19 ly.  A save
	# written before this existed carries no value, and Game._migrate_star_drift takes the
	# vector's own length instead — which is exact for any drift an older run could have had.
	{"key": "star_drift_dist_ly", "on": ON_SOLAR, "kind": FLOAT, "default": -1.0},
	{"key": "star_velocity_ms",   "on": ON_SOLAR, "kind": FLOAT, "default": 0.0},
	{"key": "star_thrust_dir",    "on": ON_SOLAR, "kind": VEC3, "default": null},
	{"key": "star_thrust_target", "on": ON_SOLAR, "kind": STR, "default": ""},

	# ── The galaxy and the run's setup ──
	# The seed is custom: every position, name and territory is derived from it, so it has to be
	# pushed into StarMapPanel before anything asks for a star.
	{"key": "galaxy_seed",      "custom": true},
	# Whether Sol's cell holds the real stars (HYG) or the invented field.  Custom for the same
	# reason as the seed, and because a save without it must load as "procedural": the field its
	# stars were named in.
	{"key": "home_sky",         "custom": true},
	# Cluster seeds per hex tile.  Custom for the same reason: a save without it loads at the old
	# density, the one its clusters and its home cell were generated at.
	{"key": "cluster_count",    "custom": true},
	# How far the telescopes and colonies have resolved stars.  The map only ever widens it, but it
	# was worked out afresh from today's holdings on load, so a run that had lost its far colonies
	# loaded seeing less than it had.  Custom: it lives on StarMapPanel, and is only ever widened.
	{"key": "observation_range_ly", "custom": true},
	{"key": "setup_hostility",  "kind": FLOAT, "default": 1.0},
	{"key": "setup_climate",    "kind": FLOAT, "default": 1.0},
	# The "Neighbours" choice, as the two counts the simulation reads.  A save from before they
	# were kept loads as the Standard sky, which is what the setup screen offers by default.
	{"key": "setup_neighbours_total",   "kind": INT, "default": 6},
	{"key": "setup_neighbours_hostile", "kind": INT, "default": 3},
	{"key": "contact_doctrine", "custom": true},   # also pushed to the automation panel
	{"key": "weapon_defaults",  "custom": true},   # clamped, and filled in for older saves
	# The setup screen's choices themselves, option id -> index, put back into GameSession on
	# load so a restart after the run ends begins on its terms.  Custom because they live in
	# GameSession, not here; an older save has none and restarts on the defaults.
	{"key": "setup_choices",    "custom": true},

	# ── Research, resources, industry ──
	{"key": "research",           "custom": true},   # ResearchTree owns its own format
	{"key": "resources",          "custom": true},   # merged into the live pool, not replaced
	{"key": "planet_buildings",   "custom": true},   # renames, retired buildings, soft-lock guard
	# Samples for the same reason as the clock's: load_game drops a planet whose queue is not a
	# list of jobs or whose switched-on counts are not a dictionary, and a generic probe
	# ({name: 1}) is exactly such a planet.
	{"key": "build_queue",        "kind": RAW_DICT, "default": null,
	 "sample": {"earth": [{"building": "Biomass Burner", "work": 40.0, "progress": 15.0}]}},
	{"key": "active_buildings",   "kind": RAW_DICT, "default": null,
	 "sample": {"earth": {"Biomass Burner": 0}}},
	{"key": "extraction_focus",   "kind": RAW_DICT, "default": null},
	{"key": "keep_limits",        "kind": NESTED_FLOAT, "default": null},
	{"key": "compound_inventory", "custom": true},   # flat -> per-world format migration
	{"key": "production_jobs",    "custom": true},   # lives in the production panel
	{"key": "automation_rules",   "custom": true},   # lives in the automation panel
	{"key": "supply_routes",      "custom": true},   # each route and segment checked on load
	{"key": "policies",           "custom": true},   # retired policies are dropped
	{"key": "entropy_exported",   "kind": FLOAT, "default": 0.0},
	# The single forecast/research split, kept so an old save can be migrated into the per-track
	# allocation below (Game._migrate_compute_alloc).  Nothing reads it to decide anything.
	{"key": "compute_forecast_share", "kind": FLOAT, "default": 0.0},
	# track -> {human, ai} budget weights, and each simulation's accumulated frontier year.
	# `completed` marks a field that load_game deliberately FILLS IN after decoding it — here
	# Game._migrate_compute_alloc, which adds any track or frontier the file did not carry so an
	# older save resumes with a whole allocation.  The schema audit checks such a field for
	# containment rather than equality; without the marker the completion reads as corruption.
	{"key": "compute_alloc",      "kind": DICT_DICT,  "default": null, "completed": true},
	{"key": "foresight_frontier", "kind": DICT_FLOAT, "default": null, "completed": true},
	{"key": "atmospheric_co2",    "kind": DICT_FLOAT, "default": null},
	{"key": "solar_satellites_deployed", "custom": true},  # migrated arrays add to it

	# ── People ──
	{"key": "population",         "custom": true},   # lives in stats, and world_pop supersedes it
	{"key": "people_ever_lived",  "prop": "_people_ever_lived", "custom": true},
	{"key": "world_pop",          "custom": true},   # older saves have none; derived from colonies
	{"key": "colonized_planets",  "kind": RAW_ARRAY, "default": null},
	{"key": "colonized_stars",    "custom": true},   # followed by a resync
	{"key": "colonized_year",     "prop": "_colonized_year", "custom": true},   # back-filled
	{"key": "split_thresholds",   "prop": "_split_thresholds", "custom": true}, # back-filled
	{"key": "colony_parent",      "prop": "_colony_parent", "kind": DICT_STR, "default": null},
	# Which population settled each world, and the standing order for the next colony ship.
	# Custom because loading VALIDATES rather than copies: every stock that comes off disk is
	# put through StockData.normalise, so a renamed id, a hand-edited file and a save from
	# before stocks existed all arrive as a stock the accessors can read — including the cached
	# trait key the population loop reads, which is rebuilt from the traits rather than trusted.
	# A file without either key loads every world as the unedited baseline, which is what such
	# a run was; a file naming one of the life histories traits replaced loads unedited too,
	# because those were selected rather than written and have no equivalent.
	{"key": "world_stock",        "prop": "_world_stock", "custom": true},
	{"key": "colony_stock",       "custom": true},
	# Sequences the civilisation holds, and the requests still in flight. Both are plain: an
	# older save simply has an empty archive, which is what a run that never traded with its
	# own colonies had, and load filters out any id that is no longer a trait.
	{"key": "lineage_archive",    "kind": DICT_TRUE, "default": null},
	{"key": "lineage_transfers",  "kind": ARRAY_DICT, "default": null},
	{"key": "colony_year",        "prop": "_colony_year", "kind": DICT_YEAR, "default": null},
	{"key": "variant_parent",     "custom": true},   # replays the evolution tree into the UI
	{"key": "engulfed_planets",   "prop": "_engulfed_planets", "kind": DICT_TRUE, "default": null},
	# What has been dug or lifted out of each body, and which bodies are gone entirely.  The
	# removal ledger is nested two deep (body → layer → compound → grams) and is written
	# straight out: an older save simply has none of it, which reads as a solar system nobody
	# has taken anything out of — true of every run before this existed, and close enough for
	# one that had only ever mined.
	{"key": "body_removed",       "prop": "_body_removed", "custom": true},
	{"key": "disassembled",       "prop": "_disassembled", "kind": DICT_TRUE, "default": null},
	# Allegiance, and what has been heard about it.  All three are plain: an older save has no
	# loyalty figures, which reads as every colony being loyal — true of every run before this
	# existed — and no post in flight, which reads as every report being up to date.
	{"key": "colony_loyalty",     "kind": DICT_FLOAT, "default": null},
	{"key": "seceded",            "prop": "_seceded", "kind": DICT_FLOAT, "default": null},
	# Custom: a record per colony, nested one deep, and loading VALIDATES it — a truncated or
	# hand-edited file must not leave a report holding a string where a year should be.
	{"key": "colony_news",        "prop": "_colony_news", "custom": true},
	# Somebody else's probes: which hex cells the rival front holds, when it started, and
	# whether its signature has reached us.  All plain — an older save has no front, which reads
	# as a run that was given the galaxy to itself, and front_active() is false on a -1 year.
	{"key": "front_cells",        "kind": DICT_FLOAT, "default": null},
	{"key": "front_year",         "kind": FLOAT, "default": 0.0},
	{"key": "front_on",           "kind": BOOL, "default": false},
	{"key": "front_seen",         "kind": BOOL, "default": false},

	# What the run is remembered for.  id -> the year it was earned, so a summary can say when.
	# Plain: an older save has earned nothing, which is what an empty dict already means, and a
	# loaded run goes on earning from wherever it is.
	# `sample` is for the other direction from `completed`: load_game deliberately DROPS entries
	# here, namely ids that are no longer in the catalogue (`dont_go_extinct` was a slug of the
	# old title). A generic probe id would be thrown away and the round trip would read as a field
	# that is never loaded at all, so the table supplies a value the field can really hold.
	{"key": "achievements",       "prop": "achievements_earned", "kind": DICT_YEAR, "default": null,
	 "sample": {"kardashev": 1960}},
	# High-water marks for the run summary.  Kept rather than derived: the stats graph is
	# downsampled, and when a record was set is not recoverable from it afterwards.  An older
	# save has none, and a zero peak simply starts being beaten on the next tick.
	{"key": "peak_population",      "kind": FLOAT, "default": 0.0},
	{"key": "peak_population_year", "kind": YEAR,  "default": 0},
	{"key": "peak_stars",           "kind": INT,   "default": 0},
	{"key": "peak_worlds",          "kind": INT,   "default": 0},
	# -1, not 0: "the front was never seen" and "it arrived before we had anything" are
	# different facts and the summary says different things about them.
	{"key": "stars_at_front",       "kind": INT,   "default": -1},
	# What last went badly wrong, so the extinction screen can say what did it. An older save
	# has none, which reads as "nothing recent" — the same answer a quiet run gives.
	{"key": "last_catastrophe",     "prop": "_last_catastrophe", "kind": RAW_DICT, "default": null},

	# ── Launches and flights ──
	{"key": "active_launches",      "custom": true},  # reserved swarm slots are recounted
	{"key": "next_launch_id",       "prop": "_next_launch_id", "custom": true},
	{"key": "interstellar_missions", "kind": ARRAY_DICT, "default": null},
	{"key": "probe_missions",        "kind": ARRAY_DICT, "default": null},
	{"key": "outgoing_messages",     "kind": ARRAY_DICT, "default": null},
	{"key": "interstellar_attacks",  "kind": ARRAY_DICT, "default": null},
	{"key": "incoming_attacks",      "kind": ARRAY_DICT, "default": null},
	{"key": "comm_relays",           "kind": DICT_TRUE, "default": null},
	{"key": "vn_orders",             "prop": "_vn_orders", "kind": DICT_DICT, "default": null},
	{"key": "vn_seeds",              "custom": true},  # stored as keys; older saves fall back
	# The swarm's work queues: lineages waiting to launch (only the part not yet worked through)
	# and systems waiting for the nearest colony.  Custom because the first is written from a
	# cursor and both are typed arrays; an older save has neither and starts them empty.
	{"key": "vn_pending",            "custom": true},
	{"key": "vn_freed",              "custom": true},
	{"key": "vn_milestone_idx",      "prop": "_vn_milestone_idx", "kind": INT, "default": 0},

	# ── The frontier ──
	{"key": "regions",           "prop": "_regions", "custom": true},   # fixed record shape
	{"key": "region_last_year",  "prop": "_region_last_year", "kind": FLOAT,
		"default": DEFAULT_YEAR},
	{"key": "cluster_last_year", "prop": "_cluster_last_year", "kind": FLOAT,
		"default": DEFAULT_YEAR},
	{"key": "cluster_colonized", "kind": DICT_FLOAT, "default": null},
	{"key": "cluster_aliens",    "kind": DICT_FLOAT, "default": null},
	{"key": "infra_probed",      "prop": "_infra_probed", "kind": DICT_TRUE, "default": null},

	# ── Neighbours ──
	{"key": "star_factions",    "custom": true},   # absent in old saves: seeded fresh
	# The player's own government's name, as renamed on the Factions tab.  An older save is the
	# default name.
	{"key": "player_faction_name", "kind": STR, "default": "United Earth"},
	{"key": "star_polity",      "kind": DICT_STR, "default": null},
	{"key": "factions",         "prop": "_factions", "kind": RAW_DICT, "default": null},
	{"key": "races",            "prop": "_races", "kind": RAW_DICT, "default": null},
	# The serial the next breakaway polity's id takes.  -1 in a save from before it, which
	# Game._next_polity_serial reads as "start past every serial the ids already carry".
	{"key": "polity_serial",    "prop": "_polity_serial", "kind": INT, "default": -1},
	{"key": "known_alignments", "prop": "_known_alignments", "kind": DICT_TRUE, "default": null},
	{"key": "alien_since",      "prop": "_alien_since", "custom": true},   # derived when absent
	{"key": "detected_aliens",  "prop": "_detected_aliens", "kind": DICT_TRUE, "default": null},
	{"key": "alien_fired",      "prop": "_alien_fired", "custom": true},   # fixed record shape
	{"key": "alien_last_year",  "prop": "_alien_last_year", "kind": FLOAT,
		"default": DEFAULT_YEAR},
	{"key": "deterrent_active", "prop": "_deterrent_active", "kind": BOOL, "default": false},
	# Latched the first time a star outside the home cell is held; unlocks the Sol cluster on
	# the map.  Saved rather than re-derived so it survives losing the colony that set it.
	{"key": "left_sol_cell", "prop": "left_sol_cell", "kind": BOOL, "default": false},
	# Latched when Sol's death leaves the species alive elsewhere.  Saved because the extinction
	# check reads it: unsaved, every load of a run that had outlived Sol announced the loss again,
	# and one whose holdings beyond Sol had since been lost ended on the spot.
	{"key": "has_left_solar_system", "kind": BOOL, "default": false},
	{"key": "diplo_status",     "prop": "_diplo_status", "kind": DICT_STR, "default": null},
	{"key": "grudges",          "prop": "_grudges", "kind": DICT_INT, "default": null},
	# Third-party punishment: what the alliance owes whom, its strikes in flight, and who struck
	# first with each government.  An older save has none, and starts with nothing owed.
	{"key": "punish_owed",      "prop": "_punish_owed", "kind": DICT_DICT, "default": null},
	{"key": "allied_strikes",   "kind": ARRAY_DICT, "default": null},
	{"key": "first_hostile",    "prop": "_first_hostile", "kind": DICT_STR, "default": null},
	# The governments the player has seen, and what has passed with each.  An older save has
	# neither; Game._migrate_faction_known lists its detected governments with empty records.
	{"key": "faction_known",    "prop": "_faction_known", "kind": RAW_DICT, "default": null},
	{"key": "faction_log",      "prop": "_faction_log", "kind": RAW_DICT, "default": null},

	# ── Catastrophe schedule ──
	# The three "next" years are custom: an older save with no schedule gets a fresh one rolled
	# from the year it is being loaded at, which a constant default cannot express.
	{"key": "next_impact_year",   "prop": "_next_impact_year", "custom": true},
	{"key": "next_pandemic_year", "prop": "_next_pandemic_year", "custom": true},
	{"key": "next_nuclear_year",  "prop": "_next_nuclear_year", "custom": true},
	{"key": "arms_strain",        "prop": "_arms_strain", "kind": FLOAT, "default": 0.0},
	{"key": "next_ai_year",       "prop": "_next_ai_year", "custom": true},
	# Both stocks default to zero, which is exactly right for a save made before the machines
	# were a threat: that run never pushed capability, so it has none to be exposed by.
	{"key": "ai_capability",      "prop": "_ai_capability", "kind": FLOAT, "default": 0.0},
	{"key": "ai_understood",      "prop": "_ai_understood", "kind": FLOAT, "default": 0.0},

	# ── How far each sliced pass has got ──
	# The passes that walk a long roster a slice a tick credit each world they reach with the span
	# since it was last reached, a whole sweep.  Their cursors were not saved, so a load started
	# them at the top again: the worlds visited just before the save were visited again at once and
	# credited a second sweep, and in one run a colony seceded three years before it would have.  A
	# save without them starts at the top, as every load used to.  Each has a `sample` of 0 because
	# load_game puts a cursor past the end of its list back inside it, and the schema audit's run
	# has next to nothing in those lists.
	{"key": "allegiance_cursor", "prop": "_allegiance_cursor", "kind": INT, "default": 0,
	 "sample": 0},
	{"key": "econ_cursor",       "prop": "_econ_cursor",       "kind": INT, "default": 0,
	 "sample": 0},
	{"key": "adapt_cursor",      "prop": "_adapt_cursor",      "kind": INT, "default": 0,
	 "sample": 0},
	{"key": "vn_resume_idx",     "prop": "_vn_resume_idx",     "kind": INT, "default": 0,
	 "sample": 0},
	# The year the swarm last went back over its lineages; the default is "never", so an older
	# save goes back over them on its first year, as every load used to.
	{"key": "vn_resume_year",    "prop": "_vn_resume_year",    "kind": FLOAT, "default": -1.0e18},

	# ── Panels that keep their own state ──
	{"key": "stats_history", "custom": true},
]


## The property a row refers to.
static func prop_of(f: Dictionary) -> String:
	return str(f.get("prop", f["key"]))


## True when Game.gd writes and reads this field by hand.
static func is_custom(f: Dictionary) -> bool:
	return bool(f.get("custom", false))


## Every key the save file is expected to contain, custom ones included.
static func all_keys() -> Array[String]:
	var out: Array[String] = []
	for f: Dictionary in FIELDS:
		out.append(str(f["key"]))
	return out


## The rows this module handles itself.
static func plain_fields() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f: Dictionary in FIELDS:
		if not is_custom(f):
			out.append(f)
	return out


## Read every plain field out of the game and into a Dictionary ready for JSON.
static func encode(game: Node, solar: Node) -> Dictionary:
	var out: Dictionary = {}
	for f: Dictionary in plain_fields():
		var src: Node = solar if str(f.get("on", ON_GAME)) == ON_SOLAR else game
		var v: Variant = src.get(prop_of(f))
		out[str(f["key"])] = _to_json(v, int(f["kind"]))
	return out


## Put every plain field back.  Rows are applied in table order, so the clock is restored before
## the clocks that default to it.
static func decode(data: Dictionary, game: Node, solar: Node) -> void:
	for f: Dictionary in plain_fields():
		var dst: Node = solar if str(f.get("on", ON_GAME)) == ON_SOLAR else game
		var key: String = str(f["key"])
		var kind: int = int(f["kind"])
		var fallback: Variant = f.get("default", null)
		if typeof(fallback) == TYPE_STRING and str(fallback) == DEFAULT_YEAR:
			fallback = float(game.year)
		dst.set(prop_of(f), _from_json(data.get(key, null), kind, fallback))


## A value on its way out to JSON.  Only the container kinds need anything doing: a Vector3 has
## no JSON form, and the rest are already numbers, strings or plain collections.
static func _to_json(v: Variant, kind: int) -> Variant:
	match kind:
		VEC3:
			var p: Vector3 = v
			return [p.x, p.y, p.z]
		_:
			return v


## A value on its way back in, forced to the type the game expects.  `fallback` is used whenever
## the key is missing or holds the wrong sort of thing — which is what lets an older save load.
## An entry of a map that is not what the map holds is left out, as if it had never been written.
static func _from_json(v: Variant, kind: int, fallback: Variant) -> Variant:
	match kind:
		INT:
			return whole(v, int(fallback))
		FLOAT:
			return num(v, float(fallback))
		BOOL:
			return flag(v, bool(fallback))
		STR:
			return str(v) if v != null else str(fallback)
		VEC3:
			# Three numbers or nothing: a half-written vector is no vector.
			if v is Array and (v as Array).size() == 3 \
					and is_num(v[0]) and is_num(v[1]) and is_num(v[2]):
				return Vector3(float(v[0]), float(v[1]), float(v[2]))
			return Vector3.ZERO
		RAW_DICT:
			return v if v is Dictionary else {}
		RAW_ARRAY:
			return v if v is Array else []
		DICT_FLOAT:
			var df: Dictionary = {}
			if v is Dictionary:
				for k: String in v:
					if is_num(v[k]):
						df[k] = float(v[k])
			return df
		DICT_INT:
			var di: Dictionary = {}
			if v is Dictionary:
				for k: String in v:
					if is_num(v[k]):
						di[k] = int(v[k])
			return di
		YEAR:
			return year_of(v, fallback)
		DICT_YEAR:
			var dy: Dictionary = {}
			if v is Dictionary:
				for k: String in v:
					if is_num(v[k]):
						dy[k] = Years.held(v[k])
			return dy
		DICT_STR:
			var ds: Dictionary = {}
			if v is Dictionary:
				for k: String in v:
					ds[k] = str(v[k])
			return ds
		DICT_TRUE:
			var dt: Dictionary = {}
			if v is Dictionary:
				for k: String in v:
					dt[k] = true
			return dt
		DICT_DICT:
			var dd: Dictionary = {}
			if v is Dictionary:
				for k: String in v:
					if v[k] is Dictionary:
						dd[k] = (v[k] as Dictionary).duplicate()
			return dd
		ARRAY_DICT:
			var ad: Array = []
			if v is Array:
				for e in v:
					if e is Dictionary:
						ad.append((e as Dictionary).duplicate())
			return ad
		ARRAY_STR:
			var as_: Array = []
			if v is Array:
				for e in v:
					as_.append(str(e))
			return as_
		NESTED_FLOAT:
			var nf: Dictionary = {}
			if v is Dictionary:
				for outer: String in v:
					if not (v[outer] is Dictionary):
						continue
					var inner: Dictionary = {}
					for k: String in v[outer]:
						if is_num(v[outer][k]):
							inner[k] = float(v[outer][k])
					if not inner.is_empty():
						nf[outer] = inner
			return nf
	return fallback


# ── A value a damaged file may hold ───────────────────────────────────────────
# For the fields Game.gd reads by hand, and the panels that keep their own format.  JSON writes a
# NaN as null, and a hand-edited or truncated file can hold anything at all; float(null), int(null)
# and a number cast to a Dictionary are script errors.  One of them abandoned load_game halfway,
# _ready took the load as failed and started a new run on top of whatever had been set by then, and
# the saved run was gone for the sake of one figure.  These take the fallback instead, as the codecs
# above do, so a bad value costs that value alone.

## Whether a value off the file is a number.
static func is_num(v: Variant) -> bool:
	return v is float or v is int


## A number off the file, or `fallback` when the file holds anything else there.
static func num(v: Variant, fallback: float = 0.0) -> float:
	return float(v) if is_num(v) else fallback


## The same, as a whole number.
static func whole(v: Variant, fallback: int = 0) -> int:
	return int(v) if is_num(v) else fallback


## A calendar year off the file, held as Game holds the year (Years.held): an int below the
## threshold, as whole() gave, and the float it is past it, where whole() wrapped it to the most
## negative number an int has.
static func year_of(v: Variant, fallback: Variant = 0) -> Variant:
	return Years.held(v) if is_num(v) else Years.held(fallback)


## A yes or no off the file: a bool, or a number read as one; `fallback` for anything else.
static func flag(v: Variant, fallback: bool = false) -> bool:
	if v is bool:
		return v
	return float(v) != 0.0 if is_num(v) else fallback


## Put `text` at `path`, whole or not at all: false leaves whatever was there as it was.
##
## Opening a file to write it empties it, so a crash or a full disk partway through a save took
## the save it was replacing, which is often the only one of the run.  And a write that failed was
## reported as a save.  So it is written beside the old file, read back for its length, and only
## then renamed over it.  A crash leaves the old save and perhaps a ".tmp", which no list of saves
## shows and the next save writes over.
##
## On Windows Godot renames over a file by deleting it first, so there is a moment when the ".tmp"
## is the only copy.  It is kept if the rename fails there, and recover_files() puts it in place.
static func write_file(path: String, text: String) -> bool:
	var tmp: String = path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	# What reached the disk, not what was asked for: the last of it is only written as the file
	# closes, when there is nothing left to ask whether it worked.
	var back := FileAccess.open(tmp, FileAccess.READ)
	var whole: bool = back != null and back.get_length() == text.to_utf8_buffer().size()
	if back != null:
		back.close()
	if whole and DirAccess.rename_absolute(tmp, path) == OK:
		return true
	if not whole or FileAccess.file_exists(path):
		DirAccess.remove_absolute(tmp)
	return false


## Finish any write_file() in `dir_path` that stopped between losing the old file and naming the
## new one: a whole ".tmp" with no save beside it takes the save's name.  One cut short is left.
static func recover_files(dir_path: String) -> void:
	for f: String in DirAccess.get_files_at(dir_path):
		if not f.ends_with(".json.tmp"):
			continue
		var tmp: String = dir_path.path_join(f)
		var path: String = tmp.trim_suffix(".tmp")
		if FileAccess.file_exists(path):
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(tmp)) == OK and json.data is Dictionary:
			DirAccess.rename_absolute(tmp, path)
