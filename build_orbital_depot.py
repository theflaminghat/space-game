"""
Low-poly orbital storage depot, in the same style as the Chandra / laser / habitat models.

Run (headless):
    blender -b --factory-startup -P build_orbital_depot.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    orbital_depot.blend     scene with model, lights, camera
    orbital_depot.glb       model only (for game engines)
    renders/depot_*.png     preview renders

Axes: +X = along the spine (forward docking node), 1 unit = 1 m.
Three identical hexagonal racks along the spine each hold six white cargo pods
with orange stripes. Every capsule is its own object ("Cargo_A1" .. "Cargo_C6") with its
origin at its centre, so a game can add, remove or move them individually.
"""
import bpy, bmesh, os, sys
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

# ---------------------------------------------------------------- palette (same 5 as Chandra)
PALETTE = [  # name, sRGB hex, roughness
    ("Foil",  "#C8CDD6", 0.30),
    ("Gold",  "#EBBE4C", 0.30),
    ("Panel", "#344C7E", 0.30),
    ("Dark",  "#3A3F4B", 0.35),
    ("White", "#EEEDE6", 0.65),
    ("Orange", "#E8742A", 0.45),   # cargo pod stripes
]
METALLIC = {"Foil": 0.65, "Gold": 0.55, "Dark": 0.6}   # polished metal; the rest is matte paint
FOIL, GOLD, PANEL, DARK, WHITE, ORANGE = range(len(PALETTE))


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
COL = bpy.data.collections.new("OrbitalDepot")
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


def chamfered(w, h, c):
    """8-point chamfered-rectangle profile."""
    return [(w, -h + c), (w, h - c), (w - c, h), (-w + c, h),
            (-w, h - c), (-w, -h + c), (-w + c, -h), (w - c, -h)]


# ---------------------------------------------------------------- dimensions (m)
SPINE_R = 0.7
NODE_R = 1.8
NODE_AP = NODE_R * cos(pi / 8)
AFT_NODE = (-13.0, -11.0)
FWD_NODE = (9.8, 11.8)
BAYS = [("A", -10.6, -4.4), ("B", -3.7, 2.5), ("C", 3.2, 9.4)]   # cargo racks: name, x0, x1
CARGO_RAD, CARGO_R = 2.9, 1.2                       # capsule ring radius, capsule radius
SLOTS = 6                                           # capsules per rack, at 60 degree steps
X_AXIS = Vector((1, 0, 0))

root = bpy.data.objects.new("OrbitalDepot", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 3.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- structure: spine, nodes, ports, bulkheads, dish
st = Part("Structure")
st.loft_x([(AFT_NODE[1], SPINE_R), (FWD_NODE[0], SPINE_R)], 8, FOIL)          # spine
for x0, x1 in (AFT_NODE, FWD_NODE):                                            # docking nodes
    st.loft_x([(x0, NODE_R), (x1, NODE_R)], 8, mat_fn=gold_sides)
for x_face, s in ((AFT_NODE[0], -1), (FWD_NODE[1], 1)):                       # axial docking ports
    x_tip = x_face + s * 0.7
    st.loft_x(sorted([(x_face, 0.7), (x_tip, 0.7)]), 8, DARK)                  # adapter
    st.annulus_x(*sorted((x_tip, x_tip + s * 0.12)), 0.42, 0.78, 8, GOLD)     # docking ring
xm = (FWD_NODE[0] + FWD_NODE[1]) / 2
for s in (1, -1):                                                              # side ports on fwd node
    st.cyl((xm, s * (NODE_AP - 0.05), 0), (xm, s * (NODE_AP + 0.7), 0), 0.6, 8, DARK)
    st.cyl((xm, s * (NODE_AP + 0.7), 0), (xm, s * (NODE_AP + 0.82), 0), 0.78, 8, GOLD)
st.cyl((xm, 0, NODE_AP), (xm, 0, NODE_AP + 0.7), 0.06, 4, GOLD)                # comms dish
st.cone((xm - 0.25, 0, NODE_AP + 1.1), (xm, 0, NODE_AP + 0.65), 0.8, 8, WHITE)

FRAME_T = 0.35                                                                 # frame band depth (radial)
cargo_out = CARGO_RAD + CARGO_R + 0.06                                         # incl. stripes
for _, x0, x1 in BAYS:                                                         # hex rack frames, all alike
    for x in (x0, x1):
        st.annulus_x(x - 0.15, x + 0.15, (cargo_out + 0.05) / cos(pi / 6),
                     (cargo_out + 0.05 + FRAME_T) / cos(pi / 6), 6, DARK)
finish(st, root)

# ---------------------------------------------------------------- cargo capsules (one object each, origin at its centre)
# Every capsule is the same white pod with two orange stripes, built in the same orientation.
for bay, x0, x1 in BAYS:
    h = (x1 - x0) / 2 - 0.15
    xc = (x0 + x1) / 2
    for slot in range(SLOTS):
        a = slot * 2 * pi / SLOTS
        cap = Part(f"Cargo_{bay}{slot + 1}")
        cap.loft_x([(-h, 0.5), (-h + 0.7, CARGO_R), (h - 0.7, CARGO_R), (h, 0.5)], 8, WHITE)
        for xs in (-1.1, 1.1):                                                 # orange stripes
            cap.loft_x([(xs - 0.25, CARGO_R + 0.06), (xs + 0.25, CARGO_R + 0.06)], 8, ORANGE)
        finish(cap, root, location=(xc, CARGO_RAD * cos(a), CARGO_RAD * sin(a)))

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[depot] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "orbital_depot.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[depot] wrote {glb_path}")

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
    "hero":      ((-0.5, 0, 0.0), 35, 20, 32, 35),
    "rear_high": ((-0.5, 0, 0.0), 150, 30, 34, 35),
    "side":      ((-0.5, 0, 0.0), 90, 5, 38, 35),
    "front":     ((0.0, 0, 0.0), 6, 5, 32, 35),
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


print(f"[depot] engine={set_engine(ENGINE)}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "orbital_depot.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[depot] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"depot_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[depot] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
