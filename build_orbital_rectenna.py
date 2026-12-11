"""
Low-poly orbital rectenna, in the same style as the Chandra / laser / habitat / depot /
battery models. It receives beamed power (microwave or laser) and turns it into electricity.

Run (headless):
    blender -b --factory-startup -P build_orbital_rectenna.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    orbital_rectenna.blend     scene with model, lights, camera
    orbital_rectenna.glb       model only (for game engines)
    renders/rectenna_*.png     preview renders

Layout: a 30 m hexagonal receiving face looks at the beam source (+X): a dark
ground-plane mesh with rows of gold dipole strips inside a silver rim. The white back
doubles as the radiator and is braced by a dark truss. A gold power-conversion hub sits
at the centre of the back, and a boom carries the output node, with a docking port and
two power couplings, where stations or ships draw the power.

Axes: +X = towards the beam source, 1 unit = 1 m.
Separate objects for a game:
    Array        receiving face, dipole rows and rim; origin at the centre of the face
    Structure    back truss, hub, boom, output node and ports
"""
import bpy, bmesh, os, sys
from math import pi, sin, cos, radians
from mathutils import Vector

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

# ---------------------------------------------------------------- palette (same 5 as Chandra)
PALETTE = [  # name, sRGB hex, roughness
    ("Foil",  "#C8CDD6", 0.30),
    ("Gold",  "#EBBE4C", 0.30),
    ("Panel", "#344C7E", 0.30),
    ("Dark",  "#3A3F4B", 0.35),
    ("White", "#EEEDE6", 0.65),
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
COL = bpy.data.collections.new("OrbitalRectenna")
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
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.2
    return m


MATS = [make_material(*p) for p in PALETTE]


# ---------------------------------------------------------------- mesh helpers
class Part:
    """Accumulates flat-shaded low-poly geometry into one bmesh."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()

    def _ring(self, base, axis, r, segs):
        rot = Vector(axis).to_track_quat("Z", "Y").to_matrix()
        return [self.bm.verts.new(Vector(base) + rot @ Vector((r * cos(2 * pi * s / segs),
                                                                r * sin(2 * pi * s / segs), 0)))
                for s in range(segs)]

    def cyl(self, p0, p1, r, segs, mat):
        p0, p1 = Vector(p0), Vector(p1)
        a = self._ring(p0, p1 - p0, r, segs)
        b = self._ring(p1, p1 - p0, r, segs)
        fs = [self.bm.faces.new(b), self.bm.faces.new(list(reversed(a)))]
        for s in range(segs):
            t = (s + 1) % segs
            fs.append(self.bm.faces.new((a[s], a[t], b[t], b[s])))
        for f in fs:
            f.material_index = mat

    def cone(self, base, tip, r, segs, mat):
        base, tip = Vector(base), Vector(tip)
        ring = self._ring(base, tip - base, r, segs)
        t = self.bm.verts.new(tip)
        fs = [self.bm.faces.new(list(reversed(ring)))]
        for s in range(segs):
            fs.append(self.bm.faces.new((ring[s], ring[(s + 1) % segs], t)))
        for f in fs:
            f.material_index = mat

    def prism(self, p0, p1, profile, u, v, mat):
        """Extrude a 2D profile [(pu, pv), ...] (CCW in the u-v plane) from p0 to p1."""
        p0, p1, u, v = Vector(p0), Vector(p1), Vector(u), Vector(v)
        a = [self.bm.verts.new(p0 + pu * u + pv * v) for pu, pv in profile]
        b = [self.bm.verts.new(p1 + pu * u + pv * v) for pu, pv in profile]
        fs = [self.bm.faces.new(b), self.bm.faces.new(list(reversed(a)))]
        for s in range(len(a)):
            t = (s + 1) % len(a)
            fs.append(self.bm.faces.new((a[s], a[t], b[t], b[s])))
        for f in fs:
            f.material_index = mat
        if u.cross(v).dot(p1 - p0) < 0:          # keep normals outward whatever the frame handedness
            bmesh.ops.reverse_faces(self.bm, faces=fs)

    def box(self, lo, hi, mat):
        """Axis-aligned box between corners lo and hi."""
        (x0, y0, z0), (x1, y1, z1) = lo, hi
        cy, cz, hy, hz = (y0 + y1) / 2, (z0 + z1) / 2, (y1 - y0) / 2, (z1 - z0) / 2
        self.prism((x0, cy, cz), (x1, cy, cz), [(-hy, -hz), (hy, -hz), (hy, hz), (-hy, hz)],
                   (0, 1, 0), (0, 0, 1), mat)

    def loft_x(self, stations, segs, mat=None, offset=None, center=(0.0, 0.0), mat_fn=None):
        """Ring-loft along +X through (x, radius) stations, capped both ends."""
        if offset is None:
            offset = pi / segs  # flat face on +Y / top / bottom
        cy, cz = center
        rings = [[self.bm.verts.new((x, cy + r * cos(offset + 2 * pi * s / segs),
                                     cz + r * sin(offset + 2 * pi * s / segs)))
                  for s in range(segs)] for x, r in stations]
        faces = []
        for A, B in zip(rings, rings[1:]):
            for s in range(segs):
                t = (s + 1) % segs
                faces.append(self.bm.faces.new((A[s], A[t], B[t], B[s])))
        faces.append(self.bm.faces.new(list(reversed(rings[0]))))
        faces.append(self.bm.faces.new(rings[-1]))
        for f in faces:
            f.normal_update()
            f.material_index = mat_fn(f) if mat_fn else mat

    def annulus_x(self, x0, x1, r_in, r_out, segs, mat, offset=None):
        """Flat ring (washer) facing +X."""
        if offset is None:
            offset = pi / segs

        def ring(x, r):
            return [self.bm.verts.new((x, r * cos(offset + 2 * pi * s / segs),
                                       r * sin(offset + 2 * pi * s / segs))) for s in range(segs)]
        o0, o1, i0, i1 = ring(x0, r_out), ring(x1, r_out), ring(x0, r_in), ring(x1, r_in)
        for s in range(segs):
            t = (s + 1) % segs
            for quad in ((o0[s], o0[t], o1[t], o1[s]), (i0[s], i1[s], i1[t], i0[t]),
                         (o1[s], o1[t], i1[t], i1[s]), (o0[s], i0[s], i0[t], o0[t])):
                self.bm.faces.new(quad).material_index = mat

    def lathe(self, profile, segs, mats, origin=(0, 0, 0), axis=(1, 0, 0), offset=None):
        """Revolve a closed (height, radius) profile about `axis` through `origin`.

        mats[i] colours the band between profile points i and i+1 (wrapping round).
        A point with radius 0 is a pole: flat discs become one n-gon, slopes a triangle fan.
        Normals are made consistent (outward) afterwards, so the profile direction doesn't matter.
        """
        a = Vector(axis).normalized()
        u = Vector((1, 0, 0)) if abs(a.z) > 0.9 else Vector((0, 1, 0)) if abs(a.x) > 0.9 \
            else Vector((1, 0, 0))
        u = (u - a * u.dot(a)).normalized()
        v = a.cross(u)
        O = Vector(origin)
        if offset is None:
            offset = pi / segs
        rings = []
        for h, r in profile:
            if r < 1e-6:
                rings.append([self.bm.verts.new(O + a * h)])
            else:
                rings.append([self.bm.verts.new(O + a * h + r * (cos(offset + 2 * pi * s / segs) * u +
                                                                  sin(offset + 2 * pi * s / segs) * v))
                              for s in range(segs)])
        faces = []
        n = len(profile)
        for i in range(n):
            j = (i + 1) % n
            A, B = rings[i], rings[j]
            if len(A) == 1 and len(B) == 1:
                continue
            new = []
            if len(A) == 1 or len(B) == 1:
                pole, ring = (A[0], B) if len(A) == 1 else (B[0], A)
                if abs(profile[i][0] - profile[j][0]) < 1e-6:           # flat disc
                    new.append(self.bm.faces.new(ring))
                else:                                                   # cone / dish fan
                    for s in range(segs):
                        new.append(self.bm.faces.new((pole, ring[s], ring[(s + 1) % segs])))
            else:
                for s in range(segs):
                    t = (s + 1) % segs
                    new.append(self.bm.faces.new((A[s], A[t], B[t], B[s])))
            for f in new:
                f.material_index = mats[i]
            faces += new
        for ring in rings:                                              # drop unused poles
            if len(ring) == 1 and not ring[0].link_faces:
                self.bm.verts.remove(ring[0])
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)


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
# A rectenna turns a beamed power (microwave / laser) into electricity. The receiving face
# looks at the beam source (+X): a dark ground-plane mesh carrying rows of gold dipole
# strips, inside a silver rim. Its white back doubles as the radiator. A dark truss braces
# the back, a power-conversion hub sits at the centre, and a short boom carries the output
# node with a docking port and two power couplings at the far end.
FACE_R, FACE_T = 15.0, 0.3                   # hexagon corner radius, thickness
FACE_AP = FACE_R * cos(pi / 6)               # hexagon apothem (centre to a flat side)
ROW_STEP, ROW_W, ROW_H = 1.6, 0.13, 0.35     # dipole rows: spacing, half-width, height above the mesh
RIM_W = 0.5                                  # rim band width (radial), on the front
HUB = (-4.6, -FACE_T + 0.05)                 # power-conversion hub, x range
HUB_R = 2.4
NODE = (-14.2, -11.8)                        # output node, x range
NODE_R = 1.5
NODE_AP = NODE_R * cos(pi / 8)
X_AXIS = Vector((1, 0, 0))
TAN30 = sin(pi / 6) / cos(pi / 6)


def slab(part, pts, t, m_front, m_back, m_edge, toward=X_AXIS):
    """Flat plate through the planar polygon `pts`, `t` thick, front facing `toward`."""
    pts = [Vector(p) for p in pts]
    n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
    if n.dot(Vector(toward)) < 0:
        n, pts = -n, list(reversed(pts))
    a = [part.bm.verts.new(p) for p in pts]
    b = [part.bm.verts.new(p - n * t) for p in pts]
    part.bm.faces.new(a).material_index = m_front
    part.bm.faces.new(list(reversed(b))).material_index = m_back
    for i in range(len(a)):
        j = (i + 1) % len(a)
        part.bm.faces.new((a[j], a[i], b[i], b[j])).material_index = m_edge


def radial(a):
    return Vector((0, cos(a), sin(a)))


def gold_sides(f):
    """Silver end caps, gold sides."""
    return FOIL if abs(f.normal.x) > 0.9 else GOLD


root = bpy.data.objects.new("OrbitalRectenna", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 4.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- receiving array: mesh face, dipole rows, rim
ar = Part("Array")
corners = [FACE_R * radial(pi / 6 + k * pi / 3) for k in range(6)]          # point at top and bottom
slab(ar, corners, FACE_T, DARK, WHITE, WHITE)
inner = FACE_AP - RIM_W                                                      # rows stop at the rim
n_rows = int(inner / ROW_STEP)
for i in range(-n_rows, n_rows + 1):                                         # gold dipole rows along Z
    y = i * ROW_STEP
    if abs(y) + ROW_W > inner - 0.1:
        continue
    z = FACE_R - RIM_W / cos(pi / 6) - (abs(y) + ROW_W) * TAN30 - 0.15  # stay inside the slanted rim
    ar.box((-0.02, y - ROW_W, -z), (ROW_H, y + ROW_W, z), GOLD)
ar.annulus_x(-0.02, ROW_H + 0.1, inner / cos(pi / 6), FACE_R, 6, FOIL)              # silver rim
finish(ar, root)

# ---------------------------------------------------------------- structure: back truss, hub, boom, output node
st = Part("Structure")
xb = -FACE_T
for k in range(6):                                                           # spokes to the corners
    a = pi / 6 + k * pi / 3
    st.cyl(Vector((HUB[0] + 1.2, 0, 0)) + radial(a) * (HUB_R * 0.8),
           Vector((xb - 0.25, 0, 0)) + radial(a) * (FACE_R * 0.92), 0.16, 4, DARK)
    st.cyl(Vector((xb - 0.25, 0, 0)) + radial(a) * (FACE_R * 0.55),          # back ring, flat to the face
           Vector((xb - 0.25, 0, 0)) + radial(a + pi / 3) * (FACE_R * 0.55), 0.16, 4, DARK)
st.loft_x([(HUB[0], HUB_R), (HUB[1], HUB_R)], 6, mat_fn=gold_sides)          # power-conversion hub
st.loft_x([(NODE[1] - 0.1, 0.6), (HUB[0] + 0.1, 0.6)], 8, FOIL)              # boom
st.loft_x([(NODE[0], NODE_R), (NODE[1], NODE_R)], 8, mat_fn=gold_sides)      # output node
x_tip = NODE[0] - 0.7                                                        # docking port
st.loft_x([(x_tip, 0.6), (NODE[0], 0.6)], 8, DARK)
st.annulus_x(x_tip - 0.12, x_tip, 0.38, 0.72, 8, GOLD)
xm = (NODE[0] + NODE[1]) / 2
for s in (1, -1):                                                            # power couplings
    st.cyl((xm, s * (NODE_AP - 0.05), 0), (xm, s * (NODE_AP + 0.6), 0), 0.5, 8, DARK)
    st.cyl((xm, s * (NODE_AP + 0.6), 0), (xm, s * (NODE_AP + 0.72), 0), 0.66, 8, GOLD)
finish(st, root)

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[rectenna] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "orbital_rectenna.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[rectenna] wrote {glb_path}")

# ---------------------------------------------------------------- lighting / world (same as Chandra)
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
    "hero":    ((-4, 0, 0.0), 48, 22, 66, 35),
    "rear":    ((-5, 0, 0.0), 145, 22, 64, 35),
    "side":    ((-5, 0, 0.0), 90, 6, 56, 35),
    "front":   ((0, 0, 0.0), 4, 4, 60, 35),
}


def place_camera(target, az, el, dist, lens):
    az, el = radians(az), radians(el)
    T = Vector(target)
    cam.location = T + dist * Vector((cos(el) * cos(az), -cos(el) * sin(az), sin(el)))
    look_at(cam, T)
    cam_data.lens = lens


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


print(f"[rectenna] engine={set_engine(ENGINE)}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "orbital_rectenna.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[rectenna] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"rectenna_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[rectenna] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
