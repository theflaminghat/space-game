## SettingsMenu — in-game settings panel accessible from the pause menu.
## Attach to a CanvasLayer (layer = 101, process_mode = ALWAYS).
## Settings are persisted to user://settings.cfg via Godot's ConfigFile.
extends CanvasLayer

signal closed

const SETTINGS_PATH := "user://settings.cfg"
## V-Sync on unless the player turned it off: the engine's own default, and what a settings file
## without the key has always loaded as.
const DEFAULT_VSYNC: bool = true
## Autosave intervals in real seconds (0 = disabled).
const AUTOSAVE_SECONDS: Array[int] = [0, 300, 600, 1800]

# ── Control references ────────────────────────────────────────────────────────
var _fullscreen_btn:   CheckButton  = null
var _vsync_btn:        CheckButton  = null
var _aa_option:        OptionButton = null
var _volume_slider:    HSlider      = null
var _volume_val_label: Label        = null
var _speed_option:     OptionButton = null
var _autosave_option:  OptionButton = null
var _timeline_popup_btn: CheckButton = null

# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	layer = 101
	_build_ui()
	visible = false
	_load_and_apply()

# ── UI construction ───────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Click-blocker overlay so the game isn't interactive while settings are open
	var overlay := ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = UIPalette.SHADE
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 380)
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	# ── Title ─────────────────────────────────────────────────────────────────
	var title := Label.new()
	title.text = "SETTINGS"
	title.add_theme_font_size_override("font_size", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# ── Categories ────────────────────────────────────────────────────────────
	# One tab per category rather than one long stack.  The headers were already grouping these
	# settings; making the grouping navigable means a category can grow without pushing the
	# others off the bottom, and the panel keeps a fixed size whatever is added to it.
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tabs)

	# ── Display ───────────────────────────────────────────────────────────────
	var disp := _tab(tabs, "Display")
	# Each control starts at the value a settings file without that key loads as, so a first
	# run with no file applies the same thing.  They started unpressed, which on a fresh install
	# switched V-Sync off and dropped the window out of the fullscreen project.godot opens in.
	_fullscreen_btn = _check_row(disp, "Fullscreen")
	_fullscreen_btn.button_pressed = default_fullscreen()
	_fullscreen_btn.toggled.connect(_on_fullscreen_toggled)
	_vsync_btn = _check_row(disp, "V-Sync")
	_vsync_btn.button_pressed = DEFAULT_VSYNC
	_vsync_btn.toggled.connect(_on_vsync_toggled)

	var aa_row := HBoxContainer.new()
	disp.add_child(aa_row)
	var aa_lbl := Label.new()
	aa_lbl.text = "Anti-Aliasing"
	aa_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aa_row.add_child(aa_lbl)
	_aa_option = OptionButton.new()
	_aa_option.add_item("Off")
	_aa_option.add_item("FXAA")
	_aa_option.add_item("MSAA 2×")
	_aa_option.add_item("MSAA 4×")
	_aa_option.add_item("MSAA 8×")
	_aa_option.add_item("MSAA 16×")
	_aa_option.selected = 5
	_aa_option.custom_minimum_size = Vector2(150, 0)
	_aa_option.item_selected.connect(_on_aa_changed)
	aa_row.add_child(_aa_option)

	# ── Audio ─────────────────────────────────────────────────────────────────
	var audio := _tab(tabs, "Audio")

	var vol_row := HBoxContainer.new()
	audio.add_child(vol_row)
	var vol_lbl := Label.new()
	vol_lbl.text = "Master Volume"
	vol_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_row.add_child(vol_lbl)
	_volume_val_label = Label.new()
	_volume_val_label.text = "100%"
	_volume_val_label.custom_minimum_size = Vector2(44, 0)
	_volume_val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vol_row.add_child(_volume_val_label)

	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 1.0
	_volume_slider.step = 0.01
	_volume_slider.value = 1.0
	_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume_slider.value_changed.connect(_on_volume_changed)
	audio.add_child(_volume_slider)

	# ── Gameplay ──────────────────────────────────────────────────────────────
	var play := _tab(tabs, "Gameplay")

	var speed_row := HBoxContainer.new()
	play.add_child(speed_row)
	var speed_lbl := Label.new()
	speed_lbl.text = "Default Game Speed"
	speed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_row.add_child(speed_lbl)
	_speed_option = OptionButton.new()
	_speed_option.add_item("1×  (base rate)")
	_speed_option.add_item("2×")
	_speed_option.add_item("Fastest unlocked")
	_speed_option.selected = 0
	_speed_option.custom_minimum_size = Vector2(150, 0)
	speed_row.add_child(_speed_option)

	# Off only silences the transient cards — the events still land on the timeline, which is
	# where a player who turns these off goes to read them instead.
	_timeline_popup_btn = _check_row(play, "Timeline Event Popups")
	_timeline_popup_btn.button_pressed = true

	# ── Saving ────────────────────────────────────────────────────────────────
	# Its own category rather than a line under Gameplay: how often the game writes to disk is
	# not a rule of play, and it is the setting a player most often comes here to change.
	var saving := _tab(tabs, "Saving")

	var autosave_row := HBoxContainer.new()
	saving.add_child(autosave_row)
	var autosave_lbl := Label.new()
	autosave_lbl.text = "Auto-save Interval"
	autosave_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	autosave_row.add_child(autosave_lbl)
	_autosave_option = OptionButton.new()
	_autosave_option.add_item("Off")
	_autosave_option.add_item("Every 5 min")
	_autosave_option.add_item("Every 10 min")
	_autosave_option.add_item("Every 30 min")
	_autosave_option.selected = 0
	_autosave_option.custom_minimum_size = Vector2(150, 0)
	autosave_row.add_child(_autosave_option)

	# ── Close button ──────────────────────────────────────────────────────────
	vbox.add_child(_sep())
	var close_btn := Button.new()
	close_btn.text = "Apply & Close"
	close_btn.add_theme_font_size_override("font_size", 16)
	close_btn.custom_minimum_size = Vector2(220, 46)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_on_close_pressed)
	UISound.mark(close_btn, UISound.BACK)
	vbox.add_child(close_btn)

# ── Builder helpers ───────────────────────────────────────────────────────────

## One category page: a padded, top-aligned column added to the tab bar under `title`.
## Replaces the old _section() header, which only drew a coloured label into a shared column.
func _tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var page := MarginContainer.new()
	page.name = title
	for side in ["left", "right", "top", "bottom"]:
		page.add_theme_constant_override("margin_" + side, 12)
	tabs.add_child(page)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN   # rows sit at the top, not centred
	page.add_child(col)
	return col

func _check_row(parent: VBoxContainer, label_text: String) -> CheckButton:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var btn := CheckButton.new()
	row.add_child(btn)
	return btn

func _sep() -> HSeparator:
	return HSeparator.new()

# ── Persistence ───────────────────────────────────────────────────────────────

func _load_and_apply() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		_fullscreen_btn.set_pressed_no_signal(bool(cfg.get_value("display",  "fullscreen",  default_fullscreen())))
		_vsync_btn.set_pressed_no_signal(     bool(cfg.get_value("display",  "vsync",       DEFAULT_VSYNC)))
		_aa_option.selected =                  int(cfg.get_value("display",  "aa_idx",             5))
		_volume_slider.value =             float(cfg.get_value("audio",    "master_volume",       1.0))
		_speed_option.selected  =           int(cfg.get_value("gameplay", "default_speed_tier", 0))
		_autosave_option.selected =         int(cfg.get_value("gameplay", "autosave_idx",        0))
		_timeline_popup_btn.set_pressed_no_signal(
			bool(cfg.get_value("gameplay", "timeline_popups", true)))
	_volume_val_label.text = "%d%%" % int(_volume_slider.value * 100.0)
	_apply_display()
	_apply_volume(_volume_slider.value)

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display",  "fullscreen",        _fullscreen_btn.button_pressed)
	cfg.set_value("display",  "vsync",             _vsync_btn.button_pressed)
	cfg.set_value("display",  "aa_idx",            _aa_option.selected)
	cfg.set_value("audio",    "master_volume",     _volume_slider.value)
	cfg.set_value("gameplay", "default_speed_tier", _speed_option.selected)
	cfg.set_value("gameplay", "autosave_idx",      _autosave_option.selected)
	cfg.set_value("gameplay", "timeline_popups",   _timeline_popup_btn.button_pressed)
	cfg.save(SETTINGS_PATH)

# ── Applying ──────────────────────────────────────────────────────────────────

## Whether the game opens fullscreen when nothing says otherwise: what project.godot asks for.
static func default_fullscreen() -> bool:
	var mode: int = int(ProjectSettings.get_setting("display/window/size/mode",
		DisplayServer.WINDOW_MODE_WINDOWED))
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
		or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN

## Put the saved display settings on the window, changing only what differs.  Every scene that
## carries this menu applies them as it loads, and a windowed window was resized and re-centred
## each time — including one the player had just moved or sized themselves.
func _apply_display() -> void:
	var mode: int = DisplayServer.window_get_mode()
	var is_full: bool = mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
		or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if _fullscreen_btn.button_pressed != is_full:
		_on_fullscreen_toggled(_fullscreen_btn.button_pressed)
	_on_vsync_toggled(_vsync_btn.button_pressed)
	_apply_aa(_aa_option.selected)

func _apply_aa(idx: int) -> void:
	var vp: Viewport = get_viewport()
	match idx:
		0: # Off
			vp.msaa_3d        = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		1: # FXAA — post-process; lowest cost, slight softening
			vp.msaa_3d        = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		2: # MSAA 2×
			vp.msaa_3d        = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		3: # MSAA 4×
			vp.msaa_3d        = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		4: # MSAA 8×
			vp.msaa_3d         = Viewport.MSAA_8X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		5: # MSAA 16× — MSAA 8× + FXAA (Godot 4 has no native 16× enum)
			vp.msaa_3d         = Viewport.MSAA_8X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA

func _apply_volume(vol: float) -> void:
	var db: float = linear_to_db(maxf(vol, 0.0001))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), db)

# ── Public getters (read by Game.gd) ─────────────────────────────────────────

## Which rung of Game.SPEED_TIERS a run should start on.  A number past the end of the ladder
## means "the fastest unlocked", which set_speed_tier() clamps to whatever the run has reached.
func get_default_speed_tier() -> int:
	match _speed_option.selected:
		1: return 1
		2: return 9999
		_: return 0

## Autosave interval in real seconds; 0 means disabled.
func get_autosave_seconds() -> int:
	return AUTOSAVE_SECONDS[_autosave_option.selected]

## Whether event notifications should pop up as transient cards.  The timeline itself is
## unaffected either way.
func timeline_popups_enabled() -> bool:
	return _timeline_popup_btn == null or _timeline_popup_btn.button_pressed

# ── Signal handlers ───────────────────────────────────────────────────────────

func _on_fullscreen_toggled(pressed: bool) -> void:
	if pressed:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		_apply_windowed_to_screen()

## Windowed mode sized to the monitor the window is on, instead of reverting to the
## fixed 2560×1080 design resolution.  The canvas_items/keep_height stretch then
## scales the UI to whatever size we pick, so the game fits any screen.
func _apply_windowed_to_screen() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var screen := DisplayServer.window_get_current_screen()
	var usable: Rect2i = DisplayServer.screen_get_usable_rect(screen)
	# Fill ~92% of the usable area (leaving room for the title bar / taskbar).
	var win := Vector2i(int(usable.size.x * 0.92), int(usable.size.y * 0.92))
	win.x = mini(win.x, usable.size.x)
	win.y = mini(win.y, usable.size.y)
	DisplayServer.window_set_size(win)
	# Integer division on purpose: a window is positioned in whole pixels, so the half-pixel a
	# centred odd-sized window would want is exactly what should be discarded.  `win` is clamped
	# to the usable size above, so the difference is never negative and truncating is flooring.
	@warning_ignore("integer_division")
	var centred: Vector2i = (usable.size - win) / 2
	DisplayServer.window_set_position(usable.position + centred)

func _on_vsync_toggled(pressed: bool) -> void:
	var mode := (DisplayServer.VSYNC_ENABLED
		if pressed else DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_vsync_mode(mode)

func _on_volume_changed(val: float) -> void:
	_volume_val_label.text = "%d%%" % int(val * 100.0)
	_apply_volume(val)

func _on_aa_changed(idx: int) -> void:
	_apply_aa(idx)

func _on_close_pressed() -> void:
	save_settings()
	visible = false
	closed.emit()
