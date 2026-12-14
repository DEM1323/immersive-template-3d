"""Rebuild the furnished shell in Blender. Metric coordinates, +Y toward the window."""
import math
import random
import sys
from pathlib import Path
from math import pi, cos, sin, radians
import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
rng = random.Random(94)
CUBE = '--cube' in sys.argv
X, Y, H = (2.0955, 2.0955, 2.286) if CUBE else (2.16, 3.12, 2.62)


def color(hexcode):
    c = bytes.fromhex(hexcode)
    return tuple(((v / 255 + .055) / 1.055) ** 2.4 if v > 10 else v / 3294.6 for v in c) + (1,)


def material(name, rgb, rough=.47, metal=0, glow=0):
    m = bpy.data.materials.new(name)
    if bpy.app.version < (5, 0, 0):
        m.use_nodes = True
    m.diffuse_color = color(rgb)
    bs = m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = color(rgb)
    bs.inputs['Roughness'].default_value = rough
    bs.inputs['Metallic'].default_value = metal
    if glow:
        bs.inputs['Emission Color'].default_value = color(rgb)
        bs.inputs['Emission Strength'].default_value = glow
    return m


def node(m, kind, x, y, **inputs):
    n = m.node_tree.nodes.new('ShaderNode' + kind)
    n.location = (x, y)
    for k, v in inputs.items():
        if isinstance(v, bpy.types.NodeSocket):
            m.node_tree.links.new(v, n.inputs[k])
        else:
            n.inputs[k].default_value = v
    return n


def connect(m, socket, dst):
    m.node_tree.links.new(socket, m.node_tree.nodes['Principled BSDF'].inputs[dst])


def ramp(m, f, stops, x=-510, y=370):
    n = node(m, 'ValToRGB', x, y, Fac=f)
    cr = n.color_ramp
    cr.elements.remove(cr.elements[1])
    for i, (pos, rgb) in enumerate(stops):
        e = cr.elements.new(pos) if i else cr.elements[0]
        e.position, e.color = pos, color(rgb)
    cr.interpolation = 'EASE'
    return n.outputs[0]


def math_node(m, op, a, b, x, y):
    n = node(m, 'Math', x, y)
    n.operation = op
    for i, s in enumerate((a, b)):
        if isinstance(s, bpy.types.NodeSocket):
            m.node_tree.links.new(s, n.inputs[i])
        else:
            n.inputs[i].default_value = s
    return n.outputs[0]


def wood(name, colors, axis=1, gloss=.37, variation=.20):
    m = material(name, colors[1], gloss)
    coords = node(m, 'TexCoord', -1980, 540).outputs['Object']
    phase = node(m, 'ObjectInfo', -1980, -300).outputs['Random']
    seed = math_node(m, 'MULTIPLY', phase, 95, -1730, -220)
    def grain(scales, y, distortion):
        scales[axis] *= .1
        v = node(m, 'VectorMath', -1470, y)
        v.operation = 'MULTIPLY'
        v.inputs[1].default_value = scales
        m.node_tree.links.new(coords, v.inputs[0])
        n = node(m, 'TexNoise', -1240, y, Vector=v.outputs[0], Scale=1, Detail=3.6,
                 Roughness=.58, Distortion=distortion)
        n.noise_dimensions = '4D'
        m.node_tree.links.new(seed, n.inputs['W'])
        return n.outputs[0]
    field = grain([18, 18, 18], 660, .42)
    pores = grain([255, 255, 255], 130, .30)
    # Repeated contour bands in a slowly varying field produce cut growth rings.
    rings = math_node(m, 'SINE', math_node(m, 'MULTIPLY', field, 96, -1010, 650), 0, -810, 650)
    lines = math_node(m, 'MULTIPLY', rings, .032, -625, 670)
    body = math_node(m, 'MULTIPLY', field, .69, -835, 430)
    fiber = math_node(m, 'MULTIPLY', pores, .31, -1010, 115)
    value = math_node(m, 'ADD', body, fiber, -617, 340)
    offset = math_node(m, 'MULTIPLY', phase, variation, -1010, -215)
    v = math_node(m, 'ADD', value, offset, -435, 270)
    v = math_node(m, 'ADD', v, lines, -245, 570)
    mid = .50 + variation / 2
    albedo = ramp(m, v, list(zip((mid-.24, mid-.1, mid+.026, mid+.21), colors)), -30, 650)
    bs = m.node_tree.nodes['Principled BSDF']
    bs.location = (300, 260)
    m.node_tree.nodes['Material Output'].location = (650, 260)
    if name.startswith('Amber'):
        # Sparse knot eyes, changing independently with each plank.
        knot = grain([14, 55, 14], -630, .35)
        tint = ramp(m, knot, [(.254, '461e14'), (.283, '723e27'), (.302, 'dcb795'),
                               (.314,'a4785e'), (.34, 'f5e2d8'), (.38, 'ffffff')], -820, -572)
        knot_mix = node(m, 'MixRGB', 244, 640)
        knot_mix.blend_type = 'MULTIPLY'
        knot_mix.inputs[0].default_value = .86
        m.node_tree.links.new(albedo, knot_mix.inputs[1])
        m.node_tree.links.new(tint, knot_mix.inputs[2])
        albedo = knot_mix.outputs[0]
        bs.location.x += 245
        m.node_tree.nodes['Material Output'].location.x += 245
    connect(m, albedo, 'Base Color')
    connect(m, node(m, 'Bump', -100, 35, Height=pores, Strength=.16, Distance=.00013).outputs[0], 'Normal')
    connect(m, math_node(m, 'ADD', math_node(m, 'MULTIPLY', field, .24, -550, -120),
                         gloss-.12, 40, -180), 'Roughness')
    bs.inputs['Specular IOR Level'].default_value = .075 if axis == 1 else .19
    return m


def stipple(name, rgb, scale, strength):
    m = material(name, rgb, .76)
    n = node(m, 'TexNoise', -780, 150, Vector=node(m, 'TexCoord', -1000, 50).outputs['Object'],
             Scale=scale, Detail=2)
    connect(m, node(m, 'Bump', -465, 0, Height=n.outputs[0], Strength=strength,
                    Distance=.00036).outputs[0], 'Normal')
    return m


def section(name):
    global group
    group = bpy.data.collections.new(name)
    scene.collection.children.link(group)


def finish(name, mesh, xyz, mat, bevel=0, rot=(0, 0, 0)):
    ob = bpy.data.objects.new(name, mesh)
    group.objects.link(ob)
    ob.location = xyz
    ob.rotation_euler = rot
    if mat:
        mesh.materials.append(mat)
    if bevel:
        b = ob.modifiers.new('Eased edge', 'BEVEL')
        b.width, b.segments, b.harden_normals = bevel, 3, True
        ob.modifiers.new('Face normals', 'WEIGHTED_NORMAL')
    return ob


def shape(name, bm, xyz, mat, bevel, rot):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return finish(name, me, xyz, mat, bevel, rot)


def box(name, xyz, size, mat, bevel=0, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts[:])
    return shape(name, bm, xyz, mat, bevel, rot)


def disk(name, xyz, r, h, mat, rot=(0, 0, 0), bevel=0, n=40):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=r, radius2=r, depth=h)
    for f in bm.faces:
        f.smooth = len(f.verts) == 4
    return shape(name, bm, xyz, mat, bevel, rot)


def tube(name, points, r, mat, cyclic=False):
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '3D'
    cu.bevel_depth = r
    cu.bevel_resolution = 3
    cu.use_fill_caps = True
    spline = cu.splines.new('POLY')
    spline.points.add(len(points)-1)
    for p, v in zip(spline.points, points):
        p.co = (*v, 1)
    spline.use_cyclic_u = cyclic
    return finish(name, cu, (0, 0, 0), mat)


def panel(name, x, thickness, yz, mat, bevel=.002):
    bm = bmesh.new()
    f = bm.faces.new([bm.verts.new((x-thickness/2, y, z)) for y, z in yz])
    result = bmesh.ops.extrude_face_region(bm, geom=[f])
    bmesh.ops.translate(bm, verts=[v for v in result['geom'] if isinstance(v, bmesh.types.BMVert)],
                        vec=(thickness, 0, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return shape(name, bm, (0, 0, 0), mat, bevel, (0, 0, 0))


def light(name, xyz, target, watts, rgb, width, height=None, spread=155):
    data = bpy.data.lights.new(name, 'AREA')
    ob = finish(name, data, xyz, None)
    ob.rotation_euler = (Vector(target)-Vector(xyz)).to_track_quat('-Z', 'Y').to_euler()
    data.energy = watts
    data.color = color(rgb)[:3]
    data.shape = 'RECTANGLE' if height else 'DISK'
    data.size = width
    if height:
        data.size_y = height
    data.spread = radians(spread)
    return ob


wall = stipple('Warm wheat | eggshell', 'c6b794', 450, .15)
tile = stipple('Mineral fiber | ivory', 'e1dcd0', 340, .40)
grid = material('Ceiling T-bar', 'c6bca8')
joint = material('Reveal shadow', '33261f')
white = material('Almond porcelain', 'eee5d4', .33)
black = material('Graphite', '151416', .27)
red = material('Emergency circuit | red', 'a12b21', .37)
steel = material('Satin nickel', 'bbb9ad', .25, .8)
chrome = material('Polished fittings', 'dad7cf', .14, .94)
brass = material('Antique brass', 'c19757', .33, .73)
lens = material('Warm opal diffuser', 'fff4e4', .3, 0, 14)
maple = wood('Amber maple | satin planks', ['562416','8c452a','a45a36','bc7646'], 1, .271, .134)
cherry = ['36130d', '582418', '733624', '9b5030']
trim_x, trim_y, trim_z = [wood('Cherry | ' + a, cherry, i, .43, .071) for i, a in enumerate('XYZ')]
facing_x, facing_y = (0, pi/2, 0), (pi/2, 0, 0)

section('01   Architecture')
box('Plank underlay', (0, 0, -.05), (X*2+.1, Y*2+.1, .06), joint)
box('Bed wall', (-X-.06, 0, H/2), (.12, 2*Y+.1, H+.02), wall)
box('Media wall', (X+.06, 0, H/2), (.12, 2*Y+.1, H+.02), wall)
box('Entry wall', (0, -Y-.06, H/2), (X*2, .12, H+.02), wall)
wx, ww, sill, top = -.6, 2.21, .222, H-.16
for a, b, z0, z1 in [(-X, wx-ww/2, 0, H), (wx+ww/2, X, 0, H),
                     (wx-ww/2, wx+ww/2, 0, sill), (wx-ww/2, wx+ww/2, top, H)]:
    box('Window reveal', ((a+b)/2, Y+.10, (z0+z1)/2), (b-a, .2, z1-z0), wall)
section('02   Staggered maple floor')
pw = 2*X/36
for i in range(36):
    start = -Y
    end = start + rng.uniform(.28, 1.32)
    while start < Y:
        if end > Y-.18:
            end = Y
        box('Maple strip %02d' % (i+1), (-X+pw*(i+.5), (start+end)/2, -.010),
            (pw-.00016, end-start-.00019, .020), maple, .00036)
        start = end
        end += rng.uniform(.80, 1.56)

section('03   Milled cherry casings')
for i, (width, depth) in enumerate([(2*X, Y), (2*Y, X), (2*X, Y), (2*Y, X)]):
    for label, z, h, d, rad in [
            ('Baseboard', .054, .108, .017, .002), ('Shoe', .012, .024, .026, .005),
            ('Bead', .104, .012, .022, .005), ('Ogee cap', .118, .018, .014, .005),
            ('Crown foot', H-.149, .023, .026, .005), ('Cove fascia', H-.082, .114, .044, .005),
            ('Crown bead', H-.111, .016, .054, .006), ('Cove step', H-.052, .042, .072, .006),
            ('Crown lip', H-.017, .034, .104, .007)]:
        offset = (1 if i < 2 else -1)*(depth-d/2)
        if i % 2:
            box(label, (offset, 0, z), (d, width, h), trim_y, rad)
        else:
            box(label, (0, offset, z), (width, d, h), trim_x, rad)


section('04   Window | privacy shade')
box('Apron', (wx, Y-.012, sill-.045), (ww+.044, .026, .080), trim_x, .004)
box('Window stool', (wx, Y+.048, sill), (ww+.109, .24, .037), trim_x, .006)
box('Bullnose', (wx, Y-.069, sill-.002), (ww+.11, .016, .030), trim_x, .007)
for sign in (-1, 1):
    box('Recessed jamb', (wx+sign*(ww/2-.016), Y+.096, (top+sill)/2),
        (.032, .19, top-sill), white, .003)
box('Sky behind glazing', (wx, Y+.205, (top+sill)/2), (ww, .012, top-sill),
    material('Daylight', 'fff7ea', .55, 0, 4.0))
box('Roller housing', (wx, Y-.012, top-.015), (ww+.035, .109, .071), trim_x, .008)
disk('Bottom rail', (wx, Y-.007, sill+.064), .015, ww-.02, white, facing_x, .003)
# Soft mullion silhouettes behind a two-layer striped roller shade.
fabric = material('Linen | translucent day and night weave', '856345', .64)
uv = node(fabric, 'TexCoord', -2050, 600).outputs['Generated']
split = node(fabric, 'SeparateXYZ', -1840, 600, Vector=uv)
def shade_field(socket, points, y):
    return ramp(fabric, socket, [(v, c*3) for v, c in points], -1580, y)
bars = shade_field(split.outputs[0], [
    (0,'81'), (.06,'ff'), (.28,'ff'), (.326,'bb'), (.38,'ff'), (.61,'ff'),
    (.675,'bb'), (.73,'ff'), (.93,'ff'), (1,'79')], 360)
cross = shade_field(split.outputs[2], [
    (0,'c0'), (.04,'ff'), (.107,'ff'), (.137,'ae'), (.189,'ff'),
    (.705,'ff'), (.764,'ae'), (.811,'ff'), (.93,'df'), (1,'77')], 20)
stripe = math_node(fabric, 'FRACT', math_node(fabric, 'MULTIPLY', split.outputs[2], 17,
                   -1540, 940), 0, -1310, 960)
weave = ramp(fabric, stripe, [(0,'a17e55'), (.08,'cdab7d'), (.24,'eed7a4'),
       (.56,'f3dfb6'), (.66,'fff8e1'), (.89,'fff8df'), (.96,'d1aa75'), (1,'a17e55')], -1040, 950)
transmission = math_node(fabric, 'MULTIPLY', bars, cross, -1180, 380)
mix = node(fabric, 'MixRGB', -640, 570)
mix.blend_type = 'MULTIPLY'
mix.inputs[0].default_value = .90
fabric.node_tree.links.new(weave, mix.inputs[1])
fabric.node_tree.links.new(transmission, mix.inputs[2])
connect(fabric, mix.outputs[0], 'Emission Color')
fabric.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value = 4.45
box('Sheer alternating shade', (wx, Y-.006, (top+sill+.068)/2),
    (ww-.022, .007, top-sill-.068), fabric, .002)
for sign in (-1, 1):
    x = wx+sign*(ww/2+.01)
    tube('Tension cord', [(x, Y-.031, sill+.075), (x, Y-.031, top)], .002, white)
light('Diffused window light', (wx, Y-.046, H/2+.11), (wx, 0, 1.39), 21 if CUBE else 29, 'fff8e7', 2.10, H-.41).data.specular_factor = .03

section('05   Acoustic grid | recessed fixtures')
box('Ceiling backing', (0, 0, H+.06), (X*2+.1, 2*Y+.1, .075), joint)
rows = 7 if CUBE else 10
dx, dy = X*2/7, Y*2/rows
for i in range(7):
    for j in range(rows):
        box('Acoustic tile', ((i-3)*dx, (j-(rows-1)/2)*dy, H+.012),
            (dx-.014, dy-.014, .022), tile, .002)
for i in range(8):
    box('Main tee', (-X+dx*i, 0, H), (.016, Y*2, .005), grid, .0007)
for i in range(rows+1):
    box('Cross tee', (0, -Y+dy*i, H+.0002), (2*X, .016, .005), grid, .0007)
for x in [-2*dx, 2*dx]:
    for y in ([dy*2, -dy*2] if CUBE else [dy*2.5, -dy*2.5]):
        disk('Downlight | bezel', (x, y, H-.005), .111, .012, white, bevel=.003, n=64)
        disk('Downlight | baffle', (x, y, H-.011), .097, .005, steel, bevel=.002, n=64)
        disk('Downlight | opal glass', (x, y, H-.014), .089, .003, lens, n=64)
        light('Recessed pool', (x, y, H-.025), (x*1.15, y, 0), 24 if CUBE else (36 if y>0 else 50),
              'ffe3b9' if x < 0 else 'edfdfb', .172, spread=100)
for y in ([dy*2, -dy*2] if CUBE else [dy*3.5, -dy*3.5]):
    box('Linear diffuser flange', (0, y, H-.007), (1.193, .139, .018), grid, .003)
    box('Linear diffuser slot', (0, y, H-.017), (1.156, .106, .004), joint)
    for k in range(4):
        box('Directional vane', (0, y+(k-1.5)*.024, H-.02), (1.147, .008, .007), steel, .001)
disk('Ceiling speaker', (-dx, dy*(1 if CUBE else 2.5), H-.005), .09, .013, white, bevel=.003)
disk('Mesh grille', (-dx, dy*(1 if CUBE else 2.5), H-.012), .077, .003, stipple('Perforated grille','aba595',650,.75))
for i in range(3):
    disk('Detector shroud', (dx, -(.0 if CUBE else .5)*dy, H-.011-i*.014), .078-.009*i, .015,
         grid if i == 1 else white, bevel=.003)
for i in range(18):
    a = i*2*pi/18
    box('Detector vents', (dx+.069*cos(a), -(.0 if CUBE else .5)*dy+.069*sin(a), H-.025),
        (.002, .007, .008), joint, .0005, (0, 0, a))
box('Sprinkler escutcheon', (2*dx, dy*(1 if CUBE else .5), H-.009), (.112, .112, .019), white, .003)
disk('Pendant sprinkler', (2*dx, dy*(1 if CUBE else .5), H-.022), .024, .023, steel, bevel=.004)

section('06   Headwall | arch and concealed light')
# The lower valance is a continuous arched board between the two cheeks.
lo, hi = -.51, 2.86
arch = [(lo, 2.075), (lo, 1.756), (.21 if CUBE else .13, 1.756)]
for j in range(1, 65):
    t = j/64
    arch.append(((.21 if CUBE else .13)+1.93*t, 1.756+.150*(4*t*(1-t))**.86))
arch += [(2.44, 1.756), (2.44, 2.075)]
panel('Cherry arch valance', -X+.325, .041, arch, trim_y, .004)
box('Canopy top', (-X+.173, (lo+hi)/2, 2.083), (.349, hi-lo, .056), trim_y, .005)
box('Stepped canopy cornice', (-X+.18, (lo+hi)/2, 2.123), (.373, hi-lo+.036, .05), trim_y, .005)
box('Under cornice reveal', (-X+.172, (lo+hi)/2, 2.052), (.354, hi-lo+.008, .013), trim_y, .002)
for y, w in ([(lo+.36, .72), (2.29,.30)] if CUBE else [(lo+.32, .64), (2.25, .38)]):
    box('Concealed chase', (-X+.15, y, 1.91), (.301, w-.005, .308), trim_x, .004)
    box('Cheek return', (-X+.159, y-w/2+.012, 1.91), (.31, .024, .31), trim_x, .003)
box('Reading light housing', (-X+.155, 1.10, 2.02), (.19, 1.65, .061), white, .008)
box('Prismatic lens', (-X+.15, 1.10, 1.985), (.153, 1.56, .017), lens, .005)
light('Concealed reading light', (-X+.193, 1.1, 1.97), (-X-.02, 1.1, 1.45),
      13, 'fff6ed', .114, 1.43, spread=119)
# Divided-light cupboard at the window end.
glass = material('Reeded opal glass', 'a79676', .224, .29)
box('End cupboard', (-X+.144, 2.65, 1.895), (.289, .42, .389), trim_z, .004)
box('Cupboard glazing', (-X+.304, 2.65, 1.892), (.023, .39, .34), glass, .003)
for j in range(18):
    box('Glass reed', (-X+.315, 2.473+.020*j, 1.892), (.003, .005, .307), glass, .001)
for j in [-1, 0, 1]:
    w = .041 if j else .013
    box('Door stile', (-X+.327, 2.65+.186*j, 1.892), (.036, w, .395), trim_z, .002)
    box('Door rail', (-X+.328, 2.65, 1.892+.176*j), (.036, .387, w), trim_y, .002)
disk('Cupboard knob', (-X+.356, 2.487, 1.883), .012, .028, brass, facing_x, .002)




# Align the millwork with the service rail as a single installation.
for part in group.objects:
    part.scale.y *= .82
    if CUBE:
        if part.name.startswith(('Reading light', 'Prismatic lens', 'Concealed reading')):
            part.location.y = (lo+hi)/2
        part.location.y = (part.location.y - (lo+hi)/2)*.82
    else:
        part.location.y = (part.location.y-lo)*.82+.087
    part.location.z -= .308

section('07   Service rail and wall fittings')
def outlet(x, y, z, mat=white, switch=False):
    s = 1 if x < 0 else -1
    box('Beveled wall plate', (x+s*.005, y, z), (.010, .083, .127), mat, .004)
    if switch:
        box('Rocker surround', (x+s*.011, y, z), (.008, .041, .073), grid, .003)
        box('Rocker switch', (x+s*.015, y, z), (.007, .036, .068), mat, .002, (0,.082,0))
    else:
        for h in (z-.025, z+.025):
            disk('Duplex insert', (x+s*.011, y, h), .0185, .005, mat, facing_x, .001)
            for j in (-1, 1):
                box('Contact', (x+s*.014, y+.006*j, h+.004), (.001, .002, .008), joint)
            disk('Ground', (x+s*.014, y, h-.007), .0025, .001, joint, facing_x, n=12)
        disk('Plate screw', (x+s*.011, y, z), .0026, .0015, steel, facing_x, n=12)


if CUBE:
    for y in [-1.73, -.78, .78, 1.02]:
        outlet(-X, y, .404, red if y > 0 else white)
    outlet(-X, -.78, 1.06, switch=True)
else:
    for y in [-.47, 1.46, 2.41, 2.66]:
        outlet(-X, y, .404, red if y > 2 else white)
    outlet(-X, 1.46, 1.06, switch=True)
outlet(X, 1.89, .415)
outlet(X, -1.88, .415)
if not CUBE:
    outlet(-X, -2.17, .406)
key_y = 1.23 if CUBE else 2.928
call_y = -.82 if CUBE else .67
box('Accessory plate', (-X+.006, key_y, .957), (.012, .084, .132), steel, .004)
disk('Service key', (-X+.021, key_y, .975), .022, .024, black, facing_x, .002)
disk('Key socket', (-X+.035, key_y, .975), .014, .004, chrome, facing_x)
box('Call station base', (-X+.018, call_y, 1.34 if CUBE else 1.394), (.045, .17, .154), white, .009)
for i in [-1, 1]:
    disk('Nurse call jack', (-X+.055, call_y+i*.038, 1.352 if CUBE else 1.406), .027, .032, grid, facing_x, .004)
    disk('Jack inset', (-X+.073, call_y+i*.038, 1.352 if CUBE else 1.406), .012, .006, steel, facing_x)
    disk('Port', (-X+.077, call_y+i*.038, 1.352 if CUBE else 1.406), .006, .003, black, facing_x)
cy, cz = (0, 1.35) if CUBE else (1.816, 1.395)
box('Headwall service fascia', (-X+.027, cy, cz), (.055, .698, .145), steel, .006)
for d in [-.064, .064]:
    box('Retaining channel', (-X+.061, cy, cz+d), (.016, .697, .014), chrome, .002)
green = material('Oxygen green', '247c58', .29)
for i in range(4):
    y = cy+(i-1.5)*.159
    box('Gas terminal plate', (-X+.06, y, cz), (.012, .14, .11), white if i<2 else steel, .003)
    for depth, r, mat in [(.072,.041,chrome), (.085,.034,[white,black,brass,green][i]),
                          (.099,.025,steel), (.114,.021,chrome), (.122,.013,black)]:
        disk('Indexed coupling', (-X+depth, y, cz), r, .017, mat, facing_x, .001, 8 if depth==.099 else 32)
    box('Index tab', (-X+.089, y, cz-.038), (.019, .037, .018), black, .002)
    for sign in [-1, 1]:
        disk('Captive screw', (-X+.067, y+.058*sign, cz+.036*sign), .003, .003, chrome, facing_x, n=12)
for i in [0, 3]:
    y = cy+(i-1.5)*.159
    disk('Regulator collar', (-X+.148, y, cz), .024, .065, chrome, facing_x, .003)
    disk('Flow tube', (-X+.151, y, cz+.064), .011, .117, white, bevel=.003)
    disk('Valve body', (-X+.151, y, cz-.013), .019, .073, chrome, bevel=.003)
    disk('Flow control', (-X+.182, y, cz-.024), .019, .052, black if not i else green, facing_x, .003)
    for j in range(6):
        disk('Gauge graduation', (-X+.151, y, cz+.036+.012*j), .0113, .0013, steel)

section('08   Ladybird print')
ebony = material('Ebonized walnut', '261813', .34)
vermilion = material('Vermilion ink', 'c0391c', .72)
ink = material('Carbon ink', '261d1b', .8)
matte = material('Terracotta mount', 'a33d27', .76)
art_y, art_z = -.54, 1.52
box('Frame backing', (-X+.014, art_y, art_z), (.029,.752,.588), ebony, .003)
for sign in (-1,1):
    for depth, w, offset, m in [(.034,.042,0,ebony), (.041,.009,.023,trim_y), (.034,.007,.030,brass)]:
        box('Frame stile', (-X+depth, art_y+sign*(.352-offset), art_z), (.026,w,.588-2*offset), m,.003)
        box('Frame rail', (-X+depth, art_y, art_z+sign*(.273-offset)), (.026,.746-2*offset,w), m,.003)
for d, w, h, m in [(.030,.664,.498,matte), (.031,.54,.374,white), (.032,.506,.34,ink)]:
    box('Rag paper', (-X+d, art_y, art_z), (.001,w,h), m)
def print_oval(u, v, a, b, theta, m, depth):
    points = []
    for i in range(64):
        r = i*pi/32
        points.append((art_y+u+a*cos(r)*cos(theta)-b*sin(r)*sin(theta),
                       art_z+v+b*sin(r)*cos(theta)+a*cos(r)*sin(theta)))
    panel('Screen print', -X+depth, .0001, points, m, 0)
for i in range(7):
    t = i/6
    print_oval(-.221+t*.363, -.128+.259*t, .045, .013, -.48 if i%2 else .99, grid, .033)
print_oval(.089,-.008,.104,.09,-.28,vermilion,.034)
print_oval(.169,.024,.047,.065,.27,ink,.0343)
for v in [-.041,.041]:
    print_oval(.065,v,.028,.026,.2,ink,.0346)
    print_oval(.192,v+.022,.009,.008,.2,white,.0346)
    tube('Ink tendril', [(-X+.0348,art_y+.192+.038*sin(i*.15),art_z+.02+v*(1+1.1*i/14))
                          for i in range(15)], .0017, grid)
tube('Botanical line', [(-X+.0335, art_y-.233+i*.012, art_z-.148+.011*i+.018*sin(.22*i))
                       for i in range(30)], .0017, grid)

if CUBE:
    # Keep the print within the narrow reveal beside the centered canopy.
    for part in group.objects:
        part.scale.y *= .68
        part.scale.z *= .68
        part.location.y = -1.735 + .68*(part.location.y-art_y)
        part.location.z = 1.16 + .68*(part.location.z-art_z)

section('09   Wall-mounted television')
tv_y, tv_z = (0, 1.48) if CUBE else (.497, 1.546)
screen = material('Off screen | tinted glass', '09090b', .045, .065)
screen.node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value = .25
box('VESA bracket', (X-.049, tv_y, tv_z), (.099,.45,.25),black,.009)
box('Electronics enclosure', (X-.094, tv_y, tv_z), (.052,.859,.429),black,.016)
box('Rounded bezel', (X-.126, tv_y, tv_z), (.038,1.105,.639),black,.009)
box('Smoked glass', (X-.147, tv_y, tv_z+.006), (.005,1.077,.606), screen, .002)
box('Lower trim', (X-.146, tv_y, tv_z-.313), (.005,1.096,.004),steel,.001)
box('Receiver tab', (X-.137, tv_y-.44, tv_z-.32), (.021,.056,.011),black,.002)
disk('Standby light', (X-.148, tv_y-.44, tv_z-.321), .0017, .003,
     material('Standby', 'b61509', .28, 0, 2), facing_x)

section('10   Entry | inferred wall')
door_x = .91
door = wood('Cherry veneer | door', ['54220e','78381c','914925','a96432'], 2, .42, .045)
box('Shadowline', (door_x,-Y+.027,1.061), (1.179,.058,2.122),joint,.003)
box('Flush door', (door_x,-Y+.05,1.059), (1.162,.034,2.10),door,.004)
for sign in (-1,1):
    box('Door casing', (door_x+sign*.634,-Y+.05,1.09), (.091,.104,2.18),trim_z,.005)
    box('Casing bead', (door_x+sign*.667,-Y+.104,1.09), (.016,.015,2.18),trim_z,.005)
box('Door header', (door_x,-Y+.052,2.16), (1.36,.107,.088),trim_x,.005)
box('Header cap', (door_x,-Y+.056,2.206), (1.395,.117,.024),trim_x,.004)
box('Kick plate', (door_x,-Y+.068,.138), (1.09,.005,.215),steel,.002)
for u in [-.51,0,.51]:
    for v in [.049,.223]:
        disk('Countersunk rivet', (door_x+u,-Y+.072,v),.004,.002,chrome,facing_y,n=12)
for z in [.24, 1.04, 1.90]:
    disk('Hinge barrel', (door_x+.583,-Y+.084,z),.009,.112,steel,bevel=.001)
for z in [1.0, 1.144]:
    disk('Escutcheon', (door_x-.495,-Y+.076,z),.041,.017,steel,facing_y,.003)
disk('Lock cylinder', (door_x-.495,-Y+.09,1.144),.016,.016,chrome,facing_y,.002)
box('Privacy thumbturn', (door_x-.495,-Y+.107,1.144), (.044,.016,.012),steel,.003)
tube('Return lever', [(door_x+x, -Y+y, 1.0) for x,y in
    [(-.495,.082),(-.495,.134),(-.491,.143),(-.48,.148),(-.379,.148),(-.367,.143),
     (-.363,.133),(-.363,.108)]],.011, steel)
box('Switch plate', (door_x-.877,-Y+.006,1.118),(.129,.012,.126),white,.005)
for offset in [-.026,.026]:
    box('Rocker', (door_x-.877+offset,-Y+.016,1.118),(.033,.011,.066),white,.002,(.1,0,0))
box('Thermostat', (-.571,-Y+.018,1.44),(.149,.04,.10),white,.01)
box('Inset dial', (-.585,-Y+.039,1.44),(.082,.004,.049),material('LCD','555a4b'),.002)
for h in [1.43,1.45]:
    disk('Set point key', (-.52,-Y+.04,h),.008,.004,grid,facing_y)

section('10B   Bounced light')
light('Warm reflection', (-1.10,-.67,1.29), (-X,-.30,.62), 6 if CUBE else 12, 'ffcf86', .87, .72, spread=105)
light('Entry bounce', (-.34,-Y+.2,1.51), (-1.36,1.85,1.24), 16 if CUBE else 29, 'ffe4c5', 1.9, 1.35)
light('Wall wash', (1.38, .87, H-.027), (X, 1.08, 1.68), 8, 'ecfff1', .39, spread=92)
light('Reflected daylight', (.95, .43, 1.87), (1.40, Y, 1.15), 12, 'eaf6ff', 1.15, 1.1)
section('11   Photography')
world = bpy.data.worlds.new('Studio black')
scene.world = world
world.color = (.03, .03, .03)
scene.render.engine = 'CYCLES'
scene.cycles.samples = 64
scene.cycles.max_bounces = 7
scene.cycles.diffuse_bounces = 4
scene.cycles.glossy_bounces = 3
scene.cycles.use_denoising = True
scene.cycles.sample_clamp_indirect = 3
scene.view_settings.view_transform = 'AgX'
scene.view_settings.look = 'AgX - Medium High Contrast'
scene.view_settings.exposure = -1.06
scene.render.resolution_percentage = 100
scene.render.resolution_x, scene.render.resolution_y = 1500, 998
camera = finish('Reference photograph', bpy.data.cameras.new('Wide angle'), (.32, -2.31, 1.424), None)
camera.rotation_euler = (radians(77.8), 0, radians(10.65))
camera.data.lens = 18.5
camera.data.clip_start = .025
if CUBE:
    for part in bpy.data.collections['10   Entry | inferred wall'].objects:
        part.location.z *= .942
        part.scale.z *= .942
    camera.name = 'Center wall | cube'
    camera.location = (0, 0, H/2)
    camera.rotation_euler = (pi/2, 0, pi/2)
    camera.data.lens = 18
    scene.render.resolution_y = 844
scene.camera = camera
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == 'VIEW_3D':
            space = area.spaces.active
            space.region_3d.view_perspective = 'CAMERA'
            space.overlay.show_overlays = False
            space.shading.color_type = 'MATERIAL'
            space.shading.light = 'STUDIO'
            space.shading.show_cavity = True
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / ("HospiceCube.blend" if CUBE else "HospiceRoom.blend")), compress=True)
