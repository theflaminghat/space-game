class_name FactionIntel
extends RefCounted

## What the player knows about the other governments: who they are, which of their systems can be
## seen and what those show, and what has passed between them and us.
##
## The facts are Game's.  This decides how much of them the instruments can state — a figure the
## telescopes cannot resolve reads "unknown", and a system the telescopes have not found is not
## listed at all — and puts the rest in the shape the politics page's Factions tab draws.  Nothing
## here holds state, so the star map and the tab cannot disagree about what is known.

## The id the Factions tab lists the player's own government under.  No generated government's
## id begins with "@".
const PLAYER_ID: String = "@player"
## The player's government's name until they rename it.
const DEFAULT_PLAYER_NAME: String = "United Earth"
## The longest name the player may give it.
const PLAYER_NAME_MAX: int = 48

## Chronicle entries kept per government, oldest dropped first.  A record, not an archive: a
## thousand governments at forty lines each is a few hundred kilobytes of save.
const LOG_CAP: int = 40

## How sharp the view of a system has to be (Game._alien_intel's "detail", 0..1) before a figure can
## be stated rather than read as "unknown".  The offensive arsenal is the hardest thing to resolve
## from afar.  A returned probe states everything.
const RESOLVE_DYSON: float = 0.2
const RESOLVE_TELESCOPES: float = 0.5
const RESOLVE_LASERS: float = 0.8
const RESOLVE_ARSENAL: float = 0.9

## The diplomatic standings, most consequential first — the order a government's standing is
## summarised in when its systems do not all stand the same way.
const STANDINGS: Array = ["war", "allied", "trading", "contact"]

## Weapon kinds as the record names them.
const WEAPON_NAMES: Dictionary = {
	"missile": ["relativistic missile", "relativistic missiles"],
	"laser": ["laser pulse", "laser pulses"],
	"berserker": ["berserker seed", "berserker seeds"],
	"fleet": ["warship", "warships"],
}


## One system's infrastructure as it can be stated: a figure, or "unknown".
static func readout(d: Dictionary) -> Dictionary:
	var probed: bool = bool(d.get("probed", false))
	var detail: float = float(d.get("detail", 0.0))
	return {
		"dyson": ("%d%%" % int(round(float(d.get("dyson", 0.0)) * 100.0)))
			if (probed or detail > RESOLVE_DYSON) else "unknown",
		"telescopes": ("%d" % int(d.get("telescopes", 0)))
			if (probed or detail > RESOLVE_TELESCOPES) else "unknown",
		"lasers": ("%d" % int(d.get("lasers", 0)))
			if (probed or detail > RESOLVE_LASERS) else "unknown",
		"missiles": ("%d" % int(d.get("missiles", 0)))
			if (probed or detail > RESOLVE_ARSENAL) else "unknown",
		"berserkers": ("%d" % int(d.get("berserkers", 0)))
			if (probed or detail > RESOLVE_ARSENAL) else "unknown",
	}


## A diplomatic standing as the page prints it.
static func standing_label(standing: String) -> String:
	match standing:
		"war":
			return "At war"
		"allied":
			return "Allied"
		"trading":
			return "Trading"
		"contact":
			return "In contact"
		_:
			return "No contact"


## A calendar year as the record prints it: in full, grouped, up to a million — a reply due in
## 225,008 is not "225K" — and in the timeline's short form beyond, where single years stop
## meaning anything.
static func fmt_year(y: float) -> String:
	if y >= 1.0e6 or y < 0.0:
		return TimelineCanvas.fmt_year(y)
	var digits: String = str(int(round(y)))
	var out: String = ""
	for i in range(digits.length()):
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return out


## "1 relativistic missile", "3 berserker seeds".
static func weapon_text(kind: String, n: int = 1) -> String:
	var names: Array = WEAPON_NAMES.get(kind, [kind, kind + "s"])
	return "%d %s" % [n, str(names[0] if n == 1 else names[1])]


## What the list needs of one government's detected systems, gathered as Game walks them: how
## many, the nearest, how they stand with us, and whether any has shown its traits.
static func new_group() -> Dictionary:
	return {"n": 0, "nearest": INF, "standing": {}, "aligned": false}

static func add_to_group(group: Dictionary, dist: float, standing: String, aligned: bool) -> void:
	group["n"] = int(group["n"]) + 1
	if dist < float(group["nearest"]):
		group["nearest"] = dist
	if standing != "":
		var counts: Dictionary = group["standing"]
		counts[standing] = int(counts.get(standing, 0)) + 1
	if aligned:
		group["aligned"] = true


## The list: one row per government the player knows of, nearest first.
##
##   known     Game._faction_known: id → {since, aligned}
##   factions  Game._factions: id → the polity dict
##   groups    id → its detected systems, gathered with new_group() / add_to_group()
##
## Kept apart from detail() because the list covers every detected system — thousands, late in a
## run — and needs only a count, a distance and a standing from each, while the full intel is for
## the one government being read.  Building it all for every government cost a tenth of a second.
##
## A government is listed if it is known — once seen, it stays listed after its systems are gone,
## because a government we destroyed is still one we knew — or if any system of it is detected
## now.  Its systems are only the detected ones: how much more it holds is not something the
## instruments know.
static func summaries(known: Dictionary, factions: Dictionary, groups: Dictionary) -> Array:
	var ids: Dictionary = {}
	for pid: String in known:
		if factions.has(pid):
			ids[pid] = true
	for pid: String in groups:
		if factions.has(pid):
			ids[pid] = true
	var out: Array = []
	for pid: String in ids:
		var f: Dictionary = factions[pid]
		var gr: Dictionary = groups.get(pid, new_group())
		var aligned: bool = bool(gr["aligned"]) or bool((known.get(pid, {}) as Dictionary).get("aligned", false))
		out.append({
			"id": pid,
			"name": str(f.get("name", "?")),
			"race": str(f.get("race_name", "?")),
			"race_id": str(f.get("race_id", "")),
			# Its two traits, once contact has told them: what it is, and how it regards us.
			"temperament": str(f.get("alignment", "unknown")) if aligned else "unknown",
			"attitude": Polities.attitude_of(f) if aligned else "unknown",
			"n": int(gr["n"]),
			"nearest": float(gr["nearest"]),
			"standing": gr["standing"],
		})
	# Nearest first, then by name — sorted on keys, natively, rather than through a script
	# comparator, which was five times the cost at a thousand governments.
	var keyed: Array = []
	for i in range(out.size()):
		keyed.append([float(out[i]["nearest"]), str(out[i]["name"]), i])
	keyed.sort()
	var sorted: Array = []
	for k: Array in keyed:
		sorted.append(out[int(k[2])])
	return sorted


## Everything known of one government, for the page's detail view.
##
##   intel     Game's intel on just this government's detected systems (Game._alien_intel_for)
##   logs      Game._faction_log: id → [{year, text}], oldest first
##   grudges   Game._grudges: star → strikes owed in reply
##   inbound   Game.incoming_attacks: [{source, target, kind, start_year, end_year}]
##
## `known`, `factions` and `star_polity` are Game's, as for summaries().
static func detail(pid: String, known: Dictionary, factions: Dictionary, star_polity: Dictionary,
		intel: Dictionary, logs: Dictionary, grudges: Dictionary, inbound: Array) -> Dictionary:
	if not factions.has(pid):
		return {}
	var f: Dictionary = factions[pid]
	var rows: Array = []
	for star: String in intel:
		var d: Dictionary = intel[star]
		var row: Dictionary = readout(d)
		row["star"] = star
		row["dist"] = float(d.get("dist", 0.0))
		row["standing"] = str(d.get("diplo", ""))
		row["probed"] = bool(d.get("probed", false))
		# What a telescope sees left the system this long ago; a probe's report is current.
		row["observed_ago"] = 0.0 if bool(row["probed"]) else float(row["dist"])
		row["aligned"] = str(d.get("attitude", "unknown")) != "unknown"
		row["punish"] = int(d.get("punish", -1))
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"]))
	var rec: Dictionary = known.get(pid, {})
	var aligned: bool = bool(rec.get("aligned", false))
	var standing: Dictionary = {}
	for row: Dictionary in rows:
		aligned = aligned or bool(row["aligned"])
		var s: String = str(row["standing"])
		if s != "":
			standing[s] = int(standing.get(s, 0)) + 1
	# Systems of it the alliance is pursuing, and the strikes sent so far (Game._punish_owed).
	var punish_n: int = 0
	var punish_strikes: int = 0
	for row: Dictionary in rows:
		if int(row["punish"]) >= 0:
			punish_n += 1
			punish_strikes += int(row["punish"])
	var owed: int = 0
	for star: String in grudges:
		if str(star_polity.get(star, "")) == pid:
			owed += int(grudges[star])
	var n_inbound: int = 0
	var next_arrival: float = -1.0
	for a: Dictionary in inbound:
		if str(star_polity.get(str(a.get("source", "")), "")) != pid:
			continue
		n_inbound += 1
		var due: float = float(a.get("end_year", 0.0))
		if next_arrival < 0.0 or due < next_arrival:
			next_arrival = due
	var entries: Array = (logs.get(pid, []) as Array).duplicate()
	entries.reverse()
	return {
		"id": pid,
		"name": str(f.get("name", "?")),
		"race": str(f.get("race_name", "?")),
		"race_id": str(f.get("race_id", "")),
		"temperament": str(f.get("alignment", "unknown")) if aligned else "unknown",
		"attitude": Polities.attitude_of(f) if aligned else "unknown",
		"since": float(rec.get("since", -1.0)),
		"parent": str(f.get("parent_name", "")),
		"founded": float(f.get("founded", -1.0)),
		"breakaway": bool(f.get("splinter", false)),
		# Installed by our attack fleet in place of `parent` (Polities.client_of).
		"client": bool(f.get("client", false)),
		"systems": rows,
		"n": rows.size(),
		"standing": standing,
		"owed": owed,
		"punish_n": punish_n,
		"punish_strikes": punish_strikes,
		"inbound": n_inbound,
		"next_arrival": next_arrival,
		"log": entries,
	}


## How a government is coloured, the way the star map colours its systems: standing first,
## because it is known at any distance, then its attitude to us if confirmed.  "gone" for one with
## no system the player can see, "hostile" for one at war with us, "allied" for one with an
## alliance — the one state that is a standing rather than an attitude (Game._displayed_factions).
## A trading partner shows its attitude, which its reply revealed; one from before replies did is
## assumed friendly.  Its temperament does not colour it.
static func shown_alignment(n_systems: int, standing: Dictionary, attitude: String) -> String:
	if n_systems <= 0:
		return "gone"
	if int(standing.get("war", 0)) > 0:
		return "hostile"
	if int(standing.get("allied", 0)) > 0:
		return "allied"
	if int(standing.get("trading", 0)) > 0 and attitude == "unknown":
		return "friendly"
	return attitude


## A government's standing in one line: the most consequential first, with how many of its
## systems stand that way when they do not all agree.
static func standing_summary(standing: Dictionary, n_systems: int) -> String:
	var parts: Array = []
	for s: String in STANDINGS:
		var n: int = int(standing.get(s, 0))
		if n <= 0:
			continue
		parts.append(standing_label(s) if n == n_systems else "%s (%d of %d systems)" % [
			standing_label(s), n, n_systems])
	return ", ".join(parts) if not parts.is_empty() else standing_label("")
