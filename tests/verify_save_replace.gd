extends SceneTree

## A save that fails leaves the one it was replacing.
##
## save_game opened the old file for writing, which empties it, and called the save a success
## whatever became of the write.  A full disk therefore cost the player the run and said "Saved".
##
## The full disk is staged by running this script again under a file size limit smaller than a
## save, which refuses the write partway as a full disk does.  It needs a Unix shell, so on
## Windows that part is skipped.

const PATH: String = "user://saves/verify_replace.json"
## The child's exit code when save_game reported a failure, as it should.
const REFUSED: int = 42

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path)

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45):
		await process_frame
	var g: Node = current_scene
	g.set_process(false)
	var tmp: String = PATH + ".tmp"
	if OS.get_cmdline_user_args().has("full-disk"):
		g.year = 2200
		quit(0 if g.save_game(PATH) else REFUSED)
		return
	for old: String in [PATH, tmp]:
		DirAccess.remove_absolute(old)

	g.year = 2100
	check(g.save_game(PATH), "a first save is written")
	check(not FileAccess.file_exists(tmp), "and leaves no temporary file")
	var first: String = _text(PATH)
	check(JSON.parse_string(first) is Dictionary, "and is a whole save")

	# The disk is full.
	if OS.get_name() != "Windows":
		# Blocks of 512 bytes or 1024, by the shell: either way well short of a save.  The paths
		# are written into the command, not passed after it, because OS.execute runs it through a
		# shell of its own, which would fill in a "$0" first.
		var code: int = OS.execute("sh", ["-c",
			"trap '' XFSZ; ulimit -f 8; exec '%s' --headless --path '%s' --script tests/verify_save_replace.gd -- full-disk" \
				% [OS.get_executable_path(), ProjectSettings.globalize_path("res://")]])
		check(code == REFUSED, "a save that does not fit is reported as failed, got exit %d" % code)
		check(_text(PATH) == first, "and the old save is untouched")
		check(not FileAccess.file_exists(tmp), "and what was written of it is cleared away")

	# The file cannot be opened at all.
	g.year = 2200
	var dir := DirAccess.open("user://saves")
	dir.make_dir(tmp.get_file())
	check(not g.save_game(PATH), "a save that cannot be opened is reported as failed")
	check(_text(PATH) == first, "and the old save is untouched by that too")
	dir.remove(tmp.get_file())

	# A crash partway through the last save left its beginning.
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(first.left(1000))
	f.close()
	check(not load("res://save_dialog.gd").existing_slots().any(
		func(s: String) -> bool: return s.contains(".tmp")), "a half-written save is not offered as one")
	check(g.save_game(PATH), "the next save goes through")
	check(not FileAccess.file_exists(tmp), "and takes the leftover with it")
	g.year = 1950
	check(g.load_game(PATH) and int(g.year) == 2200, "and loads as the later one, got %s" % g.year)

	# A crash between losing the old save and naming the new one, which Windows allows.
	var later: String = _text(PATH)
	DirAccess.rename_absolute(PATH, tmp)
	SaveSchema.recover_files("user://saves/")
	check(_text(PATH) == later and not FileAccess.file_exists(tmp), "a finished save is given its name")
	f = FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(first)
	f.close()
	SaveSchema.recover_files("user://saves/")
	check(_text(PATH) == later, "but never over a save that is there")
	DirAccess.remove_absolute(PATH)
	f = FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(first.left(1000))
	f.close()
	SaveSchema.recover_files("user://saves/")
	check(not FileAccess.file_exists(PATH), "and one cut short is not taken for a save")

	DirAccess.remove_absolute(tmp)
	print("FAILS: ", fails)
	quit(1 if fails else 0)
