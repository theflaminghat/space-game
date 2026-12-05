extends Node

## The noise the menus make.
##
## ── What is actually in the file ──
##
## `models/freesound_community-menu-select-sound-100466.mp3` is one take of somebody using a
## menu: a blip at 0.045 s, nearly a second of silence, five more blips between 0.907 and
## 1.549 s, and a different, lower one at 1.624 s. That is six hits and one, not seven sounds —
## the six are the same 523 Hz waveform, correlating at 0.99 to 1.00 against the first once the
## lag between them is taken out, and the last is an octave below them at 262 Hz and correlates
## at 0.07. The right channel carries the same seven a shade quieter, with nothing hidden in it.
## `tools/cut_ui_sounds.py` is what measured that, and what cut, cleaned and varied the files
## below; running it prints the table again and writes the same bytes.
##
## So there are two sounds in there, and they are the two this game uses — four ways each:
##
##   sounds/ui_move_1..4.wav    523 Hz — the one the take repeats, a menu being scrolled; four
##                              of its repeats, each also given a small treatment
##   sounds/ui_select_1..4.wav  262 Hz — the one it lands on at the end, the thing chosen; its
##                              one hit, four ways
##
## The treatments are as it is, a tighter decay, a softer attack with a longer decay, and a faint
## second harmonic: the same blip on a different day, not a different blip. The tool's docstring
## has the measurements, and what cleaning them took — the mp3 pre-echo in front of the attack
## that made the old click 16 ms late, and tails that were cut while still ringing.
##
## ── Varied, so it does not wear, and in tune, so it makes music ──
##
## A sound heard identically a thousand times is the one that wears first, and MOVE fires on
## nearly everything. So every play takes one of its sound's four variants, never the same one
## twice running, a decibel or so off level (VOLUME_SPREAD_DB) — and its pitch from UIHarmony,
## which turns one press after another into a chord progression: I - vi - IV - V in just-tuned C
## major, MOVE arpeggiating, SELECT landing on the root, BACK on the root below it. When a note
## steps off the chord, the next sound resolves it by step; if nothing is pressed in
## RESOLVE_AFTER_SEC, the resolution is played anyway (_on_resolve_due), so no dissonance is
## ever left hanging. ui_harmony.gd has the rules.
##
## Each note gets a player of its own from a small pool. One player per role could not do it: a
## player's pitch_scale applies to every voice it is still sounding, so the next note would bend
## the tail of the last one to its own pitch.
##
## ── Which control gets which ──
##
## Three roles out of those two sounds. BACK is SELECT's sound in a lower register, because a
## click that closes something should fall away rather than land:
##
##   MOVE    going somewhere — a sidebar page, a tab, a speed, a row, a picker. The default.
##   SELECT  doing something — building, launching, researching, trading, saving, confirming.
##   BACK    leaving — cancel, close, back, resume, dismiss.
##
## A control says which it is with `mark()`, and anything unmarked moves. The mark is looked up
## the ancestor chain, so marking a panel marks everything inside it and a button's own mark
## wins over the panel's.
##
## ── How a control gets connected ──
##
## Through `SceneTree.node_added`, once, rather than at the seventy-odd places a button is
## built. Half the buttons in this game are made in a rebuild — every recipe row, research node,
## cargo line and star-map entry is thrown away and made again whenever its panel refreshes — so
## a list of call sites would have been a list to keep up to date for ever. A control that
## enters the tree is wired; one that leaves and comes back is not wired twice.
##
## Nothing is connected to `mouse_entered` or `focus_entered`, and nothing should be: a menu
## that sounds when the pointer crosses it is a menu that sounds continuously.

## Going somewhere.
const MOVE: String = "move"
## Doing something.
const SELECT: String = "select"
## Leaving.
const BACK: String = "back"

## Where a control records its role, read up the ancestor chain by `role_of()`.
const META_ROLE: String = "ui_sound"
## Set on a control once it is connected, so a panel that is re-parented — which the planet
## tabs are, at startup — does not end up playing twice per press.
const META_WIRED: String = "ui_sound_wired"

## The four variants of each sound.  See tools/cut_ui_sounds.py.
const MOVE_VARIANTS: Array = [
	preload("res://sounds/ui_move_1.wav"), preload("res://sounds/ui_move_2.wav"),
	preload("res://sounds/ui_move_3.wav"), preload("res://sounds/ui_move_4.wav"),
]
const SELECT_VARIANTS: Array = [
	preload("res://sounds/ui_select_1.wav"), preload("res://sounds/ui_select_2.wav"),
	preload("res://sounds/ui_select_3.wav"), preload("res://sounds/ui_select_4.wav"),
]

## role -> [variants, volume in dB].
##
## MOVE sits lowest because it fires on nearly everything: it is the sound of using the game at
## all, and the one that would wear first. BACK is the SELECT variants in a lower register
## (UIHarmony.REGISTERS), which is the whole of the difference between the two — there is no
## third sound, because there was no third sound in the file to cut one from.
const VOICES: Dictionary = {
	MOVE:   [MOVE_VARIANTS,   -14.0],
	SELECT: [SELECT_VARIANTS, -10.0],
	BACK:   [SELECT_VARIANTS, -12.0],
}

## How far a play strays from its role's level, in dB either way.
const VOLUME_SPREAD_DB: float = 1.0
## Notes that can sound at once: a quick run of presses rings on rather than each cutting the
## last off at its attack.
const POOL_SIZE: int = 6
## How long a dissonance may hang before its resolution is played without a press.
const RESOLVE_AFTER_SEC: float = 0.45
## How much quieter that unprompted resolution is: it finishes a phrase, it is not an event.
const RESOLVE_QUIETER_DB: float = 4.0

## The players notes are given out from, in turn.
var _pool: Array[AudioStreamPlayer] = []
var _next_voice: int = 0
## Variants list -> the index played last, so no variant plays twice running.
var _last_variant: Dictionary = {}
## The harmony every note is pitched by.
var harmony := UIHarmony.new()
var _resolve_timer: Timer = null

## role -> how many times it has played.  For the tests: there is no way to ask the audio server
## what it heard, and in a headless run there is no audio server to ask.  A resolution played
## without a press is not a play of anything; it is counted apart, in auto_resolutions.
var plays: Dictionary = {}
var auto_resolutions: int = 0
## The last note played, as UIHarmony.next() gave it.
var last_note: Dictionary = {}


func _ready() -> void:
	# The pause menu is a menu too, and the game is paused behind it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "ui_voice_%d" % i
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_pool.append(p)
	for role: String in VOICES:
		plays[role] = 0
	_resolve_timer = Timer.new()
	_resolve_timer.one_shot = true
	_resolve_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_resolve_timer.timeout.connect(_on_resolve_due)
	add_child(_resolve_timer)
	get_tree().node_added.connect(_wire)


## Say what a control sounds like.  Takes a button or any ancestor of one: marking a panel marks
## every control in it, and a control's own mark wins over the panel's.
func mark(control: Node, role: String) -> void:
	if control != null:
		control.set_meta(META_ROLE, role)


## The role a control plays, nearest mark first, MOVE if nothing in its line says otherwise.
func role_of(control: Node) -> String:
	var n: Node = control
	while n != null:
		if n.has_meta(META_ROLE):
			return str(n.get_meta(META_ROLE))
		n = n.get_parent()
	return MOVE


## Play a role outright, for an action that is not a button press.
func play(role: String) -> void:
	if not VOICES.has(role):
		return
	plays[role] = int(plays.get(role, 0)) + 1
	_sound(role, harmony.next(role, _now()), 0.0)


## Sound one note: a variant of the role's sound, at the harmony's pitch, on the next free voice.
func _sound(role: String, note: Dictionary, quieter_db: float) -> void:
	last_note = note
	var variants: Array = VOICES[role][0]
	var last: int = int(_last_variant.get(variants, -1))
	var pick: int = randi() % variants.size()
	if variants.size() > 1 and pick == last:
		pick = (pick + 1 + randi() % (variants.size() - 1)) % variants.size()
	_last_variant[variants] = pick
	var p: AudioStreamPlayer = _pool[_next_voice]
	_next_voice = (_next_voice + 1) % _pool.size()
	p.stream = variants[pick]
	p.pitch_scale = float(note["ratio"])
	p.volume_db = float(VOICES[role][1]) - quieter_db + randf_range(-VOLUME_SPREAD_DB, VOLUME_SPREAD_DB)
	p.play()
	# A dissonance starts the clock on its resolution; anything resolving it stops it.
	if bool(note.get("dissonant", false)):
		_resolve_timer.start(RESOLVE_AFTER_SEC)
	elif harmony.pending() < 0:
		_resolve_timer.stop()


## Nothing was pressed after a dissonance: resolve it anyway, a little quieter.
func _on_resolve_due() -> void:
	var note: Dictionary = harmony.resolve(_now())
	if note.is_empty():
		return
	auto_resolutions += 1
	_sound(MOVE, note, RESOLVE_QUIETER_DB)


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## Connect anything that can be pressed, as it enters the tree.
##
## Five kinds, because five kinds of control in this game answer a click: buttons, the tab strip
## of a TabContainer, the popup a dropdown opens, a list's rows, and a slider let go of.  A
## slider sounds once, when the drag ends having moved it, and never per step — a sound per step
## of a drag is a machine gun.
func _wire(n: Node) -> void:
	if n.has_meta(META_WIRED):
		return
	if n is BaseButton:
		n.set_meta(META_WIRED, true)
		(n as BaseButton).pressed.connect(_on_pressed.bind(n))
	elif n is TabBar:
		# `tab_clicked`, not `tab_changed`: the game sets the current tab itself when it opens a
		# panel on the player's behalf, and that is not a click.
		n.set_meta(META_WIRED, true)
		(n as TabBar).tab_clicked.connect(func(_i: int) -> void: play(role_of(n)))
	elif n is PopupMenu:
		# Picking out of a dropdown settles something — a fuel, a recipe, a target — so it reads
		# as a choice rather than as navigation, whatever the button that opened it was.
		n.set_meta(META_WIRED, true)
		(n as PopupMenu).index_pressed.connect(func(_i: int) -> void: play(SELECT))
	elif n is ItemList:
		# A row picked out of a list — a government, a save — is moving through it, the same as a
		# tab.  Not set programmatically: ItemList.select() does not emit this.
		n.set_meta(META_WIRED, true)
		(n as ItemList).item_selected.connect(func(_i: int) -> void: play(role_of(n)))
	elif n is Slider:
		n.set_meta(META_WIRED, true)
		(n as Slider).drag_ended.connect(func(moved: bool) -> void:
			if moved:
				play(role_of(n)))


func _on_pressed(control: Node) -> void:
	play(role_of(control))
