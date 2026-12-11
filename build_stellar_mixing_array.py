"""
Low-poly stellar core mixing array, in the same style as the Chandra / laser / habitat /
depot / battery models. It fires hydrogen down into its star so the fresh fuel mixes
into the core.

Run (headless):
    blender -b --factory-startup -P build_stellar_mixing_array.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    stellar_mixing_array.blend     scene with model, lights, camera
    stellar_mixing_array.glb       model only (for game engines)
    renders/mixer_*.png            preview renders

Layout: a hexagonal sunshade faces the star (+X), silver in front and gold behind. Six
injector lances run through it in a hexagonal ring, each a silver barrel with dark
magnetic coil rings and a gold nozzle at the star end. Behind the shade a gold hub
joins a white hydrogen tank, and gold feed lines run from the tank to each lance.
Two white radiator fins trail behind in the shade's shadow, edge-on to the star, and a
docking port at the far end takes hydrogen deliveries.

Axes: +X = towards the star, 1 unit = 1 m.
Separate objects for a game:
    Sunshade               origin at the centre of its front face
    Injector_1..6          origin on each lance's axis in the shade plane
    HydrogenTank           origin at the tank's centre
    RadiatorFin_1..2       origin at each fin's root on the spine
    Structure              hub, spine, truss ring, feed lines, struts, tail node, port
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
COL = bpy.data.collections.new("StellarMixingArray")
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
# Six injector lances fire hydrogen down into the star (+X) so it mixes into the core.
# They run through a hexagonal sunshade, are fed from a central hydrogen tank behind it,
# and two white radiator fins trail behind in the shade's shadow, edge-on to the star.
SHADE_R, SHADE_T = 10.0, 0.3                 # sunshade corner radius (hexagon), thickness
LANCES = 6
LANCE_RING = 5.5                             # lance axes, distance from the centre line
LANCE_R = 0.7
X_TIP, X_BACK = 9.0, -9.0                    # lance nozzle face, lance feed end
COILS = (-5.0, 2.6, 5.6)                    # magnetic coil rings along each lance (x)
HUB = (-7.0, -SHADE_T + 0.05)                # hexagonal hub behind the shade, x range
HUB_R = 2.2
TANK_X, TANK_R = -10.0, 3.6                  # hydrogen tank (sphere) centre, radius
RING_X = -8.0                                # rear truss ring tying the lances together
FIN_X0, FIN_PANELS, FIN_LEN, FIN_GAP, FIN_T = -14.6, 3, 3.6, 0.4, 0.12
FIN_END = FIN_X0 - (FIN_PANELS * FIN_LEN + (FIN_PANELS - 1) * FIN_GAP)
FIN_R0, FIN_R1 = 0.6, 5.0                    # fin span from the spine
FIN_ANGLES = (pi / 2, 3 * pi / 2)            # +Z and -Z, between the lances
X_AXIS = Vector((1, 0, 0))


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


lance_angles = [k * 2 * pi / LANCES for k in range(LANCES)]

root = bpy.data.objects.new("StellarMixingArray", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 4.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- sunshade (silver to the star, gold behind)
sh = Part("Sunshade")
slab(sh, [SHADE_R * radial(pi / 6 + k * pi / 3) for k in range(6)], SHADE_T, FOIL, GOLD, DARK)
finish(sh, root)

# ---------------------------------------------------------------- structure: hub, spine, truss ring, feed lines, end port
st = Part("Structure")
st.loft_x([(HUB[0], HUB_R), (HUB[1], HUB_R)], 6, mat_fn=gold_sides)            # hub
x_tail = FIN_END - 0.6
st.loft_x([(x_tail, 0.55), (TANK_X - TANK_R + 0.3, 0.55)], 8, FOIL)            # spine to the radiators
st.loft_x([(x_tail - 1.6, 1.1), (x_tail, 1.1)], 8, mat_fn=gold_sides)          # tail node
x_tip = x_tail - 2.3                                                           # docking port
st.loft_x([(x_tip, 0.6), (x_tail - 1.6, 0.6)], 8, DARK)
st.annulus_x(x_tip - 0.12, x_tip, 0.38, 0.72, 8, GOLD)
st.annulus_x(RING_X - 0.2, RING_X + 0.2, (LANCE_RING - 0.45) / cos(pi / 6),     # rear truss ring
             (LANCE_RING + 0.45) / cos(pi / 6), 6, DARK)
for a in lance_angles:
    st.cyl(Vector((X_BACK - 0.4, 0, 0)) + radial(a) * LANCE_RING,              # hydrogen feed line
           Vector((TANK_X - 0.5, 0, 0)) + radial(a) * (TANK_R - 0.5), 0.2, 6, GOLD)
    st.cyl(Vector((HUB[0] + 1.0, 0, 0)) + radial(a + pi / 6) * (HUB_R * 0.8), # shade struts
           Vector((-SHADE_T - 0.05, 0, 0)) + radial(a + pi / 6) * (SHADE_R * 0.7), 0.12, 4, DARK)
finish(st, root)

# ---------------------------------------------------------------- hydrogen tank (white sphere, gold equator band)
tank = Part("HydrogenTank")
prof = [(TANK_R * cos(radians(t)), TANK_R * sin(radians(t))) for t in (0, 40, 72, 108, 140, 180)]
tank.lathe(prof, 8, [WHITE, WHITE, GOLD, WHITE, WHITE, WHITE])
finish(tank, root, location=(TANK_X, 0, 0))

# ---------------------------------------------------------------- injector lances (one object each, origin on its axis at the shade)
for n, a in enumerate(lance_angles, 1):
    ln = Part(f"Injector_{n}")
    ln.loft_x([(X_BACK - 0.7, 0.95), (X_BACK, 0.95)], 8, GOLD)                 # feed coupling
    ln.loft_x([(X_BACK, LANCE_R), (X_TIP - 1.6, LANCE_R)], 8, FOIL)            # barrel
    for x in COILS:                                                            # coil rings
        ln.annulus_x(x - 0.17, x + 0.17, LANCE_R - 0.05, LANCE_R + 0.4, 8, DARK)
    ln.loft_x([(X_TIP - 1.6, LANCE_R), (X_TIP - 0.5, 1.15), (X_TIP, 1.15)], 8, GOLD)   # nozzle
    ln.loft_x([(X_TIP, 0.75), (X_TIP + 0.06, 0.75)], 8, DARK)                  # dark nozzle aperture
    finish(ln, root, location=radial(a) * LANCE_RING)

# ---------------------------------------------------------------- radiator fins (one object each, origin at the fin root)
for n, a in enumerate(FIN_ANGLES, 1):
    d = radial(a)
    t = X_AXIS.cross(d)                                                        # fin thickness direction
    fin = Part(f"RadiatorFin_{n}")
    root_pt = Vector((FIN_X0, 0, 0))
    for k in range(FIN_PANELS):
        x1 = FIN_X0 - k * (FIN_LEN + FIN_GAP)
        x0 = x1 - FIN_LEN
        pts = [Vector((x, 0, 0)) + d * r - root_pt
               for x, r in ((x0, FIN_R0), (x1, FIN_R0), (x1, FIN_R1), (x0, FIN_R1))]
        pts = [p + t * FIN_T / 2 for p in pts]
        slab(fin, pts, FIN_T, WHITE, WHITE, DARK, toward=t)
    p0 = Vector((FIN_X0 + 0.1, 0, 0)) + d * (FIN_R1 + 0.12) - root_pt          # coolant header
    p1 = Vector((FIN_END - 0.1, 0, 0)) + d * (FIN_R1 + 0.12) - root_pt
    fin.cyl(p0, p1, 0.16, 6, GOLD)
    finish(fin, root, location=root_pt)

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[mixer] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "stellar_mixing_array.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[mixer] wrote {glb_path}")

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
    "hero":    ((-10, 0, 0.0), 128, 24, 62, 35),
    "sunward": ((-8, 0, 0.0), 32, 18, 62, 35),
    "side":    ((-10, 0, 0.0), 90, 6, 58, 35),
    "front":   ((0, 0, 0.0), 4, 4, 48, 35),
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


print(f"[mixer] engine={set_engine(ENGINE)}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "stellar_mixing_array.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[mixer] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"mixer_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[mixer] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
