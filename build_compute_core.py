"""
Low-poly orbital compute core (a solar-powered data-centre satellite), in the same
low-poly style as the other models but with its own dark grey and red scheme. Loosely
based on SpaceX's proposed AI1 orbital data-centre satellite: ~70 m solar wingspan,
deployable liquid radiators, laser links and an interchangeable compute payload.

Run (headless):
    blender -b --factory-startup -P build_compute_core.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    orbital_compute_core.blend     scene with model, lights, camera
    orbital_compute_core.glb       model only (for game engines)
    renders/compute_*.png          preview renders

Layout: a vertical stack of four compute modules on a central spine, with a laser-link
deck on top and a service bus + thruster below. Two long solar wings reach out along
+Y / -Y with their cells facing +X (the sun); two radiators reach out along +X / -X,
edge-on to the sun.

Axes: +Z = up the stack, +X = sunward, 1 unit = 1 m.
Separate objects for a game:
    ComputeModule_1..4        swappable payload, origin at each module's centre
    SolarWing_L / _R          origin at the array drive, rotate about Y to track the sun
    Radiator_Fwd / _Aft       origin at the coolant junction
    Structure                 everything else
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

# ---------------------------------------------------------------- palette (dark grey body, red highlights)
PALETTE = [  # name, sRGB hex, roughness
    ("Body",  "#4A4D55", 0.38),   # dark grey hull
    ("Red",   "#D4352B", 0.45),   # painted highlights
    ("Panel", "#344C7E", 0.30),   # solar cells
    ("Dark",  "#26282E", 0.40),   # spine, frames, module sides
    ("White", "#EEEDE6", 0.65),   # radiator panels, array backs
]
METALLIC = {"Body": 0.6, "Dark": 0.6}   # gunmetal; the rest is matte paint
BODY, RED, PANEL, DARK, WHITE = range(len(PALETTE))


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
COL = bpy.data.collections.new("OrbitalComputeCore")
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

    def prism(self, p0, p1, profile, u, v, mat, mat_fn=None):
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
        if mat_fn:
            for f in fs:
                f.normal_update()
                f.material_index = mat_fn(f)

    def box(self, lo, hi, mat, mat_fn=None):
        """Axis-aligned box between corners lo and hi."""
        (x0, y0, z0), (x1, y1, z1) = lo, hi
        cy, cz, hy, hz = (y0 + y1) / 2, (z0 + z1) / 2, (y1 - y0) / 2, (z1 - z0) / 2
        self.prism((x0, cy, cz), (x1, cy, cz), [(-hy, -hz), (hy, -hz), (hy, hz), (-hy, hz)],
                   (0, 1, 0), (0, 0, 1), mat, mat_fn)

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
# Loosely follows SpaceX's published AI1 figures: a ~70 m deployed solar wingspan,
# deployable liquid radiators, laser links and a swappable compute payload. The body
# is shorter than AI1's ~20 m and the radiators are larger.
MODULES = 4                                     # stacked compute modules (keep even: wings attach in a gap)
MOD_H, MOD_GAP = 2.9, 0.5
MOD_HX, MOD_HY, MOD_C = 2.4, 2.8, 0.45          # half-depth (x), half-width (y), chamfer
SEAM_H, SEAM_IN = 0.45, 0.15                    # red seam round the middle of each module
STACK_Z = (MODULES * MOD_H + (MODULES - 1) * MOD_GAP) / 2
SPINE_R = 0.9
# solar wings along +-Y, cells facing +X (the sun)
WING_Y0, WING_PANELS, WING_LEN, WING_GAP, WING_HZ, WING_T = 5.0, 4, 7.2, 0.6, 6.0, 0.08
# radiators along +-X, in the X-Z plane so they sit edge-on to the sun
RAD_X0, RAD_PANELS, RAD_LEN, RAD_GAP, RAD_HZ, RAD_T = 3.0, 4, 3.4, 0.25, 5.0, 0.06
TOP_Z = STACK_Z + 0.6                           # top of the laser-link deck
BUS_Z = (-STACK_Z - 1.6, -STACK_Z - 0.15)       # service bus under the stack
SIDES = (("L", 1), ("R", -1))
Z_AXIS = (0, 0, 1)


def chamfered(w, h, c):
    """8-point chamfered-rectangle profile."""
    return [(w, -h + c), (w, h - c), (w - c, h), (-w + c, h),
            (-w, h - c), (-w, -h + c), (-w + c, -h), (w - c, -h)]


root = bpy.data.objects.new("OrbitalComputeCore", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 5.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- structure: spine, decks, bus, junctions, laser links
st = Part("Structure")
st.cyl((0, 0, -STACK_Z - 0.3), (0, 0, STACK_Z + 0.3), SPINE_R, 8, DARK)        # spine
st.lathe([(STACK_Z + 0.15, 0), (STACK_Z + 0.15, 1.9), (TOP_Z, 1.9), (TOP_Z, 0)], 8,
         [DARK, DARK, BODY, BODY], axis=Z_AXIS)                                 # laser-link deck
z0, z1 = BUS_Z
st.lathe([(z0, 0), (z0, 2.1), (z1, 2.1), (z1, 0)], 8, [BODY, BODY, BODY, BODY], axis=Z_AXIS)  # service bus
st.lathe([(z0, 0), (z0, 0.4), (z0 - 0.8, 0.8), (z0 - 0.8, 0)], 8, [DARK] * 4, axis=Z_AXIS)  # thruster
for _, s in SIDES:                                                              # solar array drives
    st.cyl((0, s * (MOD_HY - 0.3), 0), (0, s * (MOD_HY + 0.5), 0), 0.6, 8, RED)
for s in (1, -1):                                                               # coolant junctions
    st.cyl((s * (MOD_HX - 0.3), 0, 0), (s * (MOD_HX + 0.4), 0, 0), 0.45, 8, RED)


def laser_terminal(part, base, up, out):
    """Optical inter-satellite link: pedestal, telescope head, red aperture."""
    base, up, out = Vector(base), Vector(up), Vector(out)
    c = base + up * 0.75
    part.cyl(base, base + up * 0.5, 0.28, 6, DARK)
    part.cyl(c - out * 0.35, c + out * 0.35, 0.42, 8, BODY)
    part.cyl(c + out * 0.35, c + out * 0.47, 0.3, 8, RED)


for sx in (1, -1):                                                              # fore / aft links on top
    laser_terminal(st, (sx * 1.1, 0, TOP_Z), (0, 0, 1), (sx, 0, 0))
for sy in (1, -1):                                                              # cross-plane links below
    laser_terminal(st, (0, sy * 1.5, BUS_Z[0]), (0, 0, -1), (0, sy, 0))
finish(st, root)

# ---------------------------------------------------------------- compute modules (one object each, swappable)
PROFILE = chamfered(MOD_HX, MOD_HY, MOD_C)
SEAM = chamfered(MOD_HX - SEAM_IN, MOD_HY - SEAM_IN, MOD_C)
U, V = (1, 0, 0), (0, 1, 0)


def module_face(f):
    """Darker grey on the wing-facing sides so the module shape still reads."""
    return DARK if abs(f.normal.y) > 0.9 else BODY


for k in range(MODULES):
    zc = -STACK_Z + MOD_H / 2 + k * (MOD_H + MOD_GAP)
    h, g = MOD_H / 2, SEAM_H / 2
    m = Part(f"ComputeModule_{k + 1}")
    m.prism((0, 0, -h), (0, 0, -g), PROFILE, U, V, BODY, mat_fn=module_face)
    m.prism((0, 0, -g), (0, 0, g), SEAM, U, V, RED)
    m.prism((0, 0, g), (0, 0, h), PROFILE, U, V, BODY, mat_fn=module_face)
    finish(m, root, location=(0, 0, zc))


# ---------------------------------------------------------------- solar wings (origin at the array drive, rotate about Y)
def wing_face(f):
    n = f.normal
    return PANEL if n.x > 0.5 else WHITE if n.x < -0.5 else DARK


WING_END = WING_Y0 + WING_PANELS * WING_LEN + (WING_PANELS - 1) * WING_GAP
for name, s in SIDES:
    off = s * MOD_HY

    def span(a, b):
        return tuple(sorted((s * a - off, s * b - off)))

    w = Part(f"SolarWing_{name}")
    y0, y1 = span(MOD_HY + 0.3, WING_END + 0.3)
    w.cyl((-0.3, y0, 0), (-0.3, y1, 0), 0.25, 8, BODY)                           # boom behind the cells
    for k in range(WING_PANELS):
        p = WING_Y0 + k * (WING_LEN + WING_GAP)
        y0, y1 = span(p, p + WING_LEN)
        w.box((-WING_T, y0, -WING_HZ), (WING_T, y1, WING_HZ), PANEL, mat_fn=wing_face)
    y0, y1 = span(WING_Y0, WING_END)
    for sz in (1, -1):                                                           # edge longerons
        za, zb = sorted((sz * WING_HZ, sz * (WING_HZ + 0.22)))
        w.box((-0.12, y0, za), (0.12, y1, zb), DARK)
    finish(w, root, location=(0, off, 0))

# ---------------------------------------------------------------- radiators (origin at the coolant junction)
RAD_END = RAD_X0 + RAD_PANELS * RAD_LEN + (RAD_PANELS - 1) * RAD_GAP
for name, s in (("Fwd", 1), ("Aft", -1)):
    off = s * MOD_HX

    def span(a, b):
        return tuple(sorted((s * a - off, s * b - off)))

    rd = Part(f"Radiator_{name}")
    for k in range(RAD_PANELS):
        p = RAD_X0 + k * (RAD_LEN + RAD_GAP)
        x0, x1 = span(p, p + RAD_LEN)
        rd.box((x0, -RAD_T, -RAD_HZ), (x1, RAD_T, RAD_HZ), WHITE)
    x0, x1 = span(MOD_HX - 0.1, RAD_END + 0.2)
    for sz in (1, -1):                                                           # coolant headers
        rd.cyl((x0, 0, sz * (RAD_HZ + 0.12)), (x1, 0, sz * (RAD_HZ + 0.12)), 0.18, 8, WHITE)
    rd.cyl((x0, 0, 0), (x1, 0, 0), 0.22, 8, DARK)                                # boom
    finish(rd, root, location=(off, 0, 0))

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[compute] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "orbital_compute_core.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[compute] wrote {glb_path}")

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
    "hero":      ((0, 0, -1.0), 30, 20, 120, 50),
    "core":      ((0, 0, 0.0), 40, 14, 50, 35),
    "rear_high": ((0, 0, 0.0), 150, 28, 82, 35),
    "front":     ((0, 0, 0.0), 4, 4, 82, 35),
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


print(f"[compute] engine={set_engine(ENGINE)}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "orbital_compute_core.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[compute] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"compute_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[compute] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
