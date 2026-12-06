extends Node

## The noise the menus make: one short note per press, and the same note for the same kind of
## control every time.
##
## ── What is actually in the file ──
##
## `models/freesound_community-menu-select-sound-100466.mp3` is one take of somebody using a
## menu: a blip at 0.045 s, nearly a second of silence, five more blips between 0.907 and
## 1.549 s, and a different, lower one at 1.624 s. That is six hits and one, not seven sounds —
## the six are the same 523 Hz waveform, correlating at 0.99 to 1.00 against the first once the
## lag between them is taken out, and the last is an octave below them at 262 Hz and correlates
## at 0.07. `tools/cut_ui_sounds.py` is what measured that, and what cut and cleaned the eight
## files below out of it; running it prints the table again and writes the same bytes.
##
##   sounds/ui_move_1..4.wav    523 Hz, C5 — the blip the take repeats
##   sounds/ui_select_1..4.wav  262 Hz, C4 — the one it lands on at the end
##
## Each in four treatments: as it is, a tighter decay, a softer attack with a longer decay, and a
## faint second harmonic. Every one is a single blip — one attack, one decay to silence.
##
## ── One kind of control, one sound ──
##
## Every kind of control has a sound of its own, fixed: one of those eight, at one pitch, at one
## level (SOUNDS). Nothing about a press is left to chance — no variant drawn at random, no pitch
## or level wobble, nothing played afterwards on its own — so a tab sounds like a tab every time
## and like nothing else, and the ear learns what it pressed. Each kind has a player of its own,
## set up once in _ready and never touched again.
##
##   TOGGLE  C6  a check box, a switch, a button that stays down
##   TAB     G5  a tab; one of a row of buttons only one of which is down (the speeds)
##   ROW     E5  a row of a list or a tree, a fold, a link, a timeline card, a star or a world
##   MOVE    C5  going somewhere — a sidebar page, a research node, a dropdown opening
##   ADJUST  G4  a slider let go of, a spin box's arrow
##   PICK    E4  an entry chosen out of a dropdown
##   SELECT  C4  doing something — building, launching, researching, trading, saving
##   BACK    G3  leaving — cancel, close, back, a click outside a dialog
##   DENIED  G3  a press on a button that is switched off: shorter and quieter, nothing happened
##
## Lighter things sit higher and weightier ones lower, so the run from TOGGLE down to BACK is
## also a run from "looked" to "done".
##
## ── And they are all one chord ──
##
## Every note in that table is a C, an E or a G: the C major triad, tuned just (4:5:6) because
## these blips are near-pure tones, and between pure tones an equal-tempered third beats where a
## just one is still. Any two of them make a third, a fourth, a fifth, a sixth or an octave, so
## every run of presses, in any order, quick enough to overlap or not, is a sequence of tones of
## one chord. There is no pair of them that is dissonant, and so never a dissonance to resolve.
##
## ── One press, one note ──
##
## A press can reach more than one signal: a tree heading that is clicked is both selected and
## folded, a button's own handler may play something. So at most one note sounds in a frame —
## the first (play()) — and a click is one pulse whatever it touched on the way.
##
## ── Which control gets which ──
##
## Mostly the control's class says (kind_of()). What it cannot say is whether a plain button goes
## somewhere, does something or leaves, so a button says SELECT or BACK with `mark()`, and an
## unmarked one moves. A mark is looked up the ancestor chain, so marking a panel marks the
## plain buttons inside it, and a control's own mark wins over everything.
##
## ── How a control gets connected ──
##
## Through `SceneTree.node_added`, once, rather than at the seventy-odd places a control is
## built. Half the buttons in this game are made in a rebuild — every recipe row, research node,
## cargo line and star-map entry is thrown away and made again whenever its panel refreshes — so
## a list of call sites would have been a list to keep up to date for ever. A control that
## enters the tree is wired; one that leaves and comes back is not wired twice. The few things
## that are clicked without being controls — a timeline card, a star, a world, a dim backdrop —
## call play() themselves.
##
## Nothing is connected to `mouse_entered` or `focus_entered`, and nothing should be: a menu
## that sounds when the pointer crosses it is a menu that sounds continuously.

## Going somewhere.  The default.
const MOVE: String = "move"
## Doing something.
const SELECT: String = "select"
## Leaving.
const BACK: String = "back"
## A tab, or one of a group of buttons only one of which is down.
const TAB: String = "tab"
## A check box, a switch, a button that stays down on its own.
const TOGGLE: String = "toggle"
## A row of a list or tree, a link, a card, something on a map.
const ROW: String = "row"
## An entry chosen out of a dropdown.
const PICK: String = "pick"
## A slider let go of, a spin box's arrow.
const ADJUST: String = "adjust"
## A press on a button that is switched off.
const DENIED: String = "denied"

## Where a control records its kind, read by `kind_of()`.
const META_ROLE: String = "ui_sound"
## Set on a control once it is connected, so a panel that is re-parented — which the planet
## tabs are, at startup — does not end up playing twice per press.
const META_WIRED: String = "ui_sound_wired"
## The frame a tree last took a click or a key in: a fold is the player's only if it came with one.
const META_PRESS_FRAME: String = "ui_sound_press_frame"

## kind -> [sample, pitch as a ratio to the sample, volume in dB].
##
## The move samples are C5 and the select ones C4, so a ratio of 1.25 is an E and 1.5 a G. Levels
## step down from SELECT, the thing that matters most, to the light and frequent and the high —
## TOGGLE is a tick. DENIED is BACK's note on the tighter sample, 5 dB down: the same direction,
## less of it.
const SOUNDS: Dictionary = {
	TOGGLE: [preload("res://sounds/ui_move_2.wav"),   2.0,  -17.0],   # C6
	TAB:    [preload("res://sounds/ui_move_3.wav"),   1.5,  -16.0],   # G5
	ROW:    [preload("res://sounds/ui_move_4.wav"),   1.25, -15.0],   # E5
	MOVE:   [preload("res://sounds/ui_move_1.wav"),   1.0,  -14.0],   # C5
	ADJUST: [preload("res://sounds/ui_select_3.wav"), 1.5,  -13.0],   # G4
	PICK:   [preload("res://sounds/ui_select_4.wav"), 1.25, -11.0],   # E4
	SELECT: [preload("res://sounds/ui_select_1.wav"), 1.0,  -10.0],   # C4
	BACK:   [preload("res://sounds/ui_select_1.wav"), 0.75, -12.0],   # G3
	DENIED: [preload("res://sounds/ui_select_2.wav"), 0.75, -17.0],   # G3
}

## Notes of one kind that can ring at once, so a quick run of presses rings on rather than each
## cutting the last off at its attack.
const POLYPHONY: int = 4

## kind -> its player.
var _players: Dictionary = {}
## The frame the last note was played in.
var _last_frame: int = -1

## kind -> how many times it has sounded.  For the tests: there is no way to ask the audio server
## what it heard, and in a headless run there is no audio server to ask.
var plays: Dictionary = {}
## The kind that sounded last.
var last: String = ""


func _ready() -> void:
	# The pause menu is a menu too, and the game is paused behind it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for kind: String in SOUNDS:
		var spec: Array = SOUNDS[kind]
		var p := AudioStreamPlayer.new()
		p.name = "ui_" + kind
		p.stream = spec[0]
		p.pitch_scale = float(spec[1])
		p.volume_db = float(spec[2])
		p.max_polyphony = POLYPHONY
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players[kind] = p
		plays[kind] = 0
	get_tree().node_added.connect(_wire)


## Say what a control sounds like.  Takes a control or any ancestor of one: marking a panel marks
## the plain buttons in it, and a control's own mark wins over everything.
func mark(control: Node, kind: String) -> void:
	if control != null:
		control.set_meta(META_ROLE, kind)


## For a control that makes its own sounds, so the wiring does not give it a second: call before
## it enters the tree.
func own_sound(control: Node) -> void:
	if control != null:
		control.set_meta(META_WIRED, true)


## The kind of sound a control makes.
func kind_of(control: Node) -> String:
	if control.has_meta(META_ROLE):
		return str(control.get_meta(META_ROLE))
	# A dropdown's button is in toggle mode, to stay down while its menu is open; it goes
	# somewhere, and falls through to the plain button's rule.
	if not (control is OptionButton or control is MenuButton or control is ColorPickerButton):
		if control is CheckBox or control is CheckButton:
			return TOGGLE
		if control is BaseButton and (control as BaseButton).toggle_mode:
			return TAB if (control as BaseButton).button_group != null else TOGGLE
		if control is TabBar:
			return TAB
		if control is PopupMenu:
			return PICK
		if control is ItemList or control is Tree or control is RichTextLabel:
			return ROW
		if control is Slider or control is SpinBox:
			return ADJUST
		if control is AcceptDialog:
			return BACK
	var n: Node = control.get_parent()
	while n != null:
		if n.has_meta(META_ROLE):
			return str(n.get_meta(META_ROLE))
		n = n.get_parent()
	return MOVE


## Sound a kind, for something that is clicked without being a control the wiring knows.  At most
## one note a frame: a second call in the same one is the same click arriving by another signal.
func play(kind: String) -> void:
	if not _players.has(kind):
		return
	var frame: int = Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	plays[kind] = int(plays[kind]) + 1
	last = kind
	(_players[kind] as AudioStreamPlayer).play()


## Connect anything that can be pressed, as it enters the tree.
##
## Buttons, the tab strip of a TabContainer, the popup a dropdown opens, a list's rows, a tree's
## rows and folds, a slider let go of, a spin box's arrows, a link in rich text, and a dialog's
## title-bar close.  A slider sounds once, when the drag ends having moved it, and never per step
## — a sound per step of a drag is a machine gun.  Rows and tabs sound on the click, not on the
## selection changing: the game changes selections itself, and those are not clicks.
func _wire(n: Node) -> void:
	if n.has_meta(META_WIRED):
		return
	if n is BaseButton:
		n.set_meta(META_WIRED, true)
		(n as BaseButton).pressed.connect(_on_pressed.bind(n))
		# A switched-off button has no `pressed`, but it still hears the click.
		(n as BaseButton).gui_input.connect(_on_button_input.bind(n))
	elif n is TabBar:
		n.set_meta(META_WIRED, true)
		(n as TabBar).tab_clicked.connect(func(_i: int) -> void: play(kind_of(n)))
	elif n is PopupMenu:
		n.set_meta(META_WIRED, true)
		(n as PopupMenu).index_pressed.connect(func(_i: int) -> void: play(kind_of(n)))
	elif n is ItemList:
		n.set_meta(META_WIRED, true)
		(n as ItemList).item_clicked.connect(func(_i: int, _at: Vector2, button: int) -> void:
			if button == MOUSE_BUTTON_LEFT:
				play(kind_of(n)))
	elif n is Tree:
		n.set_meta(META_WIRED, true)
		var t := n as Tree
		t.item_mouse_selected.connect(func(_at: Vector2, button: int) -> void:
			if button == MOUSE_BUTTON_LEFT:
				play(kind_of(t)))
		t.button_clicked.connect(func(_it: TreeItem, _c: int, _id: int, button: int) -> void:
			if button == MOUSE_BUTTON_LEFT:
				play(kind_of(t)))
		# The fold arrow reports only a fold, and so does building the tree: a fold is the
		# player's when the tree took a click or a key (the arrow keys fold) in the same frame.
		# `gui_input` is emitted before the tree handles the event, so the mark is there by the
		# time the fold is.
		t.gui_input.connect(func(e: InputEvent) -> void:
			if (e is InputEventMouseButton or e is InputEventKey) and e.is_pressed():
				t.set_meta(META_PRESS_FRAME, Engine.get_process_frames()))
		t.item_collapsed.connect(func(_it: TreeItem) -> void:
			if int(t.get_meta(META_PRESS_FRAME, -1)) == Engine.get_process_frames():
				play(kind_of(t)))
	elif n is Slider:
		n.set_meta(META_WIRED, true)
		(n as Slider).drag_ended.connect(func(moved: bool) -> void:
			if moved:
				play(kind_of(n)))
	elif n is SpinBox:
		# The arrows are the spin box's own; a press on its text goes to the LineEdit inside.
		n.set_meta(META_WIRED, true)
		(n as SpinBox).gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
					and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
					and (n as SpinBox).editable:
				play(kind_of(n)))
	elif n is RichTextLabel:
		n.set_meta(META_WIRED, true)
		(n as RichTextLabel).meta_clicked.connect(func(_m: Variant) -> void: play(kind_of(n)))
	elif n is AcceptDialog:
		# The title bar's X.  Its OK and Cancel are buttons, wired as buttons.
		n.set_meta(META_WIRED, true)
		(n as AcceptDialog).close_requested.connect(func() -> void: play(kind_of(n)))


func _on_pressed(control: Node) -> void:
	play(kind_of(control))


func _on_button_input(e: InputEvent, b: BaseButton) -> void:
	if b.disabled and e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
			and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		play(DENIED)
