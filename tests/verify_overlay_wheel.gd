extends SceneTree

## The scroll wheel over the encyclopedia (or the trade window) scrolls only that window.
##
## ── What was asked ──
##
## Scrolling in the wiki should not also work the game behind it.
##
## ── What went wrong ──
##
## A STOP control still hands a scroll event on to its parents unless it accepts it
## (mouse_force_pass_scroll_events is on by default). The page and the list take a wheel's press,
## to scroll, but not its release; and the camera zooms on the release. So every notch over the
## wiki zoomed the planet behind it, and so did every notch over its dimmed backdrop.
##
## ── What is asserted ──
##
## THE CAMERA STILL ZOOMS with nothing open — the zoom checks below mean something.
## NOTHING GETS THROUGH. With the encyclopedia open, the wheel over its page, its list, its search
## box, its title and the dimmed backdrop around it leaves the camera where it was; likewise over
## the trade window and its backdrop.
## THE WIKI STILL SCROLLS. The wheel over a long page moves the page.
## AND IT LETS GO. Shut again, the wheel zooms the camera as before.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()


## One notch: the press and its release, as a mouse sends them.
func _notch(at: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = at
		e.global_position = at
		e.factor = 1.0
		root.push_input(e, true)
		await process_frame


## How far the camera moved over three notches out and one in at `at`.
func _zoom_moved(cam: Camera3D, at: Vector2) -> float:
	var z0: float = cam.position.z
	for b: MouseButton in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
		await _notch(at, b)
	return absf(cam.position.z - z0)


func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var cam: Camera3D = g.get_node("WorldRoot/Planets/earth/CameraPivot/Camera3D")
	var wiki: Node = null
	for c: Node in g.get_children():
		if c.get_script() != null and (c.get_script() as Script).get_global_name() == "Encyclopedia":
			wiki = c
	check(wiki != null, "the encyclopedia is in the scene")
	if wiki == null:
		print("FAILS: %d" % fails); quit(); return
	var corner := Vector2(6, 6)
	var screen_mid: Vector2 = (wiki._text as Control).get_viewport_rect().get_center()

	# ── THE CAMERA STILL ZOOMS ──
	check(await _zoom_moved(cam, screen_mid) > 0.5, "with nothing open the wheel zooms the camera")

	# ── NOTHING GETS THROUGH: the encyclopedia ──
	wiki.open("")
	for _i in range(3): await process_frame
	var title: Control = null
	for l: Node in (wiki._search as Control).get_parent().get_children():
		if l is Label:
			title = l
	var spots: Dictionary = {
		"page": (wiki._text as Control).get_global_rect().get_center(),
		"list": (wiki._tree as Control).get_global_rect().get_center(),
		"search box": (wiki._search as Control).get_global_rect().get_center(),
		"title": title.get_global_rect().get_center(),
		"backdrop": corner,
	}
	for where: String in spots:
		var moved: float = await _zoom_moved(cam, spots[where])
		check(moved == 0.0, "the wheel over the encyclopedia's %s leaves the camera alone (moved %.2f)"
			% [where, moved])

	# ── THE WIKI STILL SCROLLS ──
	# No real page outgrows the headless window, so the page is given two hundred lines.
	var lines: PackedStringArray = []
	for i in range(200):
		lines.append("line %d" % i)
	(wiki._text as RichTextLabel).text = "\n".join(lines)
	await process_frame
	var bar: VScrollBar = (wiki._text as RichTextLabel).get_v_scroll_bar()
	check(bar.max_value > bar.page, "the page is longer than its window, so it can scroll")
	var top: float = bar.value
	for _i in range(3):
		await _notch(spots["page"], MOUSE_BUTTON_WHEEL_DOWN)
	check(bar.value > top, "the wheel scrolls the page (%.0f -> %.0f)" % [top, bar.value])

	# ── AND IT LETS GO ──
	wiki.close()
	await process_frame
	check(await _zoom_moved(cam, screen_mid) > 0.5, "shut again, the wheel zooms the camera")

	# ── NOTHING GETS THROUGH: the trade window ──
	var tp: Node = g._trade_panel
	tp.open("Alpha Centauri A")
	for _i in range(3): await process_frame
	check(tp.visible, "the trade window opens")
	var window: Control = (tp._title as Control).get_parent().get_parent()
	for where: String in ["window", "backdrop"]:
		var at: Vector2 = window.get_global_rect().get_center() if where == "window" else corner
		var moved: float = await _zoom_moved(cam, at)
		check(moved == 0.0, "the wheel over the trade %s leaves the camera alone (moved %.2f)"
			% [where, moved])
	tp.close()

	print("FAILS: %d" % fails)
	quit()
