extends SceneTree

## The menus make a noise, and only when something is done.
##
## There is no way to ask the audio server what it played, and in a headless run there is no
## audio server to ask — so what is checked is the layer above it: that every control that can
## be pressed is connected exactly once, that the connection is to `pressed` and nothing that a
## pointer crossing the screen can fire, and that each control resolves to the role its kind of
## menu item is supposed to have.
##
## The source file holds two sounds, not six: the hit at 0.045 s is repeated five more times
## between 0.907 and 1.549 s, and only the one at 1.624 s is a different waveform. So three
## roles are built out of two sounds, four variants each, and that is asserted here rather than
## left as a comment nobody checks: every MOVE variant is the 523 Hz blip and every SELECT one
## the 262 Hz, measured off the samples themselves — a variant at any other pitch would mean
## somebody had invented a sound.
##
## And the variants are asserted to be what tools/cut_ui_sounds.py says it made of them: each
## role plays through four, never one twice running, a little off pitch each time; each starts
## at once, with none of the mp3 pre-echo that made the old click 16 ms late; each decays to
## silence instead of being cut while still ringing; and each is stored uncompressed, because the
## importer's default codec is lossy and grain in a quiet tail is what the cleaning removed.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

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

	# ── Two sounds, four variants each, three roles ──
	var by_role: Dictionary = {}
	for role: String in us.VOICES:
		var variants: Array = us.VOICES[role][0]
		by_role[role] = variants
		check(variants.size() >= 3, "%s has variants: %d" % [role, variants.size()])
		var seen: Dictionary = {}
		for st: AudioStream in variants:
			check(st != null and st.get_length() > 0.05 and st.get_length() < 0.3,
				"%s: every variant is a blip rather than a tune: %.3f s" % [role, st.get_length() if st else 0.0])
			var wav := st as AudioStreamWAV
			check(wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS,
				"%s: stored as plain 16-bit PCM, not the importer's lossy default" % role)
			if wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS:
				seen[wav.data.hex_encode().hash()] = true
		check(seen.size() == variants.size(), "%s: no two variants are the same file" % role)
	check(by_role[us.BACK] == by_role[us.SELECT], "leaving is the same sound as choosing")
	var H = load("res://ui_harmony.gd")
	check(int(H.REGISTERS[us.BACK][1]) < int(H.REGISTERS[us.SELECT][1])
			and int(H.REGISTERS[us.BACK][0]) < int(H.REGISTERS[us.SELECT][0]),
		"in a lower register, so it falls away instead of landing")
	for st: AudioStream in by_role[us.MOVE]:
		check(not (by_role[us.SELECT] as Array).has(st),
			"and going somewhere does not sound like doing something")

	# The sounds themselves: still the take's two, cleaned.
	for spec: Array in [[us.MOVE, 523.0], [us.SELECT, 262.0]]:
		for st: AudioStream in by_role[str(spec[0])]:
			var a: Dictionary = _analyse(st as AudioStreamWAV)
			if a.is_empty():
				continue
			var f: float = float(a["hz"])
			check(absf(f - float(spec[1])) / float(spec[1]) < 0.04,
				"%s variant %s is the take's %d Hz blip, not a new sound: %.0f Hz" % [
					str(spec[0]), st.resource_path.get_file(), int(spec[1]), f])
			check(float(a["attack_ms"]) < 3.0,
				"%s: it sounds at once, with no pre-roll in front of the attack: %.1f ms" % [
					st.resource_path.get_file(), float(a["attack_ms"])])
			# 3 ms from the end: inside a fade that began once the decay was 54 dB down. The old
			# samples, faded over 8 ms from -46 dB, read -58 to -63 here; these read under -71.
			check(float(a["tail_db"]) < -68.0,
				"%s: it decays to silence rather than being cut off ringing: %.0f dB" % [
					st.resource_path.get_file(), float(a["tail_db"])])

	# ── A pool of voices, and they run while the game does not ──
	#
	# The pause menu is a menu too. A player left on the default process mode is silent exactly
	# when the player is looking at the menu that pauses the game. And a pool rather than a player
	# per role, because a player's pitch applies to every voice it is still sounding: one player
	# per role would bend the tail of each note to the pitch of the next.
	check(us._pool.size() >= 4, "notes have voices of their own: %d" % us._pool.size())
	for p: AudioStreamPlayer in us._pool:
		check(p.process_mode == Node.PROCESS_MODE_ALWAYS, "%s plays while the game is paused" % p.name)
	check(us.process_mode == Node.PROCESS_MODE_ALWAYS, "and so does the autoload holding them")
	check(us._resolve_timer != null and us._resolve_timer.process_mode == Node.PROCESS_MODE_ALWAYS,
		"and so does the clock that resolves a hanging dissonance")

	# ── Every note is in tune with the harmony, on a voice of its own, a different variant ──
	var voices_used: Dictionary = {}
	var streams: Array = []
	for _k in range(us._pool.size()):
		var before_voice: int = us._next_voice
		us.play(us.MOVE)
		var v: AudioStreamPlayer = us._pool[before_voice]
		voices_used[v] = true
		streams.append(v.stream)
		check(is_equal_approx(v.pitch_scale, float(us.last_note["ratio"])),
			"a note is played at the harmony's pitch: %f vs %f" % [v.pitch_scale, float(us.last_note["ratio"])])
		check(is_equal_approx(v.pitch_scale, H.ratio(int(us.last_note["step"]))),
			"which is a just-tuned degree of the key")
	check(voices_used.size() == us._pool.size(),
		"a pool's worth of notes, each on a voice of its own: %d" % voices_used.size())
	var repeats: int = 0
	for k in range(1, streams.size()):
		if streams[k] == streams[k - 1]:
			repeats += 1
	check(repeats == 0, "never the same variant twice running: %d repeats" % repeats)

	# ── A dissonance left hanging is resolved anyway ──
	var hung: bool = false
	for _k in range(400):
		us.play(us.MOVE)
		if us.harmony.pending() >= 0:
			hung = true
			break
		await process_frame   # a resolution in this loop plays and stops the clock normally
	check(hung, "a dissonance is reached")
	if hung:
		var moves: int = int(us.plays[us.MOVE])
		var autos: int = int(us.auto_resolutions)
		check(not us._resolve_timer.is_stopped(), "its resolution is on the clock")
		await create_timer(us.RESOLVE_AFTER_SEC + 0.3).timeout
		check(us.harmony.pending() < 0, "and nothing is left hanging when it runs out")
		check(int(us.auto_resolutions) == autos + 1, "resolved once, unprompted")
		check(bool(us.last_note.get("resolves", false)), "by a note that resolves it")
		check(int(us.plays[us.MOVE]) == moves, "which is not counted as a press")
		# A press in time resolves it instead, and the clock does nothing.
		for _k in range(400):
			us.play(us.MOVE)
			if us.harmony.pending() >= 0:
				break
		var autos2: int = int(us.auto_resolutions)
		us.play(us.SELECT)
		check(us.harmony.pending() < 0 and bool(us.last_note["resolves"]),
			"a press of any kind resolves a hanging dissonance")
		await create_timer(us.RESOLVE_AFTER_SEC + 0.3).timeout
		check(int(us.auto_resolutions) == autos2, "and then nothing more is played")

	# ── Every button is connected, once ──
	var buttons: Array = g.get_node("main_ui").find_children("*", "BaseButton", true, false)
	check(buttons.size() > 50, "there are buttons to check: %d" % buttons.size())
	var unwired: Array = []
	for n: Node in buttons:
		if not n.has_meta(us.META_WIRED):
			unwired.append(str(n.name))
	check(unwired.is_empty(), "every button is wired: %s" % str(unwired.slice(0, 6)))

	var btn: Button = g.get_node("main_ui/VBoxContainer3/HBoxContainer2/sidebar/research")
	var before: int = int(us.plays[us.MOVE])
	btn.pressed.emit()
	btn.pressed.emit()
	check(int(us.plays[us.MOVE]) - before == 2,
		"two presses are two sounds, not four: %d" % (int(us.plays[us.MOVE]) - before))

	# ── And nothing a pointer can do on its own makes a noise ──
	#
	# The whole of the request: a menu that sounds when the pointer crosses it is a menu that
	# sounds continuously. Asserted twice — the counter does not move, and there is no
	# connection to either signal for it to move through.
	var quiet: int = int(us.plays[us.MOVE])
	btn.mouse_entered.emit()
	btn.mouse_exited.emit()
	btn.focus_entered.emit()
	check(int(us.plays[us.MOVE]) == quiet,
		"hovering and focusing are silent: %d vs %d" % [int(us.plays[us.MOVE]), quiet])
	var listening: Array = []
	for sig: String in ["mouse_entered", "mouse_exited", "focus_entered"]:
		for c: Dictionary in btn.get_signal_connection_list(sig):
			if c["callable"].get_object() == us:
				listening.append(sig)
	check(listening.is_empty(), "and nothing is listening for them: %s" % str(listening))

	# ── A control says what kind of menu item it is ──
	var plain := Button.new()
	g.add_child(plain)
	await process_frame
	check(us.role_of(plain) == us.MOVE, "an unmarked button navigates: %s" % us.role_of(plain))
	var panel := Control.new()
	g.add_child(panel)
	var inner := Button.new()
	panel.add_child(inner)
	await process_frame
	us.mark(panel, us.SELECT)
	check(us.role_of(inner) == us.SELECT,
		"marking a panel marks what is in it: %s" % us.role_of(inner))
	us.mark(inner, us.BACK)
	check(us.role_of(inner) == us.BACK,
		"and a button's own mark wins over its panel's: %s" % us.role_of(inner))
	# Re-parenting must not connect it a second time: the planet panel's pages are moved into a
	# TabContainer at startup, so this is the real case and not a hypothetical one.
	panel.remove_child(inner)
	g.add_child(inner)
	await process_frame
	var twice: int = int(us.plays[us.BACK])
	inner.pressed.emit()
	check(int(us.plays[us.BACK]) - twice == 1,
		"a re-parented button still sounds once: %d" % (int(us.plays[us.BACK]) - twice))
	plain.queue_free()
	inner.queue_free()
	panel.queue_free()

	# ── The kinds, on the real controls ──
	#
	# One from each: the sidebar opens a page, the launch button spends a rocket, the star map's
	# dialog cancel backs out of one.
	for spec: Array in [
			["main_ui/VBoxContainer3/HBoxContainer2/sidebar/research", us.MOVE],
			["main_ui/VBoxContainer3/HBoxContainer2/sidebar/politics", us.MOVE]]:
		var c: Node = g.get_node_or_null(str(spec[0]))
		check(c != null, "%s is there" % str(spec[0]))
		if c != null:
			check(us.role_of(c) == str(spec[1]),
				"%s is %s: %s" % [str(spec[0]), str(spec[1]), us.role_of(c)])
	check(us.role_of(g.launch_panel.launch_button) == us.SELECT,
		"launching commits: %s" % us.role_of(g.launch_panel.launch_button))
	check(us.role_of(g.sidebar.star_map._dlg_confirm) == us.SELECT,
		"and so does confirming a star-map action: %s" % us.role_of(
			g.sidebar.star_map._dlg_confirm))
	var sm_cancel: Node = g.sidebar.star_map._dlg_confirm.get_parent().get_node_or_null("cancel")
	if sm_cancel == null:
		for n: Node in g.sidebar.star_map._dlg_confirm.get_parent().get_children():
			if n is Button and str((n as Button).text).to_lower().contains("cancel"):
				sm_cancel = n
	check(sm_cancel != null, "the star map's dialog has a cancel")
	if sm_cancel != null:
		check(us.role_of(sm_cancel) == us.BACK,
			"cancelling leaves: %s" % us.role_of(sm_cancel))
	# The speed buttons are navigation, and there are a lot of them: a commit sound on every
	# change of pace would be the loudest thing in the game.
	var speeds: int = 0
	for n: Node in g.get_node("main_ui").find_children("*", "Button", true, false):
		if str((n as Button).text).ends_with("×"):
			speeds += 1
			check(us.role_of(n) == us.MOVE, "a speed button navigates: %s" % str((n as Button).text))
	check(speeds >= 5, "the speed ladder is read: %d" % speeds)

	# ── A tab the player clicks sounds; one the game switches does not ──
	#
	# Game moves the planet panel to a tab of its own when it opens one, and the forecast and
	# the tests move it too. Those are not clicks.
	var bar: TabBar = (g._planet_tabs as TabContainer).get_tab_bar()
	check(bar != null, "the planet panel has a tab strip")
	if bar != null:
		var tabs_before: int = int(us.plays[us.MOVE])
		g._planet_tabs.current_tab = 1
		await process_frame
		g._planet_tabs.current_tab = 0
		await process_frame
		check(int(us.plays[us.MOVE]) == tabs_before,
			"switching a tab in code is silent: %d vs %d" % [
				int(us.plays[us.MOVE]), tabs_before])
		bar.tab_clicked.emit(1)
		check(int(us.plays[us.MOVE]) == tabs_before + 1,
			"clicking one is not: %d vs %d" % [int(us.plays[us.MOVE]), tabs_before])
		# And wiring it again — which is what a node leaving and re-entering the tree does —
		# must not leave two connections on it. A button is safe either way, because Godot
		# refuses a second identical connection; a tab strip and a popup are connected through
		# a lambda, and a fresh lambda is never equal to the last one, so nothing but the guard
		# stops those two from sounding twice per click for ever.
		us._wire(bar)
		var again: int = int(us.plays[us.MOVE])
		bar.tab_clicked.emit(1)
		check(int(us.plays[us.MOVE]) == again + 1,
			"and wiring the strip twice does not play it twice: %d" % (
				int(us.plays[us.MOVE]) - again))

	# ── A row picked out of a list, and a slider let go of ──
	var list := ItemList.new()
	list.add_item("a")
	list.add_item("b")
	g.add_child(list)
	var slider := HSlider.new()
	g.add_child(slider)
	await process_frame
	var l0: int = int(us.plays[us.MOVE])
	list.select(1)
	check(int(us.plays[us.MOVE]) == l0, "a row selected in code is silent")
	list.item_selected.emit(1)
	check(int(us.plays[us.MOVE]) == l0 + 1, "a row the player picks is not")
	var s0: int = int(us.plays[us.MOVE])
	slider.value_changed.emit(0.3)
	slider.value_changed.emit(0.4)
	check(int(us.plays[us.MOVE]) == s0, "a slider is silent while it is dragged")
	slider.drag_ended.emit(false)
	check(int(us.plays[us.MOVE]) == s0, "and when it is let go where it started")
	slider.drag_ended.emit(true)
	check(int(us.plays[us.MOVE]) == s0 + 1, "and sounds once when it is let go having moved")
	list.queue_free()
	slider.queue_free()

	print("FAILS: %d" % fails)
	quit()


## What a sample is: its pitch, from zero crossings over the loud part (both are near-pure sine
## tones); how long it takes to reach a tenth of its peak; and its level 3 ms from the end against
## its peak.
func _analyse(wav: AudioStreamWAV) -> Dictionary:
	if wav == null or wav.format != AudioStreamWAV.FORMAT_16_BITS:
		return {}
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
	return {
		"hz": float(crossings) / 2.0 / (float(span - attack - 1) / sr),
		"attack_ms": float(attack) / sr * 1000.0,
		"tail_db": 20.0 * log(maxf(tail, 1e-9) / peak) / log(10.0),
	}
