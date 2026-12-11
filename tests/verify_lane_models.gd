extends SceneTree

## The lanes that draw a MODELLED mesh instead of a placeholder primitive, and the contract
## those models have to meet.  Twenty-one: every lane in INFRA_LANES, with no primitive stand-ins
## left anywhere in the band.
##
## It was twenty-one once before, and then twenty.  The Shkadov Mirror had the innermost lane and
## a model of its own, and has neither now: there is one of it, it stands on the photosphere, and
## it is built as a plain spherical cap in planet.gd rather than loaded.  Its clearances are in
## verify_infra_band and its geometry in verify_shkadov.  The Orbital Compute Core made it
## twenty-one again, outermost.
##
## None of these constraints is visible from looking at the model, which is why they are
## pinned here rather than left to whoever next opens Blender:
##
##   ONE SURFACE, NO TEXTURE - for a model built by tools/build_models.sh.  The lane sets
##       mmi.material_override, which replaces every surface's material.  A second surface would
##       render identically to the first, so an exporter that split the mesh by material would
##       cost draw calls for nothing.
##   OR ITS OWN MATERIALS - for a model in planet.gd's LANE_MODEL_IMPORT, exported straight from
##       Blender with flat named materials and no maps.  Merged on load into a surface per
##       material; the lane lays NO override over it, because its materials are its colour.
##       Turned, centred and scaled on load, so it meets the same size and axis rules below.
##   UVs - the override's albedo_texture is sampled with them.  A mesh without UVs reads as
##       flat colour.  (Not for a model with its own materials: they are flat colour.)
##   COLOUR FROM THE MAP, LIGHT FROM THE SUN - the maps carry the hardware's own colour, so
##       albedo_color stays WHITE (it MULTIPLIES through the texture, and tinting a blue
##       solar panel amber gives mud), and there is NO emission at all: everything in the
##       system is lit by the sun and a structure on the night side is black.  Both halves
##       have been wrong, in sequence.  The lane's grouping colour used to live in the
##       emission, and because emission without a texture floods every texel equally it was
##       the only colour left - a laser dish came out uniformly pink whatever its map said.
##       Routing that emission through the map fixed the colour and left the real problem,
##       which was that nothing on screen was ever actually dark.
##   SIZE - the lanes sit 0.04 apart in radius around a body.  Much over ~0.3 units and a
##       hull reaches into its neighbours; the box these replaced was 0.18.
##   RADIAL AXIS IS +Y - _update_infra() builds Basis(t1, radial, t2), so each model's +Y
##       points away from the body.  The glTF export relies on Blender's +Z mapping to it.
##
## Checked against the SUN, not a planet: it is not Type.ROCKY, so it is the one body that
## gets every lane including the "ground" ones, and the storage ring is a ground structure
## anywhere there is ground to stand on.
##
## The fallbacks are deliberately NOT exercised: a run where a .glb or .png failed to import
## should fail this test rather than quietly pass on a box and a checker.

const MODELS := [
	{
		"type": "Orbital Compute Core", "kind": "compute_core",
		"model": "res://orbital_compute_core.glb", "texture": "", "own": true,
		# Compute modules stacked up the radial axis between two solar wings five times their
		# height: the wings make it far wider across than deep.
		"y_is": "shallow",
	},
	{
		"type": "Orbital Vault", "kind": "depot",
		"model": "res://orbital_depot.glb", "texture": "", "own": true,
		# A spine of cargo containers: it runs along the radial axis, docking node outward.
		"y_is": "long",
	},
	{
		"type": "Orbital Battery", "kind": "battery",
		"model": "res://orbital_battery.glb", "texture": "", "own": true,
		# Eight long cells in two layers stacked up the radial axis, the dish underneath: a tower.
		"y_is": "long",
	},
	{
		"type": "Core Mixing Array", "kind": "core_mixer",
		"model": "res://stellar_mixing_array.glb", "texture": "", "own": true,
		# Six lances through a sunshade, a hydrogen tank and two fins behind it: it reaches along
		# the radial axis, lances at the star.
		"y_is": "long",
		"tip": ["White", 1, "its tank and fins trail outward, in the shade's shadow"],
	},
	{
		"type": "Microwave Uplink", "kind": "uplink",
		"model": "res://models/orbital_uplink.glb",
		"texture": "res://models/orbital_uplink_albedo.png",
		# A flat emitter face on a short mast: broader across than deep.
		"y_is": "shallow",
	},
	{
		"type": "Orbital Construction Station", "kind": "station",
		"model": "res://models/orbital_construction_station.glb",
		"texture": "res://models/orbital_construction_station_albedo.png",
		# A keel with dock hoops stacked up it: it runs along the radial axis.
		"y_is": "long",
	},
	{
		"type": "Orbital Habitat", "kind": "habitat",
		"model": "res://orbital_habitat.glb", "texture": "", "own": true,
		# A spun ring with its spin axis radial: wider across than it is deep.
		"y_is": "shallow",
	},
	{
		"type": "Orbital Laser", "kind": "laser",
		"model": "res://orbital_laser.glb", "texture": "", "own": true,
		# A gun aimed outward: its barrel runs along the radial axis, its arrays across it.
		"y_is": "upright",
		# No red emitter now (the beam is dropped): the dark muzzle, lens and prongs mark the gun end.
		"tip": ["Dark", 1, "its dark muzzle is the outer end, the barrel aimed outward"],
	},
	{
		"type": "Orbital Power Grid", "kind": "grid",
		"model": "res://models/orbital_power_grid.glb",
		"texture": "res://models/orbital_power_grid_albedo.png",
		# A rectenna face with dishes over it: broader across than deep.
		"y_is": "shallow",
	},
	{
		"type": "Orbital Radiator Array", "kind": "radiator",
		"model": "res://models/orbital_radiator_array.glb",
		"texture": "res://models/orbital_radiator_array_albedo.png",
		# Fins on a spine, and the spine runs along the radial axis.
		"y_is": "long",
	},
	{
		"type": "Orbital Rectenna", "kind": "rectenna",
		"model": "res://orbital_rectenna.glb", "texture": "", "own": true,
		# A hexagonal receiving face on a short boom: wider across than deep.
		"y_is": "shallow",
		"tip": ["White", 1, "its receiving face looks out, its output boom at the body it powers"],
	},
	{
		"type": "Orbital Ring Store", "kind": "ring_store",
		"model": "res://models/orbital_ring_store.glb",
		"texture": "res://models/orbital_ring_store_albedo.png",
		# A bare hoop: it lies across the radial axis, like the storage ring it must not be
		# mistaken for.
		"y_is": "flat",
	},
	{
		"type": "Power Relay Satellite", "kind": "relay",
		"model": "res://models/orbital_relay_sat.glb",
		"texture": "res://models/orbital_relay_sat_albedo.png",
		# A deck with a mirror canted over it: a platform, not a spire.
		"y_is": "shallow",
	},
	{
		"type": "Space Telescope", "kind": "telescope",
		"model": "res://chandra_lowpoly.glb", "texture": "", "own": true,
		# An optical bench along the radial axis, its arrays across it.
		"y_is": "upright",
		# The tube reaches out from the body, its white instrument end outermost: the tube is
		# what reads as where a telescope points.
		"tip": ["White", 1, "its tube reaches out, the instrument end outermost"],
	},
	{
		"type": "Swarm Relay Network", "kind": "swarm_relay",
		"model": "res://models/orbital_swarm_relay.glb",
		"texture": "res://models/orbital_swarm_relay_albedo.png",
		# Apertures strung along a tether: the most elongated thing in the band.
		"y_is": "long",
	},
	{
		"type": "Star Lifter", "kind": "lifter",
		"model": "res://stellar_lifter.glb", "texture": "", "own": true,
		# A spar with a funnel at one end: it runs along the radial axis.
		"y_is": "long",
		# The glowing coils are at the funnel, and the funnel points at the star.
		"glow_at": -1,
	},
	{
		"type": "Superconducting Storage Ring", "kind": "sc_ring",
		"model": "res://models/orbital_storage_ring.glb",
		"texture": "res://models/orbital_storage_ring_albedo.png",
		# A ring: it lies in the plane across the radial axis, so it is seen face-on.
		"y_is": "flat",
	},
	{
		"type": "Stellar Rectenna Grid", "kind": "rect_grid",
		"model": "res://models/orbital_rectenna_grid.glb",
		"texture": "res://models/orbital_rectenna_grid_albedo.png",
		"y_is": "flat",
	},
	{
		"type": "Sunshade Constellation", "kind": "sunshade",
		"model": "res://models/orbital_sunshade.glb",
		"texture": "res://models/orbital_sunshade_albedo.png",
		"y_is": "flat",
	},
	{
		"type": "Thermal Radiator", "kind": "thermal",
		"model": "res://thermal_radiator.glb", "texture": "", "own": true,
		# A sunshade with four fins trailing behind it: it runs along the radial axis.
		"y_is": "long",
		"tip": ["White", 1, "its fins trail outward, in the sunshade's shadow"],
	},
]

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var P = load("res://planet.gd")

	# Every lane's mesh kind must be one something actually handles.
	#
	# _infra_mesh() ends in a `_:` branch returning a plain box, so a kind nobody implements
	# does not error - it silently draws a box, which looks enough like real infrastructure
	# that it could sit there for a long time unnoticed.  This is the check that makes a typo
	# or a retired primitive loud, and it is why the cylinder, the torus and the rod could be
	# deleted at all: the lanes that used them are named below, so a removal cannot pass quietly.
	#
	# PRIMITIVES is empty, and that is the point: every lane in the table now names a model,
	# so anything NOT in LANE_MODELS is a mistake.  The list stays rather than being folded
	# into the LANE_MODELS test, because a future lane may legitimately want a primitive
	# again - and if one does, adding it here should be a deliberate line in a diff.
	const PRIMITIVES: Array[String] = []
	for spec: Dictionary in P.INFRA_LANES:
		var kind: String = str(spec["mesh"])
		check(P.LANE_MODELS.has(kind) or PRIMITIVES.has(kind),
			"%s asks for a mesh kind something implements: \"%s\"" % [str(spec["type"]), kind])

	# The primitives whose last users were given models and which were then deleted - and
	# "shkadov", which went the other way: the mirror gave its model up for a surface built in
	# planet.gd, so a lane asking for it again would be drawing satellite hardware the width of
	# a star.
	for gone: String in ["cyl", "dish", "flat", "ring", "rod", "shkadov"]:
		var users: Array[String] = []
		for spec: Dictionary in P.INFRA_LANES:
			if str(spec["mesh"]) == gone:
				users.append(str(spec["type"]))
		check(users.is_empty(),
			"the retired \"%s\" mesh kind has no lanes left asking for it: %s"
				% [gone, str(users)])
	# And "shkadov" is gone from LANE_MODELS itself, not merely unused by a lane: the model is
	# still on disk and would load, so leaving the entry would let a lane take it back silently.
	check(not P.LANE_MODELS.has("shkadov"),
		"the mirror's model is retired from LANE_MODELS, not just unused")

	var meshes := {}
	var textures := {}

	for entry: Dictionary in MODELS:
		var what: String = str(entry["type"])
		var kind: String = str(entry["kind"])

		var spec: Dictionary = {}
		for s: Dictionary in P.INFRA_LANES:
			if str(s["type"]) == what:
				spec = s
		check(not spec.is_empty(), "%s has a lane at all" % what)
		if spec.is_empty():
			continue
		check(str(spec["mesh"]) == kind,
			"%s asks for its model, not a primitive: got %s" % [what, str(spec["mesh"])])
		check(str(spec.get("texture", "")) == str(entry["texture"]),
			"%s names its baked map: got %s" % [what, str(spec.get("texture", "(none)"))])
		check(ResourceLoader.exists(str(entry["model"])),
			"%s is imported (run Godot once on a fresh checkout)" % str(entry["model"]))

		# ── Mesh ──────────────────────────────────────────────────────────────────────────
		var mesh: Mesh = P._model_mesh(kind)
		check(mesh != null, "%s: a mesh came back" % what)
		if mesh == null:
			continue
		meshes[kind] = mesh
		check(not (mesh is BoxMesh), "%s: got the model, not its box fallback" % what)
		var own: bool = bool(entry.get("own", false))
		check(own == P.LANE_MODEL_IMPORT.has(kind),
			"%s: planet.gd agrees whether it brings its own materials" % what)
		var arrays: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if own:
			# A surface per material, each its own colour, none of them lit from within.
			check(mesh.get_surface_count() > 1,
				"%s: a surface per material: %d" % [what, mesh.get_surface_count()])
			var spread: float = 0.0
			for i in range(mesh.get_surface_count()):
				var om := mesh.surface_get_material(i) as StandardMaterial3D
				check(om != null, "%s: surface %d has a material" % [what, i])
				if om == null:
					continue
				check(not om.emission_enabled and om.emission_energy_multiplier == 0.0,
					"%s: surface %d (%s) does not light itself" % [what, i, om.resource_name])
				check(om.albedo_texture == null, "%s: surface %d is flat colour" % [what, i])
				var c: Color = om.albedo_color
				spread = maxf(spread, maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)))
			check(spread > 0.04, "%s: its materials carry colour, not only grey: %.3f" % [what, spread])
			# Which way it faces: where its glowing material — now unlit, but still red or
			# purple — ended up along the radial axis.
			if entry.has("glow_at"):
				var gy: float = 0.0
				var found: bool = false
				for i in range(mesh.get_surface_count()):
					var gm := mesh.surface_get_material(i) as StandardMaterial3D
					if gm == null or gm.resource_name != "Glow":
						continue
					found = true
					for v: Vector3 in (mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
						gy += v.y
				check(found and signf(gy) == float(entry["glow_at"]),
					"%s: its %s end faces %s" % [what, "emitting" if int(entry["glow_at"]) > 0 else "intake",
						"outward" if int(entry["glow_at"]) > 0 else "the body it orbits"])
			# Likewise a material that marks one end, for a model with no glow to go by.
			if entry.has("tip"):
				var tip: Array = entry["tip"]
				var ty: float = 0.0
				var tn: int = 0
				for i in range(mesh.get_surface_count()):
					var tm := mesh.surface_get_material(i) as StandardMaterial3D
					if tm == null or tm.resource_name != str(tip[0]):
						continue
					for v: Vector3 in (mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
						ty += v.y
						tn += 1
				check(tn > 0 and signf(ty) == float(tip[1]), "%s: %s" % [what, tip[2]])
		else:
			check(mesh.get_surface_count() == 1,
				"%s: one surface, because material_override replaces them all: %d"
					% [what, mesh.get_surface_count()])
			var uvs = arrays[Mesh.ARRAY_TEX_UV]
			check(uvs != null and uvs.size() == verts.size(),
				"%s: every vertex is unwrapped" % what)

		# The .glb carries no materials, but Godot's glTF importer synthesises a default
		# StandardMaterial3D for a surface that has none.  So the assertion is not "no
		# material", it is "nothing authored that anyone could expect to see".
		for i in range(mesh.get_surface_count() if not own else 0):
			var sm: Material = mesh.surface_get_material(i)
			if sm == null:
				continue
			var std_m := sm as StandardMaterial3D
			check(std_m != null, "%s: surface %d carries only the importer's default" % [what, i])
			if std_m != null:
				check(std_m.albedo_texture == null,
					"%s: surface %d brings no texture — the lane supplies it" % [what, i])

		var aabb: AABB = mesh.get_aabb()
		var size: Vector3 = aabb.size
		check(size.length() > 0.0, "%s: non-degenerate bounds" % what)
		var longest: float = maxf(size.x, maxf(size.y, size.z))
		check(longest < 0.34,
			"%s: stays inside the envelope its neighbours leave it: longest %.3f"
				% [what, longest])
		check(aabb.get_center().length() < 0.02,
			"%s: origin-centred, so it rides its lane radius: %.3f off"
				% [what, aabb.get_center().length()])

		match str(entry["y_is"]):
			"long":
				check(size.y > size.z,
					"%s: its body runs along +Y, the radial axis: y %.3f vs z %.3f"
						% [what, size.y, size.z])
			"flat":
				check(size.y < size.x * 0.5 and size.y < size.z * 0.5,
					"%s: it lies across +Y, so it is seen face-on: y %.3f vs x %.3f, z %.3f"
						% [what, size.y, size.x, size.z])
			"shallow":
				# Between the two: wider than it is deep, but not a disc.  A bell.
				check(size.y < size.x and size.y < size.z,
					"%s: wider across than it is deep along +Y: y %.3f vs x %.3f, z %.3f"
						% [what, size.y, size.x, size.z])
			"upright":
				# Along the radial axis further than its depth along the orbit, with something
				# — arrays — out to the sides wider still.
				check(size.y > size.x,
					"%s: it stands along +Y deeper than it is thick: y %.3f vs x %.3f"
						% [what, size.y, size.x])

		if own:
			print("%s: %d surfaces, bounds %.3f x %.3f x %.3f" % [
				what, mesh.get_surface_count(), size.x, size.y, size.z])
			continue

		# ── Texture ───────────────────────────────────────────────────────────────────────
		var tpath: String = str(entry["texture"])
		check(ResourceLoader.exists(tpath), "%s is imported" % tpath)
		var tex: Texture2D = P._lane_texture(tpath)
		check(tex != null, "%s: the texture loaded" % what)
		check(tex != P._get_placeholder_tex(),
			"%s: got its baked map, not the checker fallback" % what)
		if tex != null:
			textures[kind] = tex
			var img: Image = tex.get_image()
			if img != null:
				if img.is_compressed():
					img.decompress()
				var worst := 0.0
				# Denser than the 48 this used when it was looking for the ABSENCE of hue:
				# a small part's island is easy to step straight over, and missing one is
				# the difference between "no colour anywhere" and "none where I looked".
				var step: int = maxi(1, img.get_width() / 128)
				for y in range(0, img.get_height(), step):
					for x in range(0, img.get_width(), step):
						var c: Color = img.get_pixel(x, y)
						worst = maxf(worst,
							maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)))
				check(worst > 0.04,
					"%s: the map carries the hardware's own colour, not grey: widest "
						% what + "channel spread %.4f" % worst)
				print("%s: %d verts, bounds %.3f x %.3f x %.3f, tex %dx%d spread %.4f" % [
					what, verts.size(), size.x, size.y, size.z,
					img.get_width(), img.get_height(), worst])

	# ── Normal maps ───────────────────────────────────────────────────────────────────────
	#
	# Baked beside the albedo by the same script, under a naming convention planet.gd
	# relies on.  Not every model has one yet, so this checks the ones that do and says how
	# many that is; a model without simply goes without relief.
	#
	# The sRGB check is the one that matters.  A normal map holds directions, and a texture
	# pipeline that treats it as colour pushes 0.5 to about 0.735 - which lights the model
	# wrongly in a way that looks like bad modelling, not bad colour management.  Nothing
	# about the file or its thumbnail gives it away.
	var with_normals := 0
	for entry: Dictionary in MODELS:
		var nwhat: String = str(entry["type"])
		var npath: String = str(entry["texture"]).replace("_albedo.png", "_normal.png")
		if npath == "" or not ResourceLoader.exists(npath):
			continue
		with_normals += 1
		var ntex: Texture2D = P._lane_normal(str(entry["texture"]))
		check(ntex != null, "%s: its normal map loaded" % nwhat)
		if ntex == null:
			continue
		var nimg: Image = ntex.get_image()
		if nimg == null:
			continue
		if nimg.is_compressed():
			nimg.decompress()
		var sr := 0.0
		var sg := 0.0
		var sb := 0.0
		var spread := 0.0
		var n := 0
		var nstep: int = maxi(1, nimg.get_width() / 48)
		for y in range(0, nimg.get_height(), nstep):
			for x in range(0, nimg.get_width(), nstep):
				var c: Color = nimg.get_pixel(x, y)
				sr += c.r
				sg += c.g
				sb += c.b
				spread = maxf(spread, absf(c.r - 0.5))
				n += 1
		if n == 0:
			continue
		sr /= n
		sg /= n
		sb /= n
		check(absf(sr - 0.5) < 0.06 and absf(sg - 0.5) < 0.06,
			"%s: the normal map is non-colour data — mean R %.3f G %.3f, which would read "
				% [nwhat, sr, sg] + "about 0.735 if sRGB had been applied to it")
		check(sb > 0.90, "%s: normals mostly point out of the surface: mean B %.3f" % [nwhat, sb])
		check(spread > 0.02,
			"%s: the map carries actual relief rather than being flat — a flat tangent-space "
				% nwhat + "map has exactly this mean and tells you nothing: spread %.3f" % spread)

	print("normal maps: %d of %d models" % [with_normals, MODELS.size()])

	# ── What a real body actually builds ──────────────────────────────────────────────────
	#
	# Everything above tests the loaders in isolation.  This is the part that would be
	# noticed if it broke: a body's lane handing its MultiMesh the modelled hull and the
	# baked map rather than a primitive and a checker.
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var sun: Node3D = current_scene.get_node("WorldRoot/Planets/sun")
	check(sun._infra.size() > 0, "the sun built its lanes: %d" % sun._infra.size())

	for entry: Dictionary in MODELS:
		var what: String = str(entry["type"])
		var kind: String = str(entry["kind"])
		var lane: Dictionary = {}
		for l: Dictionary in sun._infra:
			if str(l["type"]) == what:
				lane = l
		check(not lane.is_empty(), "the sun has a %s lane" % what)
		if lane.is_empty():
			continue

		check((lane["mm"] as MultiMesh).mesh == meshes.get(kind),
			"%s: that lane's MultiMesh carries the modelled mesh — the same cached resource, "
				% what + "so every body and lane shares one")
		if bool(entry.get("own", false)):
			check((lane["mmi"] as MultiMeshInstance3D).material_override == null,
				"%s: the lane lays nothing over the model's own materials" % what)
			continue
		var std_m := (lane["mmi"] as MultiMeshInstance3D).material_override as StandardMaterial3D
		check(std_m != null, "%s: the lane has a StandardMaterial3D override" % what)
		if std_m != null:
			check(std_m.albedo_texture == textures.get(kind),
				"%s: the override samples the baked map, shared across bodies" % what)
			var want: Color = Color.BLACK
			for s: Dictionary in P.INFRA_LANES:
				if str(s["type"]) == what:
					want = s["color"]
			check(std_m.albedo_color == Color.WHITE,
				"%s: nothing tints the map — albedo_color is white, not %s, or the "
					% [what, str(std_m.albedo_color)] + "hardware colours would be muddied")
			# NO self-light. Everything in the system is lit by the sun and nothing else, so a
			# structure on the night side of its planet is black — which is what it would be.
			#
			# This has been wrong twice in two different ways, which is why it is asserted at
			# all. It carried the LANE COLOUR as flat emission, and because emission without a
			# texture floods every texel equally that wash was the only colour left: a laser
			# dish came out uniformly pink whatever its map said. Routing the emission through
			# the map fixed the colour and left the real problem — that nothing on screen was
			# ever actually dark.
			check(not std_m.emission_enabled,
				"%s: the structure does not light itself" % what)
			check(std_m.emission_energy_multiplier == 0.0
					or not std_m.emission_enabled,
				"%s: and carries no emission energy" % what)
			var np2: String = str(entry["texture"]).replace("_albedo.png", "_normal.png")
			if ResourceLoader.exists(np2):
				check(std_m.normal_enabled and std_m.normal_texture != null,
					"%s: the lane's override actually uses the baked normal map" % what)

	print("sun: %d lanes" % sun._infra.size())
	print("FAILS: %d" % fails)
	quit()
