"""
Low-poly orbital laser platform, in the same style as build_chandra.py.

Run (headless):
    blender -b --factory-startup -P build_orbital_laser.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    orbital_laser.blend     scene with model, lights, camera, bloom
    orbital_laser.glb       model only (for game engines); "Beam" is its own node so it can be toggled
    renders/laser_*.png     preview renders

Axes: +X = firing direction, +Y = solar-array span, +Z = up (radiators). 1 unit = 1 m.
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

# ---------------------------------------------------------------- palette (Chandra's 5 + one glow)
PALETTE = [  # name, sRGB hex, roughness, emission strength
    ("Foil",  "#C8CDD6", 0.30, 0.0),
    ("Gold",  "#EBBE4C", 0.30, 0.0),
    ("Panel", "#344C7E", 0.30, 0.0),
    ("Dark",  "#3A3F4B", 0.35, 0.0),
    ("White", "#EEEDE6", 0.65, 0.0),
    ("Glow",  "#FF2E1F", 0.50, 4.0),   # beam
]
METALLIC = {"Foil": 0.65, "Gold": 0.55, "Dark": 0.6}   # polished metal; the rest is matte paint
FOIL, GOLD, PANEL, DARK, WHITE, GLOW = range(len(PALETTE))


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
COL = bpy.data.collections.new("OrbitalLaser")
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

    def _ring_on_axis(self, base, axis, r, segs):
        rot = Vector(axis).to_track_quat("Z", "Y").to_matrix()
        return [self.bm.verts.new(Vector(base) + rot @ Vector((r * cos(2 * pi * s / segs),
                                                                r * sin(2 * pi * s / segs), 0)))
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
BUS_R, BUS_X0, BUS_X1 = 1.8, -1.2, 1.2         # central octagonal bus
BUS_AP = BUS_R * cos(pi / 8)
BARREL_R, BARREL_X1 = 0.75, 9.0                # laser barrel
HEAD_X1 = 10.3                                 # emitter housing front face
CAP_X0 = -4.4                                  # capacitor bank, CAP_X0 .. BUS_X0
AFT_R, AFT_X0 = 1.5, -5.6                      # aft power module
AFT_AP = AFT_R * cos(pi / 8)

root = bpy.data.objects.new("OrbitalLaser", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 2.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- core: bus + aft module + capacitors
core = Part("Core")
core.loft_x([(BUS_X0, BUS_R), (BUS_X1, BUS_R)], 8, mat_fn=gold_sides)
core.loft_x([(AFT_X0, AFT_R), (CAP_X0, AFT_R)], 8, mat_fn=gold_sides)
core.loft_x([(AFT_X0 - 0.15, 0.7), (AFT_X0, 0.7)], 6, DARK)                    # aft port
core.loft_x([(CAP_X0, 0.55), (BUS_X0, 0.55)], 8, DARK)                         # spine
for k in range(4):                                                             # capacitor cells
    a = pi / 4 + k * pi / 2
    y, z = 0.9 * cos(a), 0.9 * sin(a)
    core.cyl((CAP_X0, y, z), (BUS_X0, y, z), 0.45, 6, WHITE)
core.loft_x([(-2.95, 1.42), (-2.65, 1.42)], 8, GOLD)                           # strap around bank
core.cyl((0.0, 0, BUS_AP), (0.0, 0, BUS_AP + 0.25), 0.3, 6, DARK)              # targeting sensor
core.cyl((-0.2, 0, BUS_AP + 0.45), (1.0, 0, BUS_AP + 0.45), 0.25, 6, DARK)
core.cyl((-5.0, 0, AFT_AP), (-5.0, 0, AFT_AP + 0.7), 0.06, 4, GOLD)           # comms dish
core.cone((-5.25, 0, AFT_AP + 1.0), (-4.95, 0, AFT_AP + 0.6), 0.75, 8, WHITE)
finish(core, root)

# ---------------------------------------------------------------- barrel + emitter head
barrel = Part("Barrel")
barrel.loft_x([(BUS_X1 - 0.1, BARREL_R), (BARREL_X1, BARREL_R)], 8, FOIL)
for x in (3.2, 5.0, 6.8):                                                      # cooling fins
    barrel.annulus_x(x, x + 0.18, BARREL_R - 0.05, 1.1, 8, DARK)
barrel.loft_x([(8.35, BARREL_R + 0.07), (8.9, BARREL_R + 0.07)], 8, GOLD)
barrel.loft_x([(8.9, 0.85), (9.5, 1.35), (HEAD_X1, 1.35)], 8,                  # flared housing
              mat_fn=lambda f: GOLD if f.calc_center_median().x < 9.45 else WHITE)
barrel.annulus_x(HEAD_X1, HEAD_X1 + 0.15, 0.95, 1.38, 8, DARK)                 # muzzle ring
barrel.loft_x([(HEAD_X1, 0.95), (HEAD_X1 + 0.06, 0.95)], 8, DARK)              # lens (dark aperture)
for k in range(3):                                                             # focusing prongs
    a = pi / 2 + k * 2 * pi / 3
    barrel.bar((HEAD_X1 + 0.1, 1.15 * cos(a), 1.15 * sin(a)),
               (HEAD_X1 + 1.3, 0.45 * cos(a), 0.45 * sin(a)), 0.14, DARK)
finish(barrel, root)

# ---------------------------------------------------------------- beam (separate so it can be toggled)
beam = Part("Beam")
beam.cyl((HEAD_X1 + 0.06, 0, 0), (HEAD_X1 + 60.0, 0, 0), 0.22, 6, GLOW)
beam_ob = finish(beam, root)

# ---------------------------------------------------------------- solar wings (upright like Chandra's, along ±Y)
PW, PH, GAP, PT, TRUSS = 2.2, 2.4, 0.12, 0.06, 1.0


def build_wing(name, s):
    w = Part(name)
    w.box((0, s * 0.06, 0), (0.3, 0.12, 0.3), GOLD)
    w.bar((0, 0, 0), (0, s * TRUSS, 0.75), 0.08, GOLD)
    w.bar((0, 0, 0), (0, s * TRUSS, -0.75), 0.08, GOLD)
    w.bar((0, s * TRUSS, -0.8), (0, s * TRUSS, 0.8), 0.08, GOLD)
    y, m = TRUSS + 0.04, 0.08
    for _ in range(3):
        y0, y1 = y, y + PW
        w.box((0, s * (y0 + y1) / 2, 0), (PT, PW, PH), DARK)
        for f in (1, -1):
            x = f * (PT / 2 + 0.004)
            ya, yb, za, zb = s * (y0 + m), s * (y1 - m), -PH / 2 + m, PH / 2 - m
            w.quad(((x, ya, za), (x, yb, za), (x, yb, zb), (x, ya, zb)), (f, 0, 0), PANEL)
        y = y1 + GAP
    return w


finish(build_wing("SolarArray_L", -1), root, location=(0, -BUS_AP, 0))
finish(build_wing("SolarArray_R", +1), root, location=(0, BUS_AP, 0))

# ---------------------------------------------------------------- radiator fins (vertical, ±Z off the capacitor bank)
RW, RH, RT = 2.6, 3.2, 0.06


def build_radiator(name, s):
    r = Part(name)
    for x in (-0.8, 0.8):
        r.bar((x, 0, s * 0.5), (x, 0, s * 1.55), 0.1, GOLD)
    zc = s * (1.5 + RH / 2)
    r.box((0, 0, zc), (RW, RT, RH), DARK)
    m, g = 0.08, 0.04
    for za, zb in ((1.5 + m, 1.5 + RH / 2 - g), (1.5 + RH / 2 + g, 1.5 + RH - m)):
        for f in (1, -1):
            y = f * (RT / 2 + 0.004)
            xa, xb = -RW / 2 + m, RW / 2 - m
            r.quad(((xa, y, s * za), (xb, y, s * za), (xb, y, s * zb), (xa, y, s * zb)), (0, f, 0), WHITE)
    return r


finish(build_radiator("Radiator_T", +1), root, location=(-2.8, 0, 0))
finish(build_radiator("Radiator_B", -1), root, location=(-2.8, 0, 0))

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[laser] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "orbital_laser.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[laser] wrote {glb_path}")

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

VIEWS = {  # name: (target, azimuth deg from +X toward -Y, elevation deg, distance, lens mm, beam on)
    "hero":   ((1.5, 0, 0.0), 35, 14, 26, 35, False),
    "firing": ((5.0, 0, 0.0), 128, 14, 34, 35, True),
    "side":   ((2.0, 0, 0.0), 90, 6, 30, 35, False),
    "front":  ((0.0, 0, 0.0), 8, 6, 28, 35, False),
}


def place_camera(target, az, el, dist, lens, beam_on):
    az, el = radians(az), radians(el)
    T = Vector(target)
    cam.location = T + dist * Vector((cos(el) * cos(az), -cos(el) * sin(az), sin(el)))
    look_at(cam, T)
    cam_data.lens = lens
    beam_ob.hide_render = not beam_on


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


def add_bloom():
    """Bloom on emissive parts only (threshold above lit surfaces). Blender 5.0 compositor API."""
    try:
        ng = bpy.data.node_groups.new("Bloom", "CompositorNodeTree")
        ng.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        rl = ng.nodes.new("CompositorNodeRLayers")
        gl = ng.nodes.new("CompositorNodeGlare")
        gl.inputs["Type"].default_value = "Bloom"
        gl.inputs["Threshold"].default_value = 1.5
        gl.inputs["Strength"].default_value = 0.8
        out = ng.nodes.new("NodeGroupOutput")
        ng.links.new(rl.outputs["Image"], gl.inputs["Image"])
        ng.links.new(gl.outputs["Image"], out.inputs["Image"])
        scene.compositing_node_group = ng
        r.use_compositing = True
        return True
    except Exception as e:  # older Blender: skip glow, model is unaffected
        print(f"[laser] bloom skipped: {e}")
        return False


print(f"[laser] engine={set_engine(ENGINE)} bloom={add_bloom()}")

place_camera(*VIEWS["hero"])
beam_ob.hide_render = False
blend_path = os.path.join(OUT, "orbital_laser.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[laser] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"laser_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[laser] rendered {r.filepath}")
