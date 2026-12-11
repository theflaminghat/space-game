"""
Low-poly, low-palette Chandra X-ray Observatory, built procedurally in Blender.

Run (headless):
    blender -b --factory-startup -P build_chandra.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    chandra_lowpoly.blend   scene with model, lights, camera
    chandra_lowpoly.glb     model only (for game engines)
    renders/*.png           preview renders

Axes: +X = telescope boresight (aperture end), +Y = solar-array span, +Z = up.
1 Blender unit = 1 m (real Chandra: ~13.8 m long with sunshade open, ~19.5 m array span).
"""
import bpy, bmesh, math, os, random, sys
from math import pi, sin, cos, radians
from mathutils import Vector, Matrix

# ---------------------------------------------------------------- args
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    if name in argv:
        i = argv.index(name)
        return argv[i + 1] if i + 1 < len(argv) else default
    return default


HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(arg("--out", HERE))
ENGINE = (arg("--engine", "EEVEE") or "EEVEE").upper()
RENDER = "--no-render" not in argv
os.makedirs(OUT, exist_ok=True)

rng = random.Random(1999)  # launch year -> deterministic foil crinkles

# ---------------------------------------------------------------- palette (5 colours)
PALETTE = [  # name, sRGB hex, roughness
    ("Foil",  "#C8CDD6", 0.30),   # silver MLI blankets
    ("Gold",  "#EBBE4C", 0.30),   # gold kapton + array trusses
    ("Panel", "#344C7E", 0.30),   # solar cells
    ("Dark",  "#3A3F4B", 0.35),   # frames, sunshade door, apertures
    ("White", "#EEEDE6", 0.65),   # ISIM / electronics boxes
]
METALLIC = {"Foil": 0.65, "Gold": 0.55, "Dark": 0.6}   # polished metal; the rest is matte paint
FOIL, GOLD, PANEL, DARK, WHITE = range(len(PALETTE))


def srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_lin(h):
    h = h.lstrip("#")
    return tuple(srgb_to_lin(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4))


# ---------------------------------------------------------------- scene reset
for ob in list(bpy.data.objects):
    bpy.data.objects.remove(ob, do_unlink=True)
for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.lights, bpy.data.cameras):
    for block in list(coll):
        coll.remove(block)

scene = bpy.context.scene
COL = bpy.data.collections.new("Chandra")
scene.collection.children.link(COL)


def make_material(name, hexcol, rough):
    m = bpy.data.materials.new(name)
    rgb = hex_lin(hexcol)
    m.diffuse_color = (*rgb, 1.0)
    m.roughness = rough
    if m.node_tree is None:
        try:
            m.use_nodes = True
        except Exception:
            pass
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None) \
            or nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = METALLIC.get(name, 0.0)
    if "Specular IOR Level" in bsdf.inputs:          # matte, low-poly friendly
        bsdf.inputs["Specular IOR Level"].default_value = 0.2
    return m


MATS = [make_material(n, h, r) for n, h, r in PALETTE]


# ---------------------------------------------------------------- mesh helpers
class Part:
    """Accumulates flat-shaded low-poly geometry into one bmesh."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()

    def _mat(self, verts, idx):
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = idx

    def box(self, center, size, mat):
        M = Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0))
        r = bmesh.ops.create_cube(self.bm, size=1.0, matrix=M)
        self._mat(r["verts"], mat)

    def bar(self, p0, p1, w, mat):
        """Square-section strut from p0 to p1."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        rot = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        M = Matrix.Translation((p0 + p1) / 2) @ rot @ Matrix.Diagonal((w, w, d.length, 1.0))
        r = bmesh.ops.create_cube(self.bm, size=1.0, matrix=M)
        self._mat(r["verts"], mat)

    def _ring_on_axis(self, base, axis, r, segs, offset=0.0):
        rot = Vector(axis).to_track_quat("Z", "Y").to_matrix()
        return [self.bm.verts.new(Vector(base) + rot @ Vector((r * cos(offset + 2 * pi * s / segs),
                                                                r * sin(offset + 2 * pi * s / segs), 0)))
                for s in range(segs)]

    def cyl(self, p0, p1, r, segs, mat):
        p0, p1 = Vector(p0), Vector(p1)
        a = self._ring_on_axis(p0, p1 - p0, r, segs)
        b = self._ring_on_axis(p1, p1 - p0, r, segs)
        fs = [self.bm.faces.new(b), self.bm.faces.new(list(reversed(a)))]
        for s in range(segs):
            t = (s + 1) % segs
            fs.append(self.bm.faces.new((a[s], a[t], b[t], b[s])))
        for f in fs:
            f.material_index = mat

    def cone(self, base, tip, r, segs, mat):
        base, tip = Vector(base), Vector(tip)
        ring = self._ring_on_axis(base, tip - base, r, segs)
        t = self.bm.verts.new(tip)
        fs = [self.bm.faces.new(list(reversed(ring)))]
        for s in range(segs):
            fs.append(self.bm.faces.new((ring[s], ring[(s + 1) % segs], t)))
        for f in fs:
            f.material_index = mat

    def loft_x(self, stations, segs, mat=None, offset=None, jitter=0.0,
               center=(0.0, 0.0), mat_fn=None):
        """Ring-loft along +X through (x, radius) stations, capped both ends.
        jitter > 0 crinkles the interior rings (foil look) and triangulates."""
        if offset is None:
            offset = pi / segs  # puts a flat face on +Y / top / bottom
        cy, cz = center
        rings, n = [], len(stations)
        for i, (x, r) in enumerate(stations):
            inner = 0 < i < n - 1
            ring = []
            for s in range(segs):
                a = offset + 2 * pi * s / segs
                rr = r + (rng.uniform(-jitter, jitter) if inner else 0.0)
                xx = x + (rng.uniform(-jitter, jitter) * 1.6 if inner else 0.0)
                ring.append(self.bm.verts.new((xx, cy + rr * cos(a), cz + rr * sin(a))))
            rings.append(ring)
        faces = []
        for i in range(n - 1):
            A, B = rings[i], rings[i + 1]
            for s in range(segs):
                t = (s + 1) % segs
                faces.append(self.bm.faces.new((A[s], A[t], B[t], B[s])))
        faces.append(self.bm.faces.new(list(reversed(rings[0]))))
        faces.append(self.bm.faces.new(rings[-1]))
        for f in faces:
            f.normal_update()
            f.material_index = mat_fn(f) if mat_fn else mat
        if jitter > 0:
            bmesh.ops.triangulate(self.bm, faces=[f for f in faces if len(f.verts) == 4])

    def annulus_x(self, x0, x1, r_in, r_out, segs, mat, offset=None, center=(0.0, 0.0)):
        """Flat ring (washer) facing +X. segs=3 gives a triangle outline."""
        if offset is None:
            offset = pi / segs
        cy, cz = center

        def ring(x, r):
            return [self.bm.verts.new((x, cy + r * cos(offset + 2 * pi * s / segs),
                                       cz + r * sin(offset + 2 * pi * s / segs))) for s in range(segs)]
        o0, o1, i0, i1 = ring(x0, r_out), ring(x1, r_out), ring(x0, r_in), ring(x1, r_in)
        for s in range(segs):
            t = (s + 1) % segs
            for quad in ((o0[s], o0[t], o1[t], o1[s]), (i0[s], i1[s], i1[t], i0[t]),
                         (o1[s], o1[t], i1[t], i1[s]), (o0[s], i0[s], i0[t], o0[t])):
                self.bm.faces.new(quad).material_index = mat

    def prism_x(self, pts_yz, x0, x1, mat):
        """Extrude a polygon (CCW seen from +X: y right, z up) along X."""
        a = [self.bm.verts.new((x0, y, z)) for y, z in pts_yz]
        b = [self.bm.verts.new((x1, y, z)) for y, z in pts_yz]
        fs = [self.bm.faces.new(b), self.bm.faces.new(list(reversed(a)))]
        for s in range(len(a)):
            t = (s + 1) % len(a)
            fs.append(self.bm.faces.new((a[s], a[t], b[t], b[s])))
        for f in fs:
            f.material_index = mat

    def quad_x(self, x, y0, y1, z0, z1, facing, mat):
        """Single quad in a YZ plane facing +X (facing=1) or -X (facing=-1)."""
        ya, yb = sorted((y0, y1))
        za, zb = sorted((z0, z1))
        vs = [self.bm.verts.new(p) for p in ((x, ya, za), (x, yb, za), (x, yb, zb), (x, ya, zb))]
        if facing < 0:
            vs.reverse()
        self.bm.faces.new(vs).material_index = mat


MODEL_OBJECTS = []


def finish(part, parent, location=(0, 0, 0), rotation=(0, 0, 0)):
    bm = part.bm
    used = sorted({f.material_index for f in bm.faces})
    remap = {o: i for i, o in enumerate(used)}
    for f in bm.faces:
        f.material_index = remap[f.material_index]
    bm.normal_update()
    me = bpy.data.meshes.new(part.name)
    bm.to_mesh(me)
    bm.free()
    for o in used:
        me.materials.append(MATS[o])
    for p in me.polygons:
        p.use_smooth = False
    ob = bpy.data.objects.new(part.name, me)
    COL.objects.link(ob)
    ob.parent = parent
    ob.location = location
    ob.rotation_euler = rotation
    MODEL_OBJECTS.append(ob)
    return ob


# ---------------------------------------------------------------- dimensions (m)
BUS_R = 2.1                       # octagonal spacecraft bus, circumradius
BUS_AP = BUS_R * cos(pi / 8)      # apothem (~1.94)
BUS_X0, BUS_X1 = 0.0, 2.1
DRUM_R, DRUM_X1 = 1.25, 2.1 + 0.55      # forward drum carrying the aperture
TUBE_R, TUBE_X0 = 1.0, -8.6       # optical bench
ISIM_X0 = TUBE_X0 - 1.0           # science instrument module
WING_X = 1.05                     # solar wings mount on the bus sides
DOOR_R, DOOR_OPEN = 1.5, 105.0    # sunshade door radius, opening angle (deg)

root = bpy.data.objects.new("Chandra", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 2.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- optical bench tube
tube = Part("OpticalBench")
tube.loft_x([(TUBE_X0, TUBE_R), (BUS_X0 + 0.1, TUBE_R)], 8, FOIL)                       # straight shaft
tube.loft_x([(TUBE_X0 - 0.02, TUBE_R + 0.07), (TUBE_X0 + 0.65, TUBE_R + 0.07)], 8, GOLD)  # aft collar
finish(tube, root)

# ---------------------------------------------------------------- ISIM (aft end)
isim = Part("ISIM")
isim.box((ISIM_X0 + 0.5, 0, 0.0), (1.0, 1.7, 1.7), WHITE)
isim.box((ISIM_X0 + 0.55, -0.1, 0.98), (0.7, 0.9, 0.26), GOLD)
isim.loft_x([(ISIM_X0 - 0.35, 0.6), (ISIM_X0, 0.6)], 6, DARK)   # aft hex structure
finish(isim, root)

# ---------------------------------------------------------------- spacecraft bus + forward drum
bus = Part("Spacecraft")


def bus_mat(f):
    n = f.normal
    if abs(n.x) > 0.9 or n.z > 0.3:
        return FOIL                # top and end caps: silver blankets
    return GOLD                    # sides and belly: gold


bus.loft_x([(BUS_X0, BUS_R), (BUS_X1, BUS_R)], 8, mat_fn=bus_mat)
bus.cyl((BUS_X1 - 0.8, -0.5, BUS_AP + 0.2), (BUS_X1 + 0.15, -0.5, BUS_AP + 0.2), 0.2, 6, DARK)   # aspect camera
mast_top, mast_bot = (1.3, 0.15, -BUS_AP), (1.3, 0.15, -BUS_AP - 1.1)
bus.cyl(mast_top, mast_bot, 0.04, 4, GOLD)                                     # low-gain mast
bus.cone(mast_bot, (1.3, 0.15, -BUS_AP - 1.45), 0.1, 4, FOIL)

bus.loft_x([(BUS_X1, DRUM_R), (DRUM_X1, DRUM_R)], 12, FOIL)                    # forward drum
F = DRUM_X1
bus.annulus_x(F, F + 0.03, 0.92, 1.0, 12, DARK)                                # aperture ring
bus.loft_x([(F, 0.5), (F + 0.04, 0.5)], 8, GOLD)                               # gold centre
bus.annulus_x(F + 0.04, F + 0.06, 0.2, 0.33, 3, DARK, offset=-pi / 2)          # triangle outline
finish(bus, root)

# ---------------------------------------------------------------- sunshade door (origin = hinge)
door = Part("SunshadeDoor")
door.loft_x([(0.0, DOOR_R), (0.07, DOOR_R)], 12, DARK, center=(0, -DOOR_R))
finish(door, root, location=(F + 0.08, 0, DRUM_R + 0.12),
       rotation=(0, -radians(DOOR_OPEN), 0))

# ---------------------------------------------------------------- solar array wings
PW, PH, GAP, PT = 2.2, 2.3, 0.12, 0.06     # panel width (Y), height (Z), gap, thickness
TRUSS = 1.1


def build_wing(name, s):
    w = Part(name)
    w.box((0, s * 0.06, 0), (0.3, 0.12, 0.3), GOLD)                            # root fitting
    w.bar((0, 0, 0), (0, s * TRUSS, 0.75), 0.08, GOLD)                         # triangular truss
    w.bar((0, 0, 0), (0, s * TRUSS, -0.75), 0.08, GOLD)
    w.bar((0, s * TRUSS, -0.8), (0, s * TRUSS, 0.8), 0.08, GOLD)
    y = TRUSS + 0.04
    m = 0.08                                                                    # frame margin
    for i in range(3):
        y0, y1 = y, y + PW
        w.box((0, s * (y0 + y1) / 2, 0), (PT, PW, PH), DARK)                   # panel frame
        for facing in (1, -1):                                                 # one cell face per side
            w.quad_x(facing * (PT / 2 + 0.004), s * (y0 + m), s * (y1 - m),
                     -PH / 2 + m, PH / 2 - m, facing, PANEL)
        y = y1 + GAP
    return w


finish(build_wing("SolarArray_L", -1), root, location=(WING_X, -BUS_AP, 0))
finish(build_wing("SolarArray_R", +1), root, location=(WING_X, BUS_AP, 0))

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[chandra] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "chandra_lowpoly.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[chandra] wrote {glb_path}")

# ---------------------------------------------------------------- lighting / world
world = bpy.data.worlds.new("Space")
scene.world = world
if world.node_tree is None:
    try:
        world.use_nodes = True
    except Exception:
        pass
wn = world.node_tree.nodes
wn.clear()
bg_cam = wn.new("ShaderNodeBackground")
bg_cam.inputs["Color"].default_value = (*hex_lin("#121726"), 1)
bg_amb = wn.new("ShaderNodeBackground")
# ambient light: darker below, lighter above, so metal faces shade by the way they face
amb_dir = wn.new("ShaderNodeTexCoord")
amb_z = wn.new("ShaderNodeSeparateXYZ")
amb_fac = wn.new("ShaderNodeMapRange")
amb_fac.inputs["From Min"].default_value = -1.0
amb_ramp = wn.new("ShaderNodeValToRGB")
amb_el = amb_ramp.color_ramp.elements
amb_el[0].position, amb_el[0].color = 0.0, (*hex_lin("#4A5266"), 1)
amb_el[1].position, amb_el[1].color = 1.0, (*hex_lin("#F2EEE4"), 1)
amb_el.new(0.5).color = (*hex_lin("#9AA6BF"), 1)
world.node_tree.links.new(amb_dir.outputs["Generated"], amb_z.inputs[0])
world.node_tree.links.new(amb_z.outputs["Z"], amb_fac.inputs["Value"])
world.node_tree.links.new(amb_fac.outputs["Result"], amb_ramp.inputs["Fac"])
world.node_tree.links.new(amb_ramp.outputs["Color"], bg_amb.inputs["Color"])
bg_amb.inputs["Strength"].default_value = 0.7
lp = wn.new("ShaderNodeLightPath")
mix = wn.new("ShaderNodeMixShader")
wout = wn.new("ShaderNodeOutputWorld")
wl = world.node_tree.links
wl.new(lp.outputs["Is Camera Ray"], mix.inputs[0])
wl.new(bg_amb.outputs[0], mix.inputs[1])
wl.new(bg_cam.outputs[0], mix.inputs[2])
wl.new(mix.outputs[0], wout.inputs["Surface"])


def look_at(ob, target):
    ob.rotation_euler = (Vector(target) - ob.location).to_track_quat("-Z", "Y").to_euler()


def add_sun(name, pos, energy, color, angle=2.0):
    ld = bpy.data.lights.new(name, type="SUN")
    ld.energy = energy
    ld.color = color
    ld.angle = radians(angle)
    ob = bpy.data.objects.new(name, ld)
    scene.collection.objects.link(ob)
    ob.location = pos
    look_at(ob, (0, 0, 0))
    return ob


add_sun("Key", (10, -9, 12), 4.0, (1.0, 0.97, 0.92))
add_sun("Rim", (-10, 12, 3), 1.0, (0.65, 0.75, 1.0))

cam_data = bpy.data.cameras.new("Camera")
cam_data.clip_end = 300
cam = bpy.data.objects.new("Camera", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

VIEWS = {  # name: (target, azimuth deg from +X toward -Y, elevation deg, distance, lens mm)
    "hero":      ((-2.0, 0, 0.3), 35, -12, 23, 35),
    "rear_high": ((-2.0, 0, 0.0), 140, 28, 30, 35),
    "side":      ((-2.5, 0, 0.0), 90, 6, 30, 35),
    "front":     ((0.0, 0, 0.0), 8, 4, 26, 35),
}


def place_camera(target, az, el, dist, lens):
    az, el = radians(az), radians(el)
    T = Vector(target)
    cam.location = T + dist * Vector((cos(el) * cos(az), -cos(el) * sin(az), sin(el)))
    look_at(cam, T)
    cam_data.lens = lens


place_camera(*VIEWS["hero"])

# ---------------------------------------------------------------- render settings
r = scene.render
r.resolution_x, r.resolution_y, r.resolution_percentage = 1600, 900, 100
r.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "Standard"
scene.view_settings.look = "None"


def set_engine(name):
    if name == "CYCLES":
        r.engine = "CYCLES"
        scene.cycles.samples = 48
        scene.cycles.use_denoising = True
        scene.cycles.device = "CPU"
        return "CYCLES"
    for e in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            r.engine = e
            scene.eevee.taa_render_samples = 64
            return e
        except TypeError:
            continue
    raise RuntimeError("no Eevee engine found")


used_engine = set_engine(ENGINE)
print(f"[chandra] engine={used_engine}")

blend_path = os.path.join(OUT, "chandra_lowpoly.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[chandra] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"chandra_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[chandra] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
