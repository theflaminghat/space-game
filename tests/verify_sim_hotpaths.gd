extends SceneTree

## The late-game simulation, made cheaper without changing what it does.
##
## ── What was wrong ──
##
## A filled galaxy (six thousand alien systems, a thousand governments) cost 110–150 ms a frame in
## fast mode, about 7 fps at 10M×, nearly all of it work redone for nothing:
##
## CONQUEST BOOKKEEPING. Every successful alien raid counted the loser's remaining systems by
## scanning every held system — sixty raids a call, six thousand systems a scan — for an
## announcement made at most twice a call.
##
## THE NAME INDEX. Game indexed stars and clusters together and rebuilt all of it whenever either
## changed. The catalogue changed every frame (below), so every frame re-indexed six thousand stars
## and sixteen thousand clusters.
##
## THE SKY, RE-DATED. A year step marked the catalogue dirty, although with Sol at the origin the
## year cannot change it: the year only reaches the chunk-generated stars, which the catalogue takes
## once Sol has left. Every frame rebuilt and re-sorted an identical catalogue.
##
## CIVILISATION SEEDING. Every year walked the whole catalogue to find the stars the generator put a
## civilisation at.
##
## A late-game frame now takes about 24 ms. The game plays out the same: a fixed-seed late-game run
## gave the same state, announcements included, before and after.
##
## ── What is asserted ──
##
## THE NAME INDEX. A star's record is the catalogue's own, a cluster's is the patch's, and the
## fast loop lookup gives what _star_pos gives. A catalogue change re-reads the stars without
## re-indexing the clusters; a patch change, or a forced rebuild, re-indexes them.
##
## THE SKY, RE-DATED. With Sol at home a year step leaves the catalogue as it is — and rebuilding
## it anyway gives the same stars, which is why that is allowed. A drift still rebuilds it.
##
## CONQUEST BOOKKEEPING. A staged war: an aggressive government beside a peaceful one. Taking the
## peaceful one's only system ends it. Taking both of two systems in one call says "changes hands"
## then "is gone", which needs the count kept through the call. A system our weapons emptied does
## not keep a government alive.
##
## CIVILISATION SEEDING. The stars walked are the catalogue's civilisation stars, in its order, and
## one of them is settled.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _names(list: Array) -> Array:
	var out: Array = []
	for s: Dictionary in list:
		out.append(str(s["name"]))
	return out

func _titles(g: Node) -> Array:
	var out: Array = []
	for n: Dictionary in g._pending_event_notifications:
		out.append(str(n["title"]))
	return out

const S1: String = "Alpha Centauri A"
const S2: String = "Alpha Centauri B"
const S3: String = "Proxima Centauri"

## One aggressive government at S1 and a peaceful one holding `b_holds`, of which `b_live` still
## have a civilisation in them. Runs one call of the war pass and returns what was announced.
func _war(g: Node, b_holds: Array, b_live: Array) -> Array:
	g.star_polity = {S1: "A"}
	g.star_factions = {S1: "aggressive"}
	g._alien_since = {S1: float(g.year) - 1.0e8}   # ancient and armed
	g._detected_aliens = {}
	for s: String in b_holds:
		g.star_polity[s] = "B"
		g._alien_since[s] = float(g.year)           # brand new and defenceless
		g._detected_aliens[s] = true
	for s: String in b_live:
		g.star_factions[s] = "peaceful"
	g._factions = {
		"A": {"id": "A", "name": "The Raiders", "alignment": "aggressive", "race_name": "Raiders"},
		"B": {"id": "B", "name": "The Farmers", "alignment": "peaceful", "race_name": "Farmers"},
	}
	g._pending_event_notifications = []
	g._alien_wars(1.0e6)
	return _titles(g)

func _run() -> void:
	seed(20261128)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	g.set_process(false)
	var SM = load("res://StarMapPanel.gd")
	var year: float = float(g.year)

	# ── The name index ──
	var all: Array = SM.all_stars()
	var idx: Dictionary = SM.name_index()
	var picks: Array = [str(all[0]["name"]), str(all[all.size() / 2]["name"]), str(all[all.size() - 1]["name"])]
	for nm: String in picks:
		check(is_same(g._star_lookup(nm), all[int(idx[nm])]), "%s is the catalogue's own record" % nm)
	var cl: Dictionary = SM.star_clusters()[0]
	check(is_same(g._star_lookup(str(cl["name"])), cl), "a cluster is the patch's own record")
	g._ensure_star_index()
	for nm: String in picks + [str(cl["name"])]:
		check(g._indexed_pos(nm) == g._star_pos(nm), "the loop lookup agrees with _star_pos at %s" % nm)

	# A catalogue change re-reads the stars and leaves the clusters alone.
	g._cluster_index["__sentinel__"] = {"name": "__sentinel__", "pos": Vector3.ONE}
	var v0: int = SM.catalogue_version()
	SM.set_sky_frame(Vector3(40.0, 0.0, 0.0), year)   # a drift: the catalogue is rebuilt
	g._ensure_star_index()
	check(SM.catalogue_version() != v0, "the drift rebuilt the catalogue")
	check(is_same(g._star_list, SM.all_stars()), "and the index reads the rebuilt one")
	check(g._cluster_index.has("__sentinel__"), "without re-indexing sixteen thousand clusters")
	g._cluster_index_patch = -1
	g._ensure_star_index()
	check(not g._cluster_index.has("__sentinel__"), "a forced rebuild does re-index them")
	SM.set_sky_frame(Vector3.ZERO, year)
	SM.all_stars()

	# ── The sky, re-dated ──
	var names0: Array = _names(SM.all_stars())
	var v1: int = SM.catalogue_version()
	SM.set_sky_frame(Vector3.ZERO, year + 5.0e6)       # far past a year step
	SM.all_stars()
	check(SM.catalogue_version() == v1, "a year step with Sol at home rebuilds nothing")
	SM._stars_dirty = true                              # and rebuilding anyway changes nothing
	check(_names(SM.all_stars()) == names0, "because the year cannot change the catalogue there")
	var v2: int = SM.catalogue_version()
	SM.set_sky_frame(Vector3(40.0, 0.0, 0.0), year + 5.0e6)
	SM.all_stars()
	check(SM.catalogue_version() != v2, "a drift still rebuilds it")
	SM.set_sky_frame(Vector3.ZERO, year)
	SM.all_stars()

	# ── Conquest bookkeeping ──
	var keep: Dictionary = {"star_polity": g.star_polity, "star_factions": g.star_factions,
		"_factions": g._factions, "_alien_since": g._alien_since,
		"_detected_aliens": g._detected_aliens}
	var t1: Array = _war(g, [S2], [S2])
	check(str(g.star_polity.get(S2, "")) == "A", "the raiders take the farmers' only system")
	check(t1 == ["The Farmers is gone"], "and that ends them: %s" % str(t1))
	var t2: Array = _war(g, [S2, S3], [S2, S3])
	check(str(g.star_polity.get(S2, "")) == "A" and str(g.star_polity.get(S3, "")) == "A",
		"both of two systems fall in one call")
	check(t2 == ["A system changes hands", "The Farmers is gone"],
		"the first leaves them one, the second ends them: %s" % str(t2))
	var t3: Array = _war(g, [S2, S3], [S2])
	check(str(g.star_polity.get(S3, "")) == "B", "an emptied system is not attacked")
	check(t3 == ["The Farmers is gone"], "and does not keep them alive: %s" % str(t3))
	for k: String in keep:
		g.set(k, keep[k])

	# ── Civilisation seeding ──
	var field: Dictionary = {}
	for s: Dictionary in SM.all_stars():
		# A home-field star: one of the cell's own, not a curated neighbour.
		if SM._home_field.has(s) and not g.star_factions.has(str(s["name"])):
			field = s
			break
	check(not field.is_empty(), "there is an unsettled field star to mark")
	field["civ"] = true
	g._civ_stars_of = []
	g._seed_generated_factions()
	var want: Array = SM.all_stars().filter(func(s: Dictionary) -> bool: return bool(s.get("civ", false)))
	check(_names(g._civ_stars) == _names(want), "the stars walked are the civilisation stars, in order")
	check(g.star_factions.has(str(field["name"])), "and the marked one is settled")
	field["civ"] = false

	print("FAILS: %d" % fails)
	quit()
