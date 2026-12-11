"""
Low-poly rotating-ring orbital habitat, in the same style as build_chandra.py / build_orbital_laser.py.

Run (headless):
    blender -b --factory-startup -P build_orbital_habitat.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    orbital_habitat.blend   scene with model, lights, camera
    orbital_habitat.glb     model only (for game engines)
    renders/habitat_*.png   preview renders

Axes: +X = spin axis (docking port end), ring lies in the YZ plane, 1 unit = 1 m.
"RotatingSection" (hub + spokes + ring) has its origin on the spin axis: spin it about local X.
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
PALETTE = [  # name, sRGB hex, roughness, emission strength
    ("Foil",   "#C8CDD6", 0.30, 0.0),
    ("Gold",   "#EBBE4C", 0.30, 0.0),
    ("Panel",  "#344C7E", 0.30, 0.0),
    ("Dark",   "#3A3F4B", 0.35, 0.0),
    ("White",  "#EEEDE6", 0.65, 0.0),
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
COL = bpy.data.collections.new("OrbitalHabitat")
scene.collection.children.link(COL)


def make_material(name, hexcol, rough, emit):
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
    if emit > 0:
        bsdf.inputs["Emission Color"].default_value = (*rgb, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit
    return m


MATS = [make_material(*p) for p in PALETTE]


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

    @staticmethod
    def frame(axis, up=None):
        """Two unit vectors (u, v) perpendicular to axis. With `up`, u is up made perpendicular,
        so polygon faces line up predictably (a flat face points along u)."""
        d = Vector(axis).normalized()
        if up is None:
            rot = d.to_track_quat("Z", "Y").to_matrix()
            return rot @ Vector((1, 0, 0)), rot @ Vector((0, 1, 0))
        u = (Vector(up) - d * Vector(up).dot(d)).normalized()
        return u, d.cross(u)

    def _ring(self, base, axis, r, segs, up=None):
        u, v = self.frame(axis, up)
        off = pi / segs if up is not None else 0.0
        return [self.bm.verts.new(Vector(base) + r * (cos(off + 2 * pi * s / segs) * u +
                                                      sin(off + 2 * pi * s / segs) * v))
                for s in range(segs)]

    def cyl(self, p0, p1, r, segs, mat, up=None):
        p0, p1 = Vector(p0), Vector(p1)
        a = self._ring(p0, p1 - p0, r, segs, up)
        b = self._ring(p1, p1 - p0, r, segs, up)
        fs = [self.bm.faces.new(b), self.bm.faces.new(list(reversed(a)))]
        for s in range(segs):
            t = (s + 1) % segs
            fs.append(self.bm.faces.new((a[s], a[t], b[t], b[s])))
        for f in fs:
            f.material_index = mat

    def prism(self, p0, p1, profile, u, v, mat):
        """Extrude a 2D profile [(pu, pv), ...] (CCW in the u-v plane) from p0 to p1."""
        p0, p1 = Vector(p0), Vector(p1)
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

    def cone(self, base, tip, r, segs, mat):
        base, tip = Vector(base), Vector(tip)
        ring = self._ring(base, tip - base, r, segs)
        t = self.bm.verts.new(tip)
        fs = [self.bm.faces.new(list(reversed(ring)))]
        for s in range(segs):
            fs.append(self.bm.faces.new((ring[s], ring[(s + 1) % segs], t)))
        for f in fs:
            f.material_index = mat

    def loft_x(self, stations, segs, mat=None, offset=None, mat_fn=None):
        """Ring-loft along +X through (x, radius) stations, capped both ends."""
        if offset is None:
            offset = pi / segs  # flat face on +Y / top / bottom
        rings = [[self.bm.verts.new((x, r * cos(offset + 2 * pi * s / segs),
                                     r * sin(offset + 2 * pi * s / segs)))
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

    def quad(self, corners, normal, mat):
        """Single quad; winding flipped if needed so it faces `normal`."""
        vs = [self.bm.verts.new(c) for c in corners]
        n = (vs[1].co - vs[0].co).cross(vs[3].co - vs[0].co)
        if n.dot(Vector(normal)) < 0:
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


def gold_sides(f):
    """Chandra-style blanket split: silver top + end caps, gold sides and belly."""
    n = f.normal
    return FOIL if (abs(n.x) > 0.9 or n.z > 0.3) else GOLD


# ---------------------------------------------------------------- dimensions (m)
RING_R, RING_N = 9.5, 12          # habitat ring radius (to band centre), number of modules
BAND_W, BAND_H, BAND_C = 3.0, 1.1, 0.45   # band half-length along the spin axis, half-thickness, chamfer
JOINT_GROW, JOINT_L = 0.18, 0.9   # gold collars where modules meet: oversize, length
HUB_R, HUB_X = 2.4, 2.2           # hub octagon, spans -HUB_X .. HUB_X
SPOKE_R, SPOKE_XS = 0.35, (-1.7, 1.7)   # two sets of 4 spokes, one near each edge of the band
X_AXIS = Vector((1, 0, 0))

root = bpy.data.objects.new("OrbitalHabitat", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 3.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)


def on_ring(k, r=RING_R):
    a = 2 * pi * k / RING_N
    return Vector((0.0, r * cos(a), r * sin(a)))


# ---------------------------------------------------------------- rotating section: ring + spokes + hub
def chamfered(w, h, c):
    """8-point chamfered-rectangle profile: w along the spin axis, h radial."""
    return [(w, -h + c), (w, h - c), (w - c, h), (-w + c, h),
            (-w, h - c), (-w, -h + c), (-w + c, -h), (w - c, -h)]


BAND = chamfered(BAND_W, BAND_H, BAND_C)
JOINT = chamfered(BAND_W + JOINT_GROW, BAND_H + JOINT_GROW, BAND_C)

rot = Part("RotatingSection")
for k in range(RING_N):
    p0, p1 = on_ring(k), on_ring(k + 1)
    d = (p1 - p0).normalized()
    out = d.cross(X_AXIS)                                        # radial, pointing away from the hub
    rot.prism(p0, p1, BAND, X_AXIS, out, FOIL)                   # habitat module: wide flat band
    tangent = Vector((0.0, -p0.z, p0.y)).normalized()            # joint collar at each vertex
    rot.prism(p0 - tangent * JOINT_L / 2, p0 + tangent * JOINT_L / 2, JOINT,
              X_AXIS, tangent.cross(X_AXIS), GOLD)

hub_ap = HUB_R * cos(pi / 8)
spoke_end = RING_R - BAND_H - JOINT_GROW + 0.1
for sx in SPOKE_XS:                                              # 2 x 4 spokes
    for k in range(0, RING_N, RING_N // 4):
        radial = on_ring(k, 1.0)
        base = X_AXIS * sx
        rot.cyl(base + radial * (hub_ap - 0.1), base + radial * spoke_end, SPOKE_R, 6, FOIL)
        mid = base + radial * ((hub_ap + spoke_end) / 2)
        rot.cyl(mid - radial * 0.3, mid + radial * 0.3, SPOKE_R + 0.15, 6, GOLD)
rot.loft_x([(-HUB_X, HUB_R), (HUB_X, HUB_R)], 8, mat_fn=gold_sides)
finish(rot, root)

# ---------------------------------------------------------------- static spine: docking module + aft mast + dish
F = HUB_X
spine = Part("Spine")
spine.loft_x([(F, 1.0), (F + 3.2, 1.0)], 8, FOIL)                # forward docking module
spine.loft_x([(F + 2.5, 1.08), (F + 2.9, 1.08)], 8, GOLD)
spine.loft_x([(F + 3.2, 0.7), (F + 3.9, 0.7)], 8, DARK)          # docking adapter
spine.annulus_x(F + 3.9, F + 4.02, 0.42, 0.78, 8, GOLD)          # docking ring
MAST_X = -F - 4.0
spine.loft_x([(MAST_X, 0.5), (-F, 0.5)], 8, FOIL)                # aft mast
spine.loft_x([(-F - 2.2, 0.62), (-F - 1.8, 0.62)], 8, GOLD)
spine.cyl((MAST_X, 0, 0), (MAST_X - 0.6, 0, 0), 0.08, 4, GOLD)   # comms dish, facing aft
spine.cone((MAST_X - 1.0, 0, 0), (MAST_X - 0.5, 0, 0), 1.0, 8, WHITE)
finish(spine, root)

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[habitat] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "orbital_habitat.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[habitat] wrote {glb_path}")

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
scene.camera = cam
scene.collection.objects.link(cam)

VIEWS = {  # name: (target, azimuth deg from +X toward -Y, elevation deg, distance, lens mm)
    "hero":      ((-0.5, 0, 0.0), 40, 18, 48, 35),
    "rear_high": ((-1.0, 0, 0.0), 145, 28, 50, 35),
    "side":      ((-1.0, 0, 0.0), 90, 4, 46, 35),
    "front":     ((0.0, 0, 0.0), 6, 4, 46, 35),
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


print(f"[habitat] engine={set_engine(ENGINE)}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "orbital_habitat.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[habitat] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"habitat_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[habitat] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
