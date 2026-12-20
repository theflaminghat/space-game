class_name Polities
extends RefCounted

## Who lives out there: the species, and the states they organise themselves into.
##
## These are two different things and the game had neither — an inhabited star carried the word
## "aggressive" or "peaceful" and nothing else.  A RACE is a species: one biology, one homeworld
## region, spread across however much sky it has reached.  A FACTION is a polity: a government
## holding some stars, belonging to a race.  One race commonly has several, and they need not
## agree with each other — a peaceful Thessi compact and a hostile Thessi dominion are both
## Thessi, and the player meets them separately.
##
## A government has two traits, and they are rolled apart (see TEMPERAMENTS and ATTITUDES).  What
## it is — whether it arms and conquers — is not how it regards us: an aggressive dominion can be
## our friend while it takes its neighbours' systems, and a peaceful compact can hate us.
##
## Everything here is derived from position and the galaxy seed, the way the star field is: a
## volume of space always produces the same race with the same name, whoever asks and whenever.
## Nothing is stored, so nothing has to be saved, migrated, or kept in step with a star list.
##
## The nesting is what makes the two layers distinct on the map:
##   RACE_CELL_LY   — a race's whole territory, so neighbours are usually kin
##   FACTION_CELL_LY — one polity inside it, so a race's space is politically divided

## Territory sizes.  A race spans several thousand light-years; a polity a few hundred, which is
## about the scale at which light-lag makes a single government implausible anyway.
const RACE_CELL_LY: float = 4000.0
const FACTION_CELL_LY: float = 800.0

## Share of polities that are hostile TO US.  Overridden per run by the setup screen's choice,
## which is where the player sets how many of the neighbours mean them harm.
const DEFAULT_HOSTILE_SHARE: float = 0.5

## A polity's TEMPERAMENT: how it carries itself among the stars, whoever it is dealing with.  It
## is what star_factions holds per star and what a faction dict carries as "alignment".
##
##   aggressive  builds an offensive arsenal — lasers, missiles, berserkers — and conquers its
##               neighbours' systems.
##   guarded     rings its worlds with lasers and builds nothing else: armed to be left alone.
##   neutral     unarmed.
##   peaceful    unarmed.
##
## None of this says what it thinks of us: see ATTITUDES.  Its name follows its temperament.
const TEMPERAMENTS: Array = ["aggressive", "guarded", "neutral", "peaceful"]
## Share of polities that are aggressive, and how the rest divide among the other three, summing
## to 1.  Fixed rather than the setup's: the setup says how many neighbours are hostile to us,
## and a government's temperament is not about us.  They are the Standard sky's figures, which is
## what the two were when they were one roll.
const AGGRESSIVE_SHARE: float = 0.5
const CALM_SHARES: Dictionary = {"guarded": 0.3, "neutral": 0.35, "peaceful": 0.35}

## A polity's ATTITUDE: how it regards us, most hostile first.  A faction dict carries it as
## "attitude".
##
##   hostile     fires on human worlds, and answers an alliance overture with war.  It arms to do
##               it, whatever its temperament (fields_arsenal): a peaceful compact that means us
##               harm builds the weapons for it.
##   unfriendly  starts nothing.  Will trade only at a steep premium and never allies.
##   neutral     trades at a modest premium, and allies only with a civilisation it is already
##               trading with: an overture from a stranger is declined, not resented.
##   friendly    trades at par, and accepts an alliance.
##
## "allied" is not an attitude: it is a STANDING (Game._diplo_status), which an accepted alliance
## overture sets, as war is.  The map shows both over the attitude, because those are what has
## passed between us.
const ATTITUDES: Array = ["hostile", "unfriendly", "neutral", "friendly"]
## How the polities that are NOT hostile to us divide among the other three.  The hostile share
## is the setup screen's to choose; what remains is split here, summing to 1.
const CALM_ATTITUDES: Dictionary = {"unfriendly": 0.3, "neutral": 0.35, "friendly": 0.35}

# ── Name construction ─────────────────────────────────────────────────────────
# Syllables rather than a fixed list: a fixed list runs out, and a galaxy is large.  The pieces
# are chosen to be pronounceable in combination and to avoid reading as human place names.
const RACE_HEAD: Array = ["Thes", "Korv", "Ily", "Vash", "Zhan", "Mor", "Ael", "Tur", "Oss",
	"Kel", "Nyx", "Sar", "Dra", "Emb", "Hal", "Vor", "Ish", "Qel", "Tan", "Ura"]
const RACE_MID: Array = ["", "", "ar", "en", "ith", "or", "ai", "ul", "esh", "ov"]
const RACE_TAIL: Array = ["si", "ani", "ek", "ir", "oth", "ua", "im", "ex", "ara", "un"]

## What a polity calls itself.  Split by temperament: the aggressive forms lean to command, the
## guarded ones to walls, the neutral ones to plain administration and the peaceful ones to
## agreement — the name is the first thing the player learns about a neighbour, and it says what
## the government is, not what it thinks of us.  No form is the tail of another, so
## name_matches_alignment can tell them apart exactly.
const AGGRESSIVE_FORMS: Array = [
	"%s Dominion", "%s Hegemony", "%s Ascendancy", "%s War Council", "%s Supremacy",
	"Iron %s Order", "%s Conclave of Arms"]
const GUARDED_FORMS: Array = [
	"%s Directorate", "%s Bastion", "%s Sovereignty", "Closed Worlds of %s", "%s Citadel",
	"%s Enclave", "%s Watch"]
const NEUTRAL_FORMS: Array = [
	"%s Federation", "%s Republic", "%s Union", "%s Collective", "Independent %s Systems",
	"%s Consortium", "%s Polity"]
const PEACEFUL_FORMS: Array = [
	"%s Compact", "%s Concord", "%s Assembly", "Free Worlds of %s", "%s Commonwealth",
	"%s Covenant", "%s League"]
## Distinguishes polities of the same race, so two Thessi states do not share a name.
const ORDINALS: Array = ["", "", "Second ", "Third ", "Outer ", "Inner ", "Greater ", "Lesser ",
	"Old ", "New "]


## Cell index of a position on a grid of `size` light-years.
static func _cell(pos: Vector3, size: float) -> Vector3i:
	return Vector3i(floori(pos.x / size), floori(pos.y / size), floori(pos.z / size))


## A stable seed for a cell: its index, the grid it is on, and the run's galaxy seed.
static func _seed_for(cell: Vector3i, salt: int, galaxy_seed: int) -> int:
	var h: int = (galaxy_seed ^ salt) * 0x9E3779B1
	h = (h ^ (cell.x * 0x85EBCA6B)) * 0xC2B2AE35
	h = (h ^ (cell.y * 0x27D4EB2F)) * 0x165667B1
	h = (h ^ (cell.z * 0x2545F491)) * 0x9E3779B1
	return absi(h) & 0x7FFFFFFF


## The race whose territory contains `pos`: { id, name }.
static func race_at(pos: Vector3, galaxy_seed: int) -> Dictionary:
	var cell: Vector3i = _cell(pos, RACE_CELL_LY)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for(cell, 0x5EED_1, galaxy_seed)
	var name: String = str(RACE_HEAD[rng.randi() % RACE_HEAD.size()]) \
		+ str(RACE_MID[rng.randi() % RACE_MID.size()]) \
		+ str(RACE_TAIL[rng.randi() % RACE_TAIL.size()])
	# The seed is part of the id, not just the name: ids are saved, and two runs of different
	# galaxies must not hand the same id to different species.
	return {"id": "race_%d_%d.%d.%d" % [galaxy_seed, cell.x, cell.y, cell.z], "name": name}


## The polity holding `pos`: { id, name, alignment, attitude, race_id, race_name }.
## "alignment" is its temperament and "attitude" how it regards us; they are rolled apart.
##
## `hostile_share` comes from the run's setup choice, so a sky the player asked to be half hostile
## stays half hostile wherever they travel.
## `force_hostile` overrides the attitude the volume would otherwise get: -1 derives it, 0 forces
## it not hostile (one of the other three, rolled as usual), 1 forces hostile.  The setup screen
## fixes how many of the FIRST neighbours mean us harm.  Every roll is drawn whether or not it is
## used, so forcing the attitude leaves the temperament, the name and the rest where they were.
static func faction_at(pos: Vector3, galaxy_seed: int,
		hostile_share: float = DEFAULT_HOSTILE_SHARE, force_hostile: int = -1) -> Dictionary:
	var race: Dictionary = race_at(pos, galaxy_seed)
	var cell: Vector3i = _cell(pos, FACTION_CELL_LY)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for(cell, 0x5EED_2, galaxy_seed)
	var traits: Dictionary = _roll_traits(rng, hostile_share, force_hostile)
	return {
		"id": "pol_%d_%d.%d.%d" % [galaxy_seed, cell.x, cell.y, cell.z],
		"name": str(traits["ordinal"]) + (str(traits["form"]) % str(race["name"])),
		# The word the rest of the game already speaks: star_factions holds this.
		"alignment": str(traits["temperament"]),
		"attitude": str(traits["attitude"]),
		"race_id": str(race["id"]),
		"race_name": str(race["name"]),
	}


## A government's traits, from its generator: {temperament, attitude, form, ordinal}.  Six draws,
## always all six and always in this order, so that forcing one trait moves nothing else.
static func _roll_traits(rng: RandomNumberGenerator, hostile_share: float,
		force_hostile: int = -1) -> Dictionary:
	var temper_roll: float = rng.randf()
	var calm_temper: String = _calm_pick(rng.randf(), CALM_SHARES, "peaceful")
	var temperament: String = "aggressive" if temper_roll < AGGRESSIVE_SHARE else calm_temper
	var forms: Array = forms_for(temperament)
	var form: String = str(forms[rng.randi() % forms.size()])
	var ordinal: String = str(ORDINALS[rng.randi() % ORDINALS.size()])
	var hostile_roll: bool = rng.randf() < clampf(hostile_share, 0.0, 1.0)
	var calm_attitude: String = _calm_pick(rng.randf(), CALM_ATTITUDES, "friendly")
	var hostile: bool = hostile_roll if force_hostile < 0 else force_hostile == 1
	return {"temperament": temperament, "attitude": "hostile" if hostile else calm_attitude,
		"form": form, "ordinal": ordinal}


## Which key of `shares` (in its order, summing to 1) a roll in [0, 1) falls in.
static func _calm_pick(roll: float, shares: Dictionary, last: String) -> String:
	var acc: float = 0.0
	for k: String in shares:
		acc += float(shares[k])
		if roll < acc:
			return k
	return last


## The name forms a polity of this temperament chooses from.  "unfriendly" is the guarded
## temperament's name in a save from before attitude was its own trait.
static func forms_for(alignment: String) -> Array:
	match alignment:
		"aggressive":
			return AGGRESSIVE_FORMS
		"guarded", "unfriendly":
			return GUARDED_FORMS
		"neutral":
			return NEUTRAL_FORMS
	return PEACEFUL_FORMS


## A breakaway state: the same species, a government of its own.
##
## A polity that has grown past what light-lag lets one government administer does not keep
## growing — its far colonies stop taking orders.  The splinter keeps the race (biology does not
## secede) and gets its own name, its own id and its own politics, which is how a species ends up
## with a dozen mutually disagreeing states over deep time.
##
## `attitude`, when given, is how it regards us from the start in place of a roll: a colony of
## ours that declares for itself parts friendly (Game._secede_colony).  Its temperament is rolled
## either way.
static func splinter_of(parent: Dictionary, pos: Vector3, galaxy_seed: int, serial: int,
		hostile_share: float = DEFAULT_HOSTILE_SHARE, attitude: String = "") -> Dictionary:
	var cell: Vector3i = _cell(pos, FACTION_CELL_LY)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for(cell, 0x5EED_3 ^ (serial * 0x9E3779B1), galaxy_seed)
	var race_name: String = str(parent.get("race_name", "?"))
	var traits: Dictionary = _roll_traits(rng, hostile_share)
	return {
		"id": "pol_%d_%d.%d.%d_s%d" % [galaxy_seed, cell.x, cell.y, cell.z, serial],
		"name": str(traits["ordinal"]) + (str(traits["form"]) % race_name),
		"alignment": str(traits["temperament"]),
		"attitude": attitude if ATTITUDES.has(attitude) else str(traits["attitude"]),
		"race_id": str(parent.get("race_id", "")),
		"race_name": race_name,
		"splinter": true,
	}


## The government our attack fleet installs at a system it took (Game._install_client): the same
## people as `parent` under a state of their own, allied to us.  Peaceful, as a state that owes its
## existence to an alliance is, and named so (forms_for), so the name still says what it is; and
## friendly, which the alliance it is installed under says as well.  Its id ends in a serial like
## a breakaway's, which is how Game._next_polity_serial counts both.
static func client_of(parent: Dictionary, pos: Vector3, galaxy_seed: int, serial: int) -> Dictionary:
	var cell: Vector3i = _cell(pos, FACTION_CELL_LY)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for(cell, 0xC11E47 ^ (serial * 0x9E3779B1), galaxy_seed)
	var race_name: String = str(parent.get("race_name", "?"))
	var forms: Array = forms_for("peaceful")
	var form: String = str(forms[rng.randi() % forms.size()])
	var ordinal: String = str(ORDINALS[rng.randi() % ORDINALS.size()])
	return {
		"id": "pol_%d_%d.%d.%d_s%d" % [galaxy_seed, cell.x, cell.y, cell.z, serial],
		"name": ordinal + (form % race_name),
		"alignment": "peaceful",
		"attitude": "friendly",
		"race_id": str(parent.get("race_id", "")),
		"race_name": race_name,
		"client": true,
		"parent_id": str(parent.get("id", "")),
		"parent_name": str(parent.get("name", "")),
	}


## Whether a polity's name reads as what it is.  The ordinals are prefixes, so a name always
## ENDS with one of the forms filled in with its race's name — which makes this exact rather
## than a guess at keywords.  Worth being able to assert: the name is the first thing the player
## learns about a neighbour, and it should not mislead.
static func name_matches_alignment(faction: Dictionary) -> bool:
	var name: String = str(faction.get("name", ""))
	var race: String = str(faction.get("race_name", ""))
	for form: String in forms_for(str(faction.get("alignment", ""))):
		if name.ends_with(form % race):
			return true
	return false


## Whether a government rings its worlds with lasers: the aggressive and the guarded, who arm
## by temperament, and any that is hostile to us, which arms to fight us.
static func fields_lasers(alignment: String, attitude: String = "") -> bool:
	return alignment == "aggressive" or alignment == "guarded" or attitude == "hostile"


## Whether a government builds an offensive arsenal, missiles and berserkers: one that means to use
## it — an aggressive one, on whoever is near, or one hostile to us, on us.
static func fields_arsenal(alignment: String, attitude: String = "") -> bool:
	return alignment == "aggressive" or attitude == "hostile"


## How a government regards us when nothing says so: from a save made while temperament was the
## whole of it, when an aggressive government was hostile to us, an unfriendly one unfriendly, a
## neutral one neutral and a peaceful one friendly.  The guarded temperament was called unfriendly
## then, and is read as it was.
static func legacy_attitude(alignment: String) -> String:
	match alignment:
		"aggressive":
			return "hostile"
		"guarded", "unfriendly":
			return "unfriendly"
		"neutral":
			return "neutral"
	return "friendly"


## A government's attitude, or legacy_attitude of its temperament for a dict without one.
static func attitude_of(faction: Dictionary) -> String:
	var a: String = str(faction.get("attitude", ""))
	return a if a != "" else legacy_attitude(str(faction.get("alignment", "")))


## A state one of our colonies became by declaring for itself: human, a splinter, and with no
## parent government recorded, which an alien breakaway always has.
static func is_our_breakaway(faction: Dictionary) -> bool:
	return bool(faction.get("splinter", false)) \
		and str(faction.get("race_name", "")) == AllegianceData.HUMAN_RACE \
		and str(faction.get("parent_id", "")) == ""


## Bring a faction dict from a save made before attitude was its own trait into line: it gets the
## attitude its temperament implied, and "unfriendly" as a temperament is "guarded".  A colony of
## ours that declared for itself — a human breakaway with no parent government recorded, which
## an alien one always has — parts friendly now (Game._secede_colony), so it is given that.
## True if anything changed.
static func migrate(faction: Dictionary) -> bool:
	var changed: bool = false
	if not faction.has("attitude"):
		faction["attitude"] = "friendly" if is_our_breakaway(faction) \
			else legacy_attitude(str(faction.get("alignment", "")))
		changed = true
	if str(faction.get("alignment", "")) == "unfriendly":
		faction["alignment"] = "guarded"
		changed = true
	return changed


# ── A species' colour ─────────────────────────────────────────────────────────
## The star map's species view paints each species in one of these.  Human green is left out —
## humanity is drawn in the green its own stars always are — and the first eight are the most
## distinct of the set, because those are the eight territories that meet at Sol (see race_color).
const SPECIES_COLORS: Array[Color] = [
	Color(1.00, 0.42, 0.42),   # coral
	Color(0.30, 0.90, 0.95),   # cyan
	Color(0.95, 0.85, 0.30),   # gold
	Color(0.80, 0.45, 1.00),   # violet
	Color(1.00, 0.62, 0.22),   # orange
	Color(0.40, 0.62, 1.00),   # azure
	Color(1.00, 0.40, 0.85),   # magenta
	Color(0.72, 0.95, 0.30),   # chartreuse
	Color(1.00, 0.72, 0.80),   # pink
	Color(0.56, 0.48, 1.00),   # indigo
	Color(0.85, 0.70, 0.50),   # tan
	Color(0.62, 0.80, 0.86),   # steel
]

## A species' colour, from its id alone — derived like everything else here, so nothing is saved
## and every run, panel and save agrees.
##
## The id carries the race's territory cell, and the colour is chosen from that cell's position
## so that territories sharing a face never share a colour: a step along x, y or z moves 1, 2 or
## 4 places round the twelve.  Sol sits on the corner where eight cells meet, and those eight land
## on eight different colours — the first eight — so the neighbourhood the player starts in is
## never two species painted alike.
static func race_color(race_id: String) -> Color:
	var cell_txt: String = race_id.get_slice("_", race_id.get_slice_count("_") - 1)
	var parts: PackedStringArray = cell_txt.split(".")
	var slot: int = 0
	if parts.size() == 3 and parts[0].is_valid_int() and parts[1].is_valid_int() \
			and parts[2].is_valid_int():
		slot = posmod(parts[0].to_int() + 2 * parts[1].to_int() + 4 * parts[2].to_int() + 7,
			SPECIES_COLORS.size())
	else:
		slot = posmod(race_id.hash(), SPECIES_COLORS.size())
	return SPECIES_COLORS[slot]


## How a neighbour is introduced in one line: the polity and the species behind it.
static func describe(faction: Dictionary) -> String:
	if faction.is_empty():
		return ""
	return "%s (%s)" % [str(faction.get("name", "?")), str(faction.get("race_name", "?"))]
