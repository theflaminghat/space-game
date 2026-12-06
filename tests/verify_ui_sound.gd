extends SceneTree

## Every control makes a sound, one pulse per press, the same one for the same kind of control
## every time, and all of them are notes of one chord.
##
## ── What was wrong ──
##
## A press could sound twice: a note stepped off the chord was followed 0.45 s later by its
## resolution, played on its own. The same button sounded different from one press to the next —
## a variant drawn at random, a pitch from a chord progression, a level a decibel either way —
## so nothing taught the ear what it had pressed. And a lot that could be clicked was silent: a
## switched-off button, a spin box's arrows, a tree's rows and folds, a link, a timeline card, a
## star, an evolution node, the dim backdrop that closes a dialog.
##
## ── What is asserted ──
##
## ONE PULSE. The eight samples are each one blip: a single attack, the envelope only falling
## after it, decaying to silence. A real click on any kind of control sounds exactly once, and
## nothing sounds after it on its own; two signals from one click are one note.
## THE SAME EVERY TIME. Each kind has one player whose sample, pitch and level are set once and
## never move, however many times it plays; no two kinds sound alike.
## ONE CHORD. Every kind's note — the sample's measured pitch times its ratio — is a C, E or G,
## so any two of them are consonant and no run of presses has a dissonance in it.
## EVERY CONTROL. Clicked for real through the viewport: a button, a marked one, a switched-off
## one, a check box, a toggle, a radio group, a dropdown and its entry, a tab, a list row, a tree
## row and fold, a spin box arrow, a slider, a link, a dialog's close. Then the game's own: every
## button wired, the speeds all one kind, every check box a toggle, every dropdown a move, and
## the things clicked that are not controls at all.
## AND ONLY WHEN SOMETHING IS DONE. Hovering, focusing, a selection or a tab changed in code, a
## tree built, a slider let go where it started, a click on empty sky: all silent.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()


## How many of `sig`'s connections on `n` lead into UISound.
func _links(n: Object, sig: String, us: Node) -> int:
	var k: int = 0
	for c: Dictionary in n.get_signal_connection_list(sig):
		if (c["callable"] as Callable).get_object() == us:
			k += 1
	return k


func _total(us: Node) -> int:
	var t: int = 0
	for k: String in us.plays:
		t += int(us.plays[k])
	return t


## A real click, through the viewport, as the mouse makes one.
func _click(at: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	root.push_input(m, true)
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		e.position = at
		e.global_position = at
		root.push_input(e, true)
	await process_frame
	await process_frame


## Click and check: exactly one sound, of `kind` — or none, when kind is "".
func _expect(us: Node, at: Vector2, kind: String, what: String) -> void:
	var t0: int = _total(us)
	await _click(at)
	var n: int = _total(us) - t0
	if kind == "":
		check(n == 0, "%s is silent: %d sounds" % [what, n])
	else:
		check(n == 1, "%s sounds once: %d sounds" % [what, n])
		check(n == 0 or us.last == kind, "%s sounds as %s: %s" % [what, kind, us.last])


func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var us: Node = root.get_node_or_null("UISound")
	check(us != null, "the UISound autoload is running")
	if us == null:
		print("FAILS: %d" % fails)
		quit()
		return

	# ── Eight samples, each one blip ──
	var samples: Dictionary = {}
	for kind: String in us.SOUNDS:
		var st: AudioStream = us.SOUNDS[kind][0]
		samples[st.resource_path] = st
	check(samples.size() == 8, "the eight cleaned samples are all in use: %d" % samples.size())
	var hz_of: Dictionary = {}
	var hashes: Dictionary = {}
	for path: String in samples:
		var wav := samples[path] as AudioStreamWAV
		check(wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS,
			"%s: plain 16-bit PCM, not the importer's lossy default" % path.get_file())
		if wav == null or wav.format != AudioStreamWAV.FORMAT_16_BITS:
			continue
		hashes[wav.data.hex_encode().hash()] = true
		check(wav.get_length() > 0.05 and wav.get_length() < 0.3,
			"%s: a blip rather than a tune: %.3f s" % [path.get_file(), wav.get_length()])
		var a: Dictionary = _analyse(wav)
		var want: float = 523.0 if path.get_file().begins_with("ui_move") else 262.0
		hz_of[path] = float(a["hz"])
		check(absf(float(a["hz"]) - want) / want < 0.04,
			"%s is the take's %d Hz blip, not a new sound: %.0f Hz" % [path.get_file(), int(want), float(a["hz"])])
		check(float(a["attack_ms"]) < 3.0,
			"%s sounds at once, with no pre-roll ahead of the attack: %.1f ms" % [path.get_file(), float(a["attack_ms"])])
		# 3 ms from the end: inside a fade that began once the decay was 54 dB down.
		check(float(a["tail_db"]) < -68.0,
			"%s decays to silence rather than being cut off ringing: %.0f dB" % [path.get_file(), float(a["tail_db"])])
		check(int(a["pulses"]) == 1 and float(a["rise_after_peak_db"]) < 3.0,
			"%s is one pulse: %d attacks, rising %.1f dB after its peak" % [
				path.get_file(), int(a["pulses"]), float(a["rise_after_peak_db"])])
	check(hashes.size() == samples.size(), "and no two of them are the same file")

	# ── One player a kind, set up once ──
	check(us.process_mode == Node.PROCESS_MODE_ALWAYS, "the sounds play while the game is paused")
	var looks: Dictionary = {}
	for kind: String in us.SOUNDS:
		var spec: Array = us.SOUNDS[kind]
		var p: AudioStreamPlayer = us._players.get(kind)
		check(p != null, "%s has a player" % kind)
		if p == null:
			continue
		check(p.stream == spec[0] and is_equal_approx(p.pitch_scale, float(spec[1]))
				and is_equal_approx(p.volume_db, float(spec[2])),
			"%s's player is its sound: %s at %.3f, %.1f dB" % [kind, p.stream.resource_path.get_file(), p.pitch_scale, p.volume_db])
		check(p.process_mode == Node.PROCESS_MODE_ALWAYS, "%s plays while the game is paused" % kind)
		check(p.max_polyphony >= 2, "%s rings on through a quick second press" % kind)
		looks["%s@%.4f" % [(spec[0] as AudioStream).resource_path, float(spec[1])]] = kind
	check(looks.size() == us.SOUNDS.size(), "no two kinds sound alike: %d of %d" % [looks.size(), us.SOUNDS.size()])
	check(float(us.SOUNDS[us.BACK][1]) < float(us.SOUNDS[us.SELECT][1]),
		"leaving sits below doing, so it falls away")

	# ── One chord ──
	#
	# The note a kind sounds is its sample's measured pitch times its ratio. Folded into one
	# octave above C, every one is C, E or G in just tuning — so every pair is consonant.
	const C4: float = 261.63
	var notes: Dictionary = {}
	for kind: String in us.SOUNDS:
		var spec: Array = us.SOUNDS[kind]
		var path: String = (spec[0] as AudioStream).resource_path
		if not hz_of.has(path):
			continue
		var f: float = float(hz_of[path]) * float(spec[1])
		notes[kind] = f
		var r: float = f / C4
		while r >= 1.98:
			r /= 2.0
		while r < 0.99:
			r *= 2.0
		var tone: String = ""
		for t: Array in [["C", 1.0], ["E", 1.25], ["G", 1.5], ["C", 2.0]]:
			if absf(r / float(t[1]) - 1.0) < 0.02:
				tone = str(t[0])
		check(tone != "", "%s's note is a tone of C major's triad: %.0f Hz, %.3f over C" % [kind, f, r])
	const CONSONANT: Array = [1.0, 6.0 / 5.0, 5.0 / 4.0, 4.0 / 3.0, 3.0 / 2.0, 8.0 / 5.0, 5.0 / 3.0, 2.0]
	var kinds: Array = notes.keys()
	for i in range(kinds.size()):
		for j in range(i + 1, kinds.size()):
			var r: float = maxf(notes[kinds[i]], notes[kinds[j]]) / minf(notes[kinds[i]], notes[kinds[j]])
			while r > 2.04:
				r /= 2.0
			var ok: bool = false
			for c: float in CONSONANT:
				ok = ok or absf(r / c - 1.0) < 0.02
			check(ok, "%s and %s are consonant together: %.3f" % [kinds[i], kinds[j], r])

	# ── The same every time ──
	var before: Dictionary = {}
	for kind: String in us._players:
		var p: AudioStreamPlayer = us._players[kind]
		before[kind] = [p.stream, p.pitch_scale, p.volume_db]
	var count0: Dictionary = us.plays.duplicate()
	for _round in range(5):
		for kind: String in us.SOUNDS:
			us.play(kind)
			check(us.last == kind, "playing %s sounds %s: %s" % [kind, kind, us.last])
			await process_frame
	for kind: String in us._players:
		var p: AudioStreamPlayer = us._players[kind]
		check([p.stream, p.pitch_scale, p.volume_db] == before[kind],
			"%s sounds the same after five plays as before them" % kind)
		check(int(us.plays[kind]) - int(count0[kind]) == 5,
			"and played five times: %d" % (int(us.plays[kind]) - int(count0[kind])))

	# ── One note a frame ──
	var t1: int = _total(us)
	us.play(us.MOVE)
	us.play(us.SELECT)
	us.play(us.ROW)
	check(_total(us) - t1 == 1 and us.last == us.MOVE,
		"three signals from one click are one note, the first: %d, %s" % [_total(us) - t1, us.last])
	await process_frame

	# ── Every kind of control, clicked for real ──
	var layer := CanvasLayer.new()
	layer.layer = 128               # above every panel the game has open
	g.add_child(layer)
	var plain := Button.new()
	plain.text = "plain"
	var marked := Button.new()
	marked.text = "do"
	us.mark(marked, us.SELECT)
	var leave := Button.new()
	leave.text = "leave"
	us.mark(leave, us.BACK)
	var off := Button.new()
	off.text = "off"
	off.disabled = true
	var off_pressed: Array = [0]
	off.pressed.connect(func() -> void: off_pressed[0] += 1)
	var cb := CheckBox.new()
	cb.text = "check"
	var tog := Button.new()
	tog.text = "toggle"
	tog.toggle_mode = true
	var group := ButtonGroup.new()
	var radio_a := Button.new()
	radio_a.text = "1×"
	radio_a.toggle_mode = true
	radio_a.button_group = group
	var radio_b := Button.new()
	radio_b.text = "2×"
	radio_b.toggle_mode = true
	radio_b.button_group = group
	var opt := OptionButton.new()
	opt.add_item("first")
	opt.add_item("second")
	var spin := SpinBox.new()
	spin.max_value = 100
	var slider := HSlider.new()
	slider.max_value = 100
	var link := RichTextLabel.new()
	link.bbcode_enabled = true
	link.text = "[url=somewhere]a link to somewhere[/url]"
	var col := 0
	for c: Control in [plain, marked, leave, off, cb, tog, radio_a, radio_b, opt, spin, slider, link]:
		c.position = Vector2(20 + (col % 6) * 140, 20 + (col / 6) * 50)
		c.size = Vector2(120, 34)
		layer.add_child(c)
		col += 1
	var tabs := TabContainer.new()
	tabs.position = Vector2(20, 140)
	tabs.size = Vector2(300, 120)
	for nm: String in ["One", "Two"]:
		var page := Control.new()
		page.name = nm
		tabs.add_child(page)
	layer.add_child(tabs)
	var list := ItemList.new()
	list.position = Vector2(340, 140)
	list.size = Vector2(150, 120)
	list.add_item("a")
	list.add_item("b")
	layer.add_child(list)
	var tree := Tree.new()
	tree.position = Vector2(510, 140)
	tree.size = Vector2(200, 160)
	tree.hide_root = true
	var troot: TreeItem = tree.create_item()
	var head: TreeItem = tree.create_item(troot)
	head.set_text(0, "heading")
	var leaf: TreeItem = tree.create_item(head)
	leaf.set_text(0, "leaf")
	layer.add_child(tree)
	# The encyclopedia's tree: a click on a heading's name folds it, so one click is a selection
	# and a fold — two signals, and it must be one note.
	var etree := Tree.new()
	etree.position = Vector2(730, 140)
	etree.size = Vector2(200, 160)
	etree.hide_root = true
	var eroot: TreeItem = etree.create_item()
	var ehead: TreeItem = etree.create_item(eroot)
	ehead.set_text(0, "category")
	etree.create_item(ehead).set_text(0, "entry")
	etree.item_selected.connect(func() -> void:
		var it: TreeItem = etree.get_selected()
		if it != null and it.get_child_count() > 0:
			it.collapsed = not it.collapsed
			it.deselect(0))
	layer.add_child(etree)
	var dialog := AcceptDialog.new()
	layer.add_child(dialog)
	for _i in range(4): await process_frame

	var mid := func(c: Control) -> Vector2: return c.get_global_rect().get_center()
	await _expect(us, mid.call(plain), us.MOVE, "a plain button")
	await _expect(us, mid.call(plain), us.MOVE, "the same button again")
	await _expect(us, mid.call(marked), us.SELECT, "a button marked as doing something")
	await _expect(us, mid.call(leave), us.BACK, "a button marked as leaving")
	await _expect(us, mid.call(off), us.DENIED, "a switched-off button")
	check(off_pressed[0] == 0, "which still does nothing")
	await _expect(us, mid.call(cb), us.TOGGLE, "a check box")
	await _expect(us, mid.call(cb), us.TOGGLE, "and unticking it")
	await _expect(us, mid.call(tog), us.TOGGLE, "a button that stays down")
	await _expect(us, mid.call(radio_b), us.TAB, "one of a radio group")
	await _expect(us, mid.call(radio_a), us.TAB, "and another")
	await _expect(us, mid.call(opt), us.MOVE, "a dropdown opening")
	opt.get_popup().hide()
	await process_frame
	var tp: int = _total(us)
	opt.get_popup().index_pressed.emit(1)
	check(_total(us) - tp == 1 and us.last == us.PICK, "and an entry picked out of it: %s" % us.last)
	await process_frame
	var bar: TabBar = tabs.get_tab_bar()
	var tab_two: Rect2 = bar.get_tab_rect(1)
	await _expect(us, bar.get_global_rect().position + tab_two.get_center(), us.TAB, "a tab")
	check(tabs.current_tab == 1, "which switched it")
	var tq: int = _total(us)
	tabs.current_tab = 0
	await process_frame
	check(_total(us) == tq, "a tab switched in code is silent")
	var row_a: Rect2 = list.get_item_rect(0)
	await _expect(us, list.get_global_rect().position + row_a.get_center(), us.ROW, "a list row")
	await _expect(us, list.get_global_rect().position + row_a.get_center(), us.ROW, "the row already picked")
	var lq: int = _total(us)
	list.select(1)
	await process_frame
	check(_total(us) == lq, "a row selected in code is silent")
	var head_rect: Rect2 = tree.get_item_area_rect(head)
	var tpos: Vector2 = tree.get_global_rect().position
	var was: bool = head.collapsed
	await _expect(us, tpos + head_rect.position + Vector2(8.0, head_rect.size.y * 0.5), us.ROW, "a tree's fold arrow")
	check(head.collapsed != was, "which folded it")
	head.collapsed = false
	await process_frame
	var leaf_rect: Rect2 = tree.get_item_area_rect(leaf)
	await _expect(us, tpos + leaf_rect.position + Vector2(60.0, leaf_rect.size.y * 0.5), us.ROW, "a tree row")
	var fq: int = _total(us)
	head.collapsed = true
	head.collapsed = false
	var built: TreeItem = tree.create_item(troot)
	built.collapsed = true
	await process_frame
	check(_total(us) == fq, "folds made in code are silent")
	var eh: Rect2 = etree.get_item_area_rect(ehead)
	var ewas: bool = ehead.collapsed
	await _expect(us, etree.get_global_rect().position + eh.position + Vector2(80.0, eh.size.y * 0.5), us.ROW,
		"a heading whose click both selects and folds it")
	check(ehead.collapsed != ewas, "which folded it")
	var le: LineEdit = spin.get_line_edit()
	var v0: float = spin.value
	await _expect(us, spin.get_global_rect().position + Vector2(spin.size.x - 6.0, 6.0), us.ADJUST, "a spin box's arrow")
	check(spin.value != v0, "which stepped it: %s" % spin.value)
	await _expect(us, le.get_global_rect().get_center(), "", "a click into a spin box's text")
	var sq: int = _total(us)
	slider.value_changed.emit(30.0)
	slider.drag_ended.emit(false)
	check(_total(us) == sq, "a slider let go where it started is silent")
	slider.drag_ended.emit(true)
	check(_total(us) == sq + 1 and us.last == us.ADJUST, "a slider let go having moved: %s" % us.last)
	await process_frame
	await _expect(us, link.get_global_rect().position + Vector2(30.0, 8.0), us.ROW, "a link")
	var dq: int = _total(us)
	dialog.close_requested.emit()
	check(_total(us) == dq + 1 and us.last == us.BACK, "a dialog's title-bar close: %s" % us.last)

	# Nothing more, however long it is left.
	var settled: int = _total(us)
	await create_timer(0.8).timeout
	check(_total(us) == settled, "and nothing sounds afterwards on its own: %d" % (_total(us) - settled))
	layer.queue_free()
	await process_frame

	# ── Every button in the game is connected, once ──
	var buttons: Array = g.get_node("main_ui").find_children("*", "BaseButton", true, false)
	check(buttons.size() > 50, "there are buttons to check: %d" % buttons.size())
	var unwired: Array = []
	for n: Node in buttons:
		if not n.has_meta(us.META_WIRED):
			unwired.append(str(n.name))
	check(unwired.is_empty(), "every button is wired: %s" % str(unwired.slice(0, 6)))
	var btn: Button = g.get_node("main_ui/VBoxContainer3/HBoxContainer2/sidebar/research")
	# Counted as connections, not as sounds: one note a frame would hide a second connection.
	check(_links(btn, "pressed", us) == 1, "a button is connected once: %d" % _links(btn, "pressed", us))
	# Re-parenting must not connect a control a second time: the planet panel's pages are moved
	# into a TabContainer at startup, so this is the real case and not a hypothetical one.
	var panel := Control.new()
	g.add_child(panel)
	var inner := Button.new()
	panel.add_child(inner)
	await process_frame
	panel.remove_child(inner)
	g.add_child(inner)
	us._wire(inner)
	await process_frame
	check(_links(inner, "pressed", us) == 1 and _links(inner, "gui_input", us) == 1,
		"a re-parented button is still connected once: %d, %d" % [
			_links(inner, "pressed", us), _links(inner, "gui_input", us)])
	# A tab strip is connected through a lambda, and a fresh lambda is never equal to the last
	# one, so nothing but the guard stops a second connection there.
	var pbar: TabBar = (g._planet_tabs as TabContainer).get_tab_bar()
	us._wire(pbar)
	check(_links(pbar, "tab_clicked", us) == 1, "and so is a tab strip wired twice: %d" % _links(pbar, "tab_clicked", us))
	inner.queue_free()
	panel.queue_free()

	# ── Nothing a pointer can do on its own makes a noise ──
	var quiet: int = _total(us)
	btn.mouse_entered.emit()
	btn.mouse_exited.emit()
	btn.focus_entered.emit()
	check(_total(us) == quiet, "hovering and focusing are silent")
	var listening: Array = []
	for sig: String in ["mouse_entered", "mouse_exited", "focus_entered"]:
		for c: Dictionary in btn.get_signal_connection_list(sig):
			if c["callable"].get_object() == us:
				listening.append(sig)
	check(listening.is_empty(), "and nothing is listening for them: %s" % str(listening))

	# ── The game's own controls, the same kind the same sound ──
	check(us.kind_of(btn) == us.MOVE, "a sidebar page goes somewhere: %s" % us.kind_of(btn))
	check(us.kind_of(g.launch_panel.launch_button) == us.SELECT,
		"launching does something: %s" % us.kind_of(g.launch_panel.launch_button))
	var sm: Node = g.sidebar.star_map
	check(us.kind_of(sm._dlg_confirm) == us.SELECT,
		"and so does confirming a star-map action: %s" % us.kind_of(sm._dlg_confirm))
	var sm_cancel: Node = null
	for n: Node in sm._dlg_confirm.get_parent().get_children():
		if n is Button and str((n as Button).text).to_lower().contains("cancel"):
			sm_cancel = n
	check(sm_cancel != null and us.kind_of(sm_cancel) == us.BACK, "cancelling it leaves")
	check(us.kind_of(pbar) == us.TAB, "the planet panel's tabs are tabs: %s" % us.kind_of(pbar))
	var speeds: Dictionary = {}
	var checks: Dictionary = {}
	var drops: Dictionary = {}
	for n: Node in g.get_node("main_ui").find_children("*", "BaseButton", true, false):
		if n is Button and str((n as Button).text).ends_with("×"):
			speeds[us.kind_of(n)] = true
		if n is CheckBox or n is CheckButton:
			checks[us.kind_of(n)] = true
		if n is OptionButton:
			drops[us.kind_of(n)] = true
	check(speeds.keys() == [us.TAB], "every speed is one of a radio group: %s" % str(speeds.keys()))
	check(checks.is_empty() or checks.keys() == [us.TOGGLE], "every check box is a toggle: %s" % str(checks.keys()))
	check(drops.keys() == [us.MOVE], "every dropdown opens as a move: %s" % str(drops.keys()))

	# ── And the things clicked that are not controls ──
	g.sidebar._toggle_panel(sm)
	for _i in range(5): await process_frame
	# Pinned the way verify_audit2_maps pins it, so Sol is drawn, and so pickable, where it lands.
	sm.size = Vector2(900, 700)
	sm._zoom = 2.0
	sm._ref_name = "Sol"
	sm._ref_pos = root.get_node("SolarSystem").sol_position()
	sm.queue_redraw()
	await process_frame
	var m0: int = _total(us)
	sm._try_select(Vector2(-1000.0, -1000.0))
	await process_frame
	check(_total(us) == m0, "a click on empty sky is silent")
	var center: Vector2 = sm.size * 0.5
	var sun_at: Vector2 = sm._project(sm._rel(root.get_node("SolarSystem").sol_position()), sm._view_basis(), center, sm._fit_scale(center))
	sm._try_select(sun_at)
	await process_frame
	check(sm.selected_star() != "" and _total(us) == m0 + 1 and us.last == us.ROW,
		"a star picked off the map: '%s', %s" % [sm.selected_star(), us.last])
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	var k0: int = _total(us)
	sm._on_backdrop_input(ev)
	await process_frame
	check(_total(us) == k0 + 1 and us.last == us.BACK, "a click outside the star map's dialog leaves: %s" % us.last)
	var wiki: Node = null
	for c: Node in g.get_children():
		# By name, not `is Encyclopedia`: a class this script names is compiled with it, before the
		# autoloads its own code names exist.
		if c.get_script() != null and (c.get_script() as Script).get_global_name() == &"Encyclopedia":
			wiki = c
	check(wiki != null, "the encyclopedia is there")
	if wiki != null:
		wiki.open()
		await process_frame
		var backdrop: ColorRect = wiki.find_children("*", "ColorRect", true, false)[0]
		var e0: int = _total(us)
		backdrop.gui_input.emit(ev)
		await process_frame
		check(_total(us) == e0 + 1 and us.last == us.BACK and not wiki.visible,
			"a click outside the encyclopedia closes it and leaves: %s" % us.last)
	var evo: Control = g.sidebar.evolution_tree.tree
	evo._node_rects = {"test": Rect2(0, 0, 50, 50)}
	ev.position = Vector2(10, 10)
	var v1: int = _total(us)
	evo._gui_input(ev)
	await process_frame
	check(_total(us) == v1 + 1 and us.last == us.MOVE, "an evolution node, as a research node: %s" % us.last)

	print("kinds: %s" % str(us.SOUNDS.keys()))
	print("FAILS: %d" % fails)
	quit()


## What a sample is: its pitch, from zero crossings over the loud part (both are near-pure sine
## tones); how long it takes to reach a tenth of its peak; its level 3 ms from the end against its
## peak; how many attacks it holds — runs of 2 ms windows each 6 dB over the one 4 ms before; and
## the most its envelope ever climbs back after its peak, while still within 40 dB of it.
func _analyse(wav: AudioStreamWAV) -> Dictionary:
	var d: PackedByteArray = wav.data
	var n: int = d.size() / 2
	var x := PackedFloat32Array()
	x.resize(n)
	var peak: float = 0.0
	for i in range(n):
		x[i] = float(d.decode_s16(i * 2)) / 32768.0
		peak = maxf(peak, absf(x[i]))
	var sr: float = float(wav.mix_rate)
	var attack: int = 0
	while attack < n and absf(x[attack]) < peak * 0.1:
		attack += 1
	var span: int = mini(n, attack + int(sr * 0.06))
	var crossings: int = 0
	for i in range(attack + 1, span):
		if (x[i - 1] < 0.0) != (x[i] < 0.0):
			crossings += 1
	var tail: float = 0.0
	var tn: int = int(sr * 0.002)
	var tc: int = n - int(sr * 0.003)
	for i in range(tc - tn / 2, tc + tn / 2):
		tail += x[i] * x[i]
	tail = sqrt(tail / float(tn))
	var win: int = int(sr * 0.002)
	var env: Array = []
	for s in range(0, n - win, win):
		var e: float = 0.0
		for i in range(s, s + win):
			e += x[i] * x[i]
		env.append(10.0 * log(maxf(e / float(win), 1e-18)) / log(10.0))
	var loudest: int = 0
	for k in range(env.size()):
		if float(env[k]) > float(env[loudest]):
			loudest = k
	var floor_db: float = float(env[loudest]) - 40.0
	var pulses: int = 0
	var rising: bool = false
	var rise: float = 0.0
	var low: float = float(env[loudest])
	for k in range(env.size()):
		var e: float = float(env[k])
		var up: bool = e > floor_db and (k < 2 or e > float(env[k - 2]) + 6.0)
		if up and not rising:
			pulses += 1
		rising = up
		if k > loudest and e > floor_db:
			rise = maxf(rise, e - low)
			low = minf(low, e)
	return {
		"hz": float(crossings) / 2.0 / (float(span - attack - 1) / sr),
		"attack_ms": float(attack) / sr * 1000.0,
		"tail_db": 20.0 * log(maxf(tail, 1e-9) / peak) / log(10.0),
		"pulses": pulses,
		"rise_after_peak_db": rise,
	}
