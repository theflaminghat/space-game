class_name AllegianceData

## Whether a colony is still yours, and when you find out that it is not.
##
## ── Why distance is the whole mechanic ──
##
## A colony four hundred light-years out cannot be governed. Not because it is ungovernable in
## principle, but because every instruction you send describes a situation four hundred years
## stale, and every answer you get back is four hundred years old when it arrives. An exchange
## is eight hundred years. Nobody administers anything on those terms; what a distant colony has
## instead of a government is a memory of one.
##
## So loyalty drifts at a rate PROPORTIONAL TO DISTANCE, and GOVERNABLE_LY_YEARS sets the scale:
## a colony stays yours for roughly `GOVERNABLE_LY_YEARS / dist_ly` years without attention.
##
##   10 ly    ~200 000 years    effectively permanent
##   100 ly    ~20 000 years    a long imperial span
##   500 ly     ~4 000 years    needs looking after
##   1 000 ly   ~2 000 years    barely held at all
##
## ── What does not enter into it ──
##
## Who the colonists are.  A colony whose people have been spliced into something Earth is not
## drifts no faster than one of unedited stock: what loosens the tie is the four hundred years each
## way, and a sequence in the genome does not lengthen them.
##
## ── What the player can do about it ──
##
## Send things. A consignment arriving is the one unambiguous signal that the far end still
## matters to somebody, and it restores CONSIGNMENT_GAIN of loyalty — which is what gives the
## colony economy a reason to exist beyond the materials it moves. A civilisation that trades
## with its own frontier keeps it; one that founds colonies and forgets them does not.
##
## Nothing here is a hard timer. A colony you supply never falls, and one you ignore always
## does, and the distance decides how much attention "not ignored" means.
##
## ── When it goes ──
##
## It becomes a state of its own (Game._secede_colony), and it parts friendly: it wanted to govern
## itself, not to fight anybody. Losing it costs the colony and what it held. The goodwill fades
## on the clock the loyalty did (goodwill_years), and to neutral, never further: a state that
## forgets it was ours has no quarrel with us for it. Anything worse is what passes between us.

## Years × light-years of administrative reach. Divided by a colony's distance, this is roughly
## how long it stays loyal with nothing sent to it.
const GOVERNABLE_LY_YEARS: float = 2.0e6

## Loyalty restored by one consignment arriving.
const CONSIGNMENT_GAIN: float = 0.20

## Below this a colony is restless: the readout says so, and it is the last warning before the
## declaration. Above it, nothing is visibly wrong.
const RESTLESS_AT: float = 0.5

## At or below this a colony declares for itself.
const SECESSION_AT: float = 0.0

## What a freshly settled colony starts as.
const FOUNDED_AT: float = 1.0

## How long a colony that declared for itself `dist_ly` away goes on counting itself our friend.
## As long as its loyalty lasted with nothing sent: the distance that let it drift away is the
## distance its memory of us has to cross, so a far colony that broke away fast forgets fast.
## Floored at a light-year, as the drift itself is, so Sol's neighbours do not remember for ever.
static func goodwill_years(dist_ly: float) -> float:
	return GOVERNABLE_LY_YEARS / maxf(dist_ly, 1.0)

## The race name a human splinter state is generated against — see Polities.splinter_of, whose
## name forms are filled with it ("Free Worlds of Humanity", "Second Humanity Compact").
const HUMAN_RACE: String = "Humanity"


## Loyalty lost per year by a colony `dist_ly` away.
static func drift_per_year(dist_ly: float) -> float:
	if dist_ly <= 0.0:
		return 0.0               # an in-system world is not administered by radio
	return dist_ly / GOVERNABLE_LY_YEARS


## Loyalty after `years` of no contact.
static func drifted(loyalty: float, dist_ly: float, years: float) -> float:
	if years <= 0.0:
		return clampf(loyalty, 0.0, 1.0)
	return clampf(loyalty - drift_per_year(dist_ly) * years, 0.0, 1.0)


## Loyalty after a consignment lands.
static func supplied(loyalty: float) -> float:
	return clampf(loyalty + CONSIGNMENT_GAIN, 0.0, 1.0)


static func is_restless(loyalty: float) -> bool:
	return loyalty <= RESTLESS_AT and loyalty > SECESSION_AT


static func has_seceded(loyalty: float) -> bool:
	return loyalty <= SECESSION_AT


## One line for the readout: what the last report said, and how old it is.
static func describe(loyalty: float, report_age: float) -> String:
	var mood: String = "loyal"
	if loyalty <= SECESSION_AT:
		mood = "in open secession"
	elif loyalty <= RESTLESS_AT:
		mood = "restless"
	elif loyalty < 0.85:
		mood = "drifting"
	return "%s (%d%%)" % [mood, int(round(clampf(loyalty, 0.0, 1.0) * 100.0))] \
		if report_age <= 0.0 else "%s (%d%%) as of %d yr ago" % [
			mood, int(round(clampf(loyalty, 0.0, 1.0) * 100.0)), int(round(report_age))]
