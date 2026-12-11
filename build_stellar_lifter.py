"""
Low-poly stellar mass lifter (black with purple highlights), same flat style as the other models.

Run (headless):
    blender -b --factory-startup -P build_stellar_lifter.py -- [--out DIR] [--engine EEVEE|CYCLES] [--no-render]

Writes into DIR (default: this script's folder):
    stellar_lifter.blend    scene with model, a backdrop star, lights, camera, bloom
    stellar_lifter.glb      model only (no star); "PlasmaStream" is its own node so it can be toggled
    renders/lifter_*.png    preview renders

Axes: +X = toward the star (funnel / coil end), 1 unit = 1 m (model is ~45 m long; scale freely).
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

# ---------------------------------------------------------------- palette (4 colours)
PALETTE = [  # name, sRGB hex, roughness, specular level, emission strength
    ("Black",    "#1A1B21", 0.40, 0.40, 0.0),   # main hull
    ("Graphite", "#3A3C47", 0.50, 0.30, 0.0),   # upward faces, ring sides, funnel interior
    ("Purple",   "#7C3AED", 0.45, 0.25, 0.0),   # painted trim
    ("Glow",     "#B57BFF", 0.50, 0.20, 3.5),   # coil faces, throat, plasma stream
]
METALLIC = {"Graphite": 0.65}   # gunmetal; the rest is paint or glow
BLACK, GRAPHITE, PURPLE, GLOW = range(len(PALETTE))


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
COL = bpy.data.collections.new("StellarLifter")
scene.collection.children.link(COL)


def make_material(name, hexcol, rough, spec, emit):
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
        bsdf.inputs["Specular IOR Level"].default_value = spec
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

    def bar(self, p0, p1, w, mat):
        """Square-section strut from p0 to p1."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        rot = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        M = Matrix.Translation((p0 + p1) / 2) @ rot @ Matrix.Diagonal((w, w, d.length, 1.0))
        r = bmesh.ops.create_cube(self.bm, size=1.0, matrix=M)
        self._mat(r["verts"], mat)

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

    def tube_x(self, x0, x1, rin0, rout0, rin1, rout1, segs, m_out, m_in, m_front, m_back, offset=None):
        """Thick-walled tube / cone shell along X (radii may differ at each end)."""
        if offset is None:
            offset = pi / segs

        def ring(x, r):
            return [self.bm.verts.new((x, r * cos(offset + 2 * pi * s / segs),
                                       r * sin(offset + 2 * pi * s / segs))) for s in range(segs)]
        o0, o1, i0, i1 = ring(x0, rout0), ring(x1, rout1), ring(x0, rin0), ring(x1, rin1)
        for s in range(segs):
            t = (s + 1) % segs
            for quad, m in (((o0[s], o0[t], o1[t], o1[s]), m_out), ((i0[s], i1[s], i1[t], i0[t]), m_in),
                            ((o1[s], o1[t], i1[t], i1[s]), m_front), ((o0[s], i0[s], i0[t], o0[t]), m_back)):
                self.bm.faces.new(quad).material_index = m

    def annulus_x(self, x0, x1, r_in, r_out, segs, mat, offset=None):
        self.tube_x(x0, x1, r_in, r_out, r_in, r_out, segs, mat, mat, mat, mat, offset)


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


def hull(f):
    """Black hull, graphite on upward faces so the shape reads under any light."""
    return GRAPHITE if f.normal.z > 0.3 else BLACK


def on_axis(x, r, a):
    return Vector((x, r * cos(a), r * sin(a)))


X_AXIS = Vector((1, 0, 0))

# ---------------------------------------------------------------- dimensions (m)
CORE_R, CORE_X = 2.4, (-4.0, 3.5)
FUNNEL_X, FUNNEL_R, WALL = (3.5, 10.0), (1.7, 7.5), 0.4     # throat -> mouth (outer radii)
COILS = [(12.0, 6.6), (15.5, 5.3), (19.0, 4.0)]             # magnetic coil rings: (x, radius)
COIL_HALF = 0.45
SPINE_R, SPINE_X = 0.9, (-18.0, -4.0)
TANK_X, TANK_RAD, TANK_R = (-11.5, -5.5), 2.1, 1.0
FIN_X0, FIN_ROOT_X1, FIN_TIP_X1, FIN_R = -17.5, -12.0, -14.0, 7.0
DRIVER_X, DRIVER_R = (-25.0, -18.0), 0.65
STRUT_ANGLES = [pi / 4 + k * pi / 2 for k in range(4)]

root = bpy.data.objects.new("StellarLifter", None)
root.empty_display_type = "PLAIN_AXES"
root.empty_display_size = 4.0
COL.objects.link(root)
MODEL_OBJECTS.append(root)

# ---------------------------------------------------------------- structure: core, funnel, spine, tanks, fins, mass driver
st = Part("Structure")
st.loft_x([(CORE_X[0], CORE_R), (CORE_X[1], CORE_R)], 8, mat_fn=hull)                      # core
for x in (-1.6, 1.0):
    st.loft_x([(x, CORE_R + 0.1), (x + 0.4, CORE_R + 0.1)], 8, PURPLE)                      # trim bands
st.tube_x(FUNNEL_X[0], FUNNEL_X[1], FUNNEL_R[0] - WALL, FUNNEL_R[0],                       # intake funnel
          FUNNEL_R[1] - WALL, FUNNEL_R[1], 12, BLACK, GRAPHITE, PURPLE, BLACK)
st.loft_x([(FUNNEL_X[0] - 0.05, FUNNEL_R[0] - WALL), (FUNNEL_X[0] + 0.05, FUNNEL_R[0] - WALL)],
          12, GLOW)                                                                         # glowing throat
for a in STRUT_ANGLES:                                                                      # purple ribs
    st.bar(on_axis(FUNNEL_X[0] + 0.1, FUNNEL_R[0] + 0.05, a),
           on_axis(FUNNEL_X[1] - 0.05, FUNNEL_R[1] + 0.05, a), 0.22, PURPLE)

st.loft_x([(SPINE_X[0], SPINE_R), (SPINE_X[1], SPINE_R)], 8, mat_fn=hull)                  # spine
t0, t1 = TANK_X
tmid = (t0 + t1) / 2
for a in STRUT_ANGLES:                                                                      # storage tanks
    c = (TANK_RAD * cos(a), TANK_RAD * sin(a))
    st.loft_x([(t0, 0.45), (t0 + 0.6, TANK_R), (t1 - 0.6, TANK_R), (t1, 0.45)], 8, mat_fn=hull, center=c)
    st.loft_x([(tmid - 0.25, TANK_R + 0.06), (tmid + 0.25, TANK_R + 0.06)], 8, PURPLE, center=c)
    st.bar(on_axis(tmid, SPINE_R - 0.1, a), on_axis(tmid, TANK_RAD, a), 0.35, BLACK)

FIN = [(FIN_X0, SPINE_R - 0.1), (FIN_ROOT_X1, SPINE_R - 0.1), (FIN_TIP_X1, FIN_R), (FIN_X0, FIN_R)]
STRIPE = [(FIN_X0 + 0.2, FIN_R - 0.65), (FIN_TIP_X1 - 0.3, FIN_R - 0.65),
          (FIN_TIP_X1 - 0.3, FIN_R - 0.3), (FIN_X0 + 0.2, FIN_R - 0.3)]
for k in range(4):                                                                          # radiator fins (+)
    a = k * pi / 2
    radial = on_axis(0, 1, a)
    tang = X_AXIS.cross(radial)
    st.prism(-tang * 0.08, tang * 0.08, FIN, X_AXIS, radial, BLACK)
    st.prism(-tang * 0.11, tang * 0.11, STRIPE, X_AXIS, radial, PURPLE)

st.loft_x([(DRIVER_X[0], DRIVER_R), (DRIVER_X[1], DRIVER_R)], 8, mat_fn=hull)              # mass driver
for x in (-24.0, -22.0, -20.0):
    st.annulus_x(x, x + 0.3, DRIVER_R - 0.05, DRIVER_R + 0.4, 8, PURPLE)
st.loft_x([(DRIVER_X[0] - 0.08, 0.42), (DRIVER_X[0], 0.42)], 8, GLOW)                      # muzzle
finish(st, root)

# ---------------------------------------------------------------- magnetic coil rings + struts (own object, can be animated)
coils = Part("CoilRings")
prev_x, prev_r = FUNNEL_X[1], FUNNEL_R[1]
for x, R in COILS:
    coils.tube_x(x - COIL_HALF, x + COIL_HALF, R - COIL_HALF, R + COIL_HALF,
                 R - COIL_HALF, R + COIL_HALF, 12, BLACK, GLOW, GRAPHITE, GRAPHITE)
    for a in STRUT_ANGLES:
        coils.bar(on_axis(prev_x, prev_r - 0.1, a), on_axis(x - COIL_HALF, R + COIL_HALF - 0.1, a), 0.28, BLACK)
    prev_x, prev_r = x + COIL_HALF, R + COIL_HALF
finish(coils, root)

# ---------------------------------------------------------------- plasma stream (separate so it can be toggled)
stream = Part("PlasmaStream")
stream.loft_x([(FUNNEL_X[0] + 0.1, 0.5), (COILS[0][0], 1.1), (COILS[-1][0], 1.7), (120.0, 7.0)], 8, GLOW)
stream_ob = finish(stream, root)
stream_ob.visible_shadow = False

# ---------------------------------------------------------------- stats
tris = 0
for ob in MODEL_OBJECTS:
    if ob.type == "MESH":
        ob.data.calc_loop_triangles()
        tris += len(ob.data.loop_triangles)
print(f"[lifter] parts={len(MODEL_OBJECTS) - 1} triangles={tris}")

# ---------------------------------------------------------------- export model (before adding the backdrop star)
bpy.context.view_layer.update()
for ob in bpy.context.view_layer.objects:
    ob.select_set(ob in MODEL_OBJECTS)
bpy.context.view_layer.objects.active = root
glb_path = os.path.join(OUT, "stellar_lifter.glb")
bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True)
print(f"[lifter] wrote {glb_path}")

# ---------------------------------------------------------------- backdrop star (render only, not exported)
BACKDROP = bpy.data.collections.new("Backdrop")
scene.collection.children.link(BACKDROP)
star_mat = bpy.data.materials.new("Star")
if star_mat.node_tree is None:
    try:
        star_mat.use_nodes = True
    except Exception:
        pass
sb = next(n for n in star_mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
sb.inputs["Base Color"].default_value = (*hex_lin("#FFB65C"), 1)
sb.inputs["Emission Color"].default_value = (*hex_lin("#FFB65C"), 1)
sb.inputs["Emission Strength"].default_value = 5.0
bm = bmesh.new()
bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=16, radius=45.0)
star_me = bpy.data.meshes.new("Star")
bm.to_mesh(star_me)
bm.free()
star_me.materials.append(star_mat)
for p in star_me.polygons:
    p.use_smooth = True
star = bpy.data.objects.new("Star", star_me)
star.location = (260.0, 0, 0)
star.visible_shadow = False
BACKDROP.objects.link(star)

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


add_sun("StarLight", (30, -8, 10), 4.5, (1.0, 0.86, 0.68))      # from the star's side
add_sun("Fill", (-20, -16, 12), 1.8, (0.80, 0.82, 1.0))

cam_data = bpy.data.cameras.new("Camera")
cam_data.clip_end = 400
cam = bpy.data.objects.new("Camera", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

VIEWS = {  # name: (target, azimuth deg from +X toward -Y, elevation deg, distance, lens mm, stream on)
    "hero":       ((0.0, 0, 0.0), 115, 20, 58, 35, True),
    "front":      ((-1.0, 0, 0.0), 32, 18, 56, 35, False),
    "side":       ((-1.0, 0, 0.0), 90, 6, 60, 35, True),
    "silhouette": ((-1.0, 0, 0.0), 165, 8, 60, 35, True),
}


def place_camera(target, az, el, dist, lens, stream_on):
    az, el = radians(az), radians(el)
    T = Vector(target)
    cam.location = T + dist * Vector((cos(el) * cos(az), -cos(el) * sin(az), sin(el)))
    look_at(cam, T)
    cam_data.lens = lens
    stream_ob.hide_render = not stream_on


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
        gl.inputs["Strength"].default_value = 0.6
        out = ng.nodes.new("NodeGroupOutput")
        ng.links.new(rl.outputs["Image"], gl.inputs["Image"])
        ng.links.new(gl.outputs["Image"], out.inputs["Image"])
        scene.compositing_node_group = ng
        r.use_compositing = True
        return True
    except Exception as e:  # older Blender: skip glow, model is unaffected
        print(f"[lifter] bloom skipped: {e}")
        return False


print(f"[lifter] engine={set_engine(ENGINE)} bloom={add_bloom()}")

place_camera(*VIEWS["hero"])
blend_path = os.path.join(OUT, "stellar_lifter.blend")
bpy.ops.wm.save_as_mainfile(filepath=blend_path, compress=True)
print(f"[lifter] wrote {blend_path}")

if RENDER:
    rdir = os.path.join(OUT, "renders")
    os.makedirs(rdir, exist_ok=True)
    for name, v in VIEWS.items():
        place_camera(*v)
        r.filepath = os.path.join(rdir, f"lifter_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"[lifter] rendered {r.filepath}")
    place_camera(*VIEWS["hero"])
