"""
Low-poly orbital battery (energy storage station), in the same style as the
Chandra / laser / habitat / depot models.

Run (headless):
    blender -b --factory-startup -P build_orbital_battery.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    orbital_battery.blend     scene with model, lights, camera
    orbital_battery.glb       model only (for game engines)
    renders/battery_*.png     preview renders

Layout: a compact pack of eight upright storage cells in two layers of four (2 x 2),
held between three trays in a dark corner frame, with bus bars across the top terminals.
A small power-receiver dish under the bottom tray charges the pack (facing -Z), and a
docking port on -X is where ships plug in to draw power.

Axes: +Z = up along the cells, docking port on -X, 1 unit = 1 m.
Every cell is its own object ("Cell_Lower1".."Cell_Lower4", "Cell_Upper1".."Cell_Upper4")
with its origin at its centre, so a game can recolour cells to show charge.
The dish is its own object ("ReceiverDish") with its origin at its mount and its local +X
pointing at what it receives from (world -Z as built), so it can track.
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
    ("Cell",  "#3D5A94", 0.30),   # storage cell bodies (lighter than the solar panel blue)
    ("Dark",  "#3A3F4B", 0.35),
    ("White", "#EEEDE6", 0.65),
]
METALLIC = {"Foil": 0.65, "Gold": 0.55, "Dark": 0.6}   # polished metal; the rest is matte paint
FOIL, GOLD, CELL, DARK, WHITE = range(len(PALETTE))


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
COL = bpy.data.collections.new("OrbitalBattery")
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


def gold_sides(f):
    """Chandra-style blanket split: silver top + end caps, gold sides and belly."""
    n = f.normal
    return FOIL if (abs(n.x) > 0.9 or n.z > 0.3) else GOLD


# ---------------------------------------------------------------- dimensions (m)
# Compact pack: eight upright cells in two layers of four (2 x 2). The lower layer's
# terminals meet the middle tray and the upper layer stands on it. A small receiver dish
# under the pack charges it and a docking port on -X is where ships plug in to draw power.
CELL_R = 1.4
CELL_XY = 1.65                                   # cell centres at (+-CELL_XY, +-CELL_XY)
BODY_H, BAND_H = 5.0, 1.1                        # cell body height, gold top band height
NUB_R, NUB_H = 0.6, 0.35                         # terminal
CELL_H = BODY_H + NUB_H
TRAY_T = 0.4                                     # tray thickness
TH = CELL_XY + CELL_R + 0.35                     # tray half-size (square)
LOWER_Z0 = -TRAY_T / 2 - CELL_H                  # base of the lower cells
UPPER_Z0 = TRAY_T / 2                            # base of the upper cells
BOTTOM = LOWER_Z0 - TRAY_T                       # underside of the bottom tray
TOP = UPPER_Z0 + CELL_H                          # top of the upper terminals
POST = 0.22                                      # half-width of the corner posts
PLATE = 0.9                                      # half-size of the docking port's mounting plate
DISH_Z = BOTTOM - 0.8                            # back of the receiver dish, below the bottom tray
DISH_R, DISH_D, DISH_T = 1.7, 0.55, 0.15         # radius, depth, shell thickness
LAYERS = (("Lower", LOWER_Z0), ("Upper", UPPER_Z0))
POSITIONS = [(sx * CELL_XY, sy * CELL_XY) for sy in (1, -1) for sx in (1, -1)]

root = bpy.data.objects.new("OrbitalBattery", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 3.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- structure: trays, frame, bus bars, mounts, port
st = Part("Structure")
st.box((-TH, -TH, BOTTOM), (TH, TH, LOWER_Z0), WHITE)                         # bottom tray
st.box((-TH, -TH, -TRAY_T / 2), (TH, TH, TRAY_T / 2), WHITE)                  # middle tray
c = TH - POST
for sx in (1, -1):                                                            # corner posts
    for sy in (1, -1):
        st.box((sx * c - POST, sy * c - POST, BOTTOM), (sx * c + POST, sy * c + POST, TOP + 0.25), DARK)
for s in (1, -1):                                                             # top frame
    st.box((-TH, s * c - POST, TOP - 0.1), (TH, s * c + POST, TOP + 0.25), DARK)
    st.box((s * c - POST, -TH, TOP - 0.1), (s * c + POST, TH, TOP + 0.25), DARK)
for cy in (CELL_XY, -CELL_XY):                                                # bus bars over the terminals
    st.box((-c, cy - 0.3, TOP), (c, cy + 0.3, TOP + 0.22), DARK)
st.box((-TH - 0.2, -PLATE, -PLATE), (-TH, PLATE, PLATE), GOLD)                # docking port mounting plate
st.cyl((0, 0, BOTTOM + 0.05), (0, 0, DISH_Z), 0.3, 8, DARK)                    # dish mast
x_tip = -TH - 0.9                                                             # docking port
st.loft_x([(x_tip, 0.65), (-TH - 0.2, 0.65)], 8, DARK)
st.annulus_x(x_tip - 0.12, x_tip, 0.4, 0.78, 8, GOLD)
finish(st, root)

# ---------------------------------------------------------------- storage cells (one object each, origin at its centre)
h = CELL_H / 2
CELL_PROFILE = [  # (z, radius) up the cell, closed through the axis
    (-h, 0.0), (-h, CELL_R), (-h + BODY_H - BAND_H, CELL_R), (-h + BODY_H, CELL_R),
    (-h + BODY_H, NUB_R), (h, NUB_R), (h, 0.0),
]
CELL_MATS = [DARK, CELL, GOLD, GOLD, FOIL, FOIL, FOIL]   # base, body, top band, shoulder, terminal
for layer, z0 in LAYERS:
    for k, (cx, cy) in enumerate(POSITIONS, 1):
        cell = Part(f"Cell_{layer}{k}")
        cell.lathe(CELL_PROFILE, 8, CELL_MATS, axis=(0, 0, 1))
        finish(cell, root, location=(cx, cy, z0 + h))

# ---------------------------------------------------------------- receiver dish (built facing +X, turned to face -Z)
dish = Part("ReceiverDish")
R, D, T = DISH_R, DISH_D, DISH_T
dish.lathe([  # (x, radius): back face out to the rim, then the concave front face back to the centre
    (0.0, 0.0), (0.3 * D, 0.55 * R), (D, R),
    (D + T, R), (0.3 * D + T, 0.55 * R), (T, 0.0),
], 8, [FOIL, FOIL, GOLD, WHITE, WHITE, WHITE])
focus = T + R * R / (4 * D)
dish.cyl((focus - 0.5, 0, 0), (focus + 0.2, 0, 0), 0.32, 8, FOIL)              # receiver head
dish.cone((focus - 0.5, 0, 0), (focus - 0.95, 0, 0), 0.5, 8, GOLD)
for k in range(4):                                                             # feed struts
    a = pi / 8 + k * pi / 2
    rim = Vector((D + T * 0.5, 0.96 * R * cos(a), 0.96 * R * sin(a)))
    dish.cyl(rim, (focus - 0.2, 0, 0), 0.07, 4, DARK)
finish(dish, root, location=(0, 0, DISH_Z), rotation=(0, pi / 2, 0))

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[battery] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "orbital_battery.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[battery] wrote {glb_path}")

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
    "hero":      ((-0.4, 0, -1.4), 50, 20, 31, 35),
    "rear_high": ((-0.4, 0, -1.4), 140, 28, 31, 35),
    "low":       ((-0.4, 0, -1.4), 30, -32, 30, 35),
    "front":     ((-0.4, 0, -1.4), 8, 4, 30, 35),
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


print(f"[battery] engine={set_engine(ENGINE)}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "orbital_battery.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[battery] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"battery_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[battery] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
