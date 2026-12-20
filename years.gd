class_name Years
extends RefCounted

## The calendar year, past the point an int can count it.
##
## Game.year is an int, as it always was, until it reaches FLOAT_AT, and a float from there.  An
## int64 tops out at 9.2e18 years, and the deep-time achievements ask for the degenerate era
## (1e20) and the heat death (1e100).  Below the threshold nothing changes — not a save, not a
## roll, not an announcement key — because every helper here hands an int straight back.  Above
## it a double holds the year to sixteen digits: at 1e20 that is the nearest 16 000 years, which
## is finer than anything that happens there.
##
## The int code the game is full of does not fail on a float past 9.2e18: GDScript converts it to
## -9223372036854775808 without a word, so every roll salted with the year rolled the same and
## every dated key was the same key.  So past the threshold a year does not go into an int
## unconverted — these are the conversions.

## Where the year becomes a float.  Well short of an int64's 9.2e18, so the int sums the game does
## on the year (a schedule a few decades on, a frame's span added) cannot overflow before it.
const FLOAT_AT: float = 1.0e18
## The same as an int, for comparing ints as ints: a double cannot tell 1e18 - 5 from 1e18.
const _FLOAT_AT_INT: int = 1_000_000_000_000_000_000

## Past this a float no longer fits an int at all.
const _INT_REACH: float = 9.0e18


## `y` advanced by `n` years: an int while the sum stays under FLOAT_AT, a float from there.
static func add(y: Variant, n: Variant) -> Variant:
	if y is int and n is int and absi(y) < _FLOAT_AT_INT and absi(n) < _FLOAT_AT_INT:
		var s: int = y + n               # both under 1e18, so the sum is under 2e18: no overflow
		return s if absi(s) < _FLOAT_AT_INT else float(s)
	return float(y) + float(n)


## A year read off a save or worked out as a float, held the way Game holds the year: an int below
## the threshold (exactly, where it is a whole number) and a float above it.
static func held(y: Variant) -> Variant:
	if y is int:
		return y if absi(y) < _FLOAT_AT_INT else float(y)
	var f: float = float(y)
	if absf(f) < FLOAT_AT:
		return int(f)
	return f


## The year as an int to salt a roll with.  The year itself while an int can hold it, so the rolls
## of every run below the threshold are the rolls they were; past that a hash of the float, so
## each year still rolls its own.
static func salt(y: Variant) -> int:
	if y is int:
		return y
	var f: float = float(y)
	if absf(f) < _INT_REACH:
		return int(f)
	return hash(f)


## A stand-in year for the calendar: the year itself while it is an int, and past that one with
## the same remainder by 400, which is all the leap rule reads.  The days of a year at 1e20 are
## finer than the year can be told apart, so nothing needs more than which kind of year it is.
static func cal(y: Variant) -> int:
	if y is int:
		return y
	return 2000 + int(fmod(absf(float(y)), 400.0))


## The year as an int where an int is wanted and the value can be no more than a label or a
## comparison: exact while it fits, and pinned to the int range past it rather than wrapping to
## the most negative number an int has.
static func clamp_int(y: Variant) -> int:
	if y is int:
		return y
	return int(clampf(float(y), -_INT_REACH, _INT_REACH))


## Every digit of the year, as "%d" printed it while it was an int — for a name, not a label.
static func digits(y: Variant) -> String:
	return str(y) if y is int else "%.0f" % float(y)
