"""Export all evaluated HospiceCube geometry with Cycles-lit UV textures to glTF."""
from pathlib import Path
from tempfile import TemporaryDirectory
from math import pi
import sys
import bpy
import numpy as np
from mathutils import Vector, Quaternion

ROOT = Path(__file__).parent
sys.path.insert(0, str(ROOT))
from bake_fixtures import collection_mesh, bleed

scene = bpy.context.scene
preview = 'quick' in sys.argv
if scene.camera.name != 'Center wall | cube':
    raise RuntimeError('Open HospiceCube.blend before running the cube exporter.')
camera = scene.camera
lens = camera.data
prefs = bpy.context.preferences.addons['cycles'].preferences
try:
    prefs.compute_device_type = 'OPTIX'
    prefs.refresh_devices()
    for device in prefs.devices:
        device.use = device.type == 'OPTIX'
    if any(device.use for device in prefs.devices):
        scene.cycles.device = 'GPU'
except TypeError:
    pass
scene.cycles.samples = 6 if preview else 32
scene.cycles.adaptive_threshold = .095 if preview else .033
scene.cycles.use_denoising = True
scene.cycles.denoising_use_gpu = True
scene.render.use_persistent_data = True
scene.render.image_settings.color_mode = 'RGB'
scene.render.resolution_x = 1024 if preview else 1920
scene.render.resolution_y = 576 if preview else 1080
if 'geometry-only' not in sys.argv:
    scene.render.filepath = str(ROOT / ('Proof.png' if preview else 'HospiceCube.png'))
    bpy.ops.render.render(write_still=True)

# Each group retains all its evaluated bevels, profiles and curves. Only lighting is
# flattened. Keep the large inner faces on separate maps for texture resolution.
groups = {}
directions = [Vector(v) for v in ((1,0,0), (-1,0,0), (0,1,0), (0,-1,0), (0,0,1), (0,0,-1))]
plans = {
    'CenterWall': ([0], 440), 'RearWall': ([1], 440),
    'EntryWall': ([2], 440), 'WindowWall': ([3], 440),
    'Floor': ([4], 560), 'Ceiling': ([5], 400),
    'ShadeCloth': ([3], 560), 'ShadeRail': ([3, 0, 1, 4, 5], 480),
    'Window': ([3, 0, 1, 4, 5], 510), 'Door': ([2, 0, 1, 4, 5], 520),
    'Headwall': ([0, 1, 2, 3, 4, 5], 670), 'ServiceRail': ([0, 2, 3, 4, 5], 840),
    'CallStation': ([0], 840), 'BedSwitch': ([0], 840), 'ServiceKey': ([0], 840),
    **{f'BedOutlet{i}': ([0], 840) for i in range(1, 5)},
    'BackOutlet1': ([1], 840), 'BackOutlet2': ([1], 840),
    'EntrySwitch': ([2], 840), 'EntryThermostat': ([2], 840),
    'Artwork': ([0, 2, 3, 4, 5], 740), 'Television': ([1, 2, 3, 4, 5], 610),
}


def assembly(ob):
    prefix = ob.users_collection[0].name[:2]
    if prefix == '01':
        return {'Bed wall': 'CenterWall', 'Media wall': 'RearWall',
                'Plank underlay': 'Floor', 'Entry wall': 'EntryWall'}.get(ob.name, 'WindowWall')
    if prefix == '04':
        return {'Sheer alternating shade': 'ShadeCloth', 'Bottom rail': 'ShadeRail',
                'Sky behind glazing': None}.get(ob.name, 'Window')
    if prefix == '03':
        x, y = ob.location.xy
        if abs(x) > abs(y):
            return 'CenterWall' if x < 0 else 'RearWall'
        return 'EntryWall' if y < 0 else 'WindowWall'
    if prefix == '07':
        if ob.location.x > 0:
            return 'BackOutlet1' if ob.location.y > 0 else 'BackOutlet2'
        if abs(ob.location.y) < .42:
            return 'ServiceRail'
        if ob.location.z < .6:
            centers = (-1.73, -.78, .78, 1.02)
            index = min(range(4), key=lambda i: abs(centers[i] - ob.location.y))
            return f'BedOutlet{index+1}'
        if ob.location.y > 0:
            return 'ServiceKey'
        return 'BedSwitch' if ob.location.z < 1.2 else 'CallStation'
    if prefix == '10':
        if ob.name.startswith(('Thermostat', 'Inset dial', 'Set point key')):
            return 'EntryThermostat'
        if ob.name.startswith(('Switch plate', 'Rocker')):
            return 'EntrySwitch'
    return {'02':'Floor', '05':'Ceiling', '06':'Headwall',
            '08':'Artwork', '09':'Television', '10':'Door'}[prefix]


for ob in scene.objects:
    if ob.type in {'MESH', 'CURVE'}:
        # The sky lights the bake. Godot supplies the actual exterior beyond the jambs.
        label = assembly(ob)
        if label:
            groups.setdefault(label, []).append(ob)
        ob.visible_camera = False
print('Baking', sum(map(len, groups.values())), 'parts in', len(groups), 'assemblies', flush=True)
lens.type = 'ORTHO'
lens.sensor_fit = 'HORIZONTAL'
lens.clip_start = .005
scene.render.film_transparent = True
scene.render.image_settings.color_mode = 'RGBA'


def photograph(center, coords, side, density, path, extend):
    d = directions[side]
    rot = (-d).to_track_quat('-Z', 'Y')
    if side >= 4:
        rot = rot @ Quaternion((0,0,1), pi/2)
    u, v = rot @ Vector((1,0,0)), rot @ Vector((0,1,0))
    w, h = [int(np.ceil(np.ptp(coords @ a)*density))+24 for a in (u, v)]
    camera.location = center+d*5
    camera.rotation_euler = rot.to_euler()
    lens.ortho_scale = w/density
    scene.render.resolution_x, scene.render.resolution_y = w, h
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(str(path))
    px = np.empty(w*h*4, dtype=np.float32)
    img.pixels.foreach_get(px)
    bpy.data.images.remove(img)
    rgba = px.reshape(h,w,4)
    rgb = bleed(rgba) if extend else rgba[:,:,:3]
    return u, v, rgb


def pack(label, tiles, path):
    # Put thin side strips next to one another, then stack the wider faces.
    rows = []
    limit = max(2048, max(t[2].shape[1] for t in tiles.values()))
    for side in sorted(tiles, key=lambda s: -tiles[s][2].shape[0]):
        h, w = tiles[side][2].shape[:2]
        for row in rows:
            if row[0]+w <= limit:
                row[2].append((side,row[0]))
                row[0] += w
                break
        else:
            rows.append([w, h, [(side,0)]])
    width, height = max(r[0] for r in rows), sum(r[1] for r in rows)
    atlas = np.zeros((height,width,4),dtype=np.float32)
    atlas[:,:,3] = 1
    projections = {}
    y = 0
    for _, row_h, row in rows:
        for side, x in row:
            u, v, rgb = tiles[side]
            h,w = rgb.shape[:2]
            atlas[y:y+h,x:x+w,:3] = rgb
            projections[side] = (u, v, x+w/2, y+h/2)
        y += row_h
    img = bpy.data.images.new(label, width, height, alpha=False, float_buffer=False)
    img.pixels.foreach_set(atlas.ravel())
    img.filepath_raw = str(path)
    img.file_format = 'PNG'
    img.save()
    bpy.data.images.remove(img)
    return width, height, projections


def make_mesh(label, vertices, faces, center, density, mapping, path):
    width, height, projections = mapping
    mesh = bpy.data.meshes.new(label)
    mesh.from_pydata([v-center for v in vertices], [], faces)
    mesh.update()
    uv = mesh.uv_layers.new()
    for poly in mesh.polygons:
        side = max(projections, key=lambda i: directions[i].dot(poly.normal))
        u, v, cx, cy = projections[side]
        for j in poly.loop_indices:
            p = mesh.vertices[mesh.loops[j].vertex_index].co*density
            uv.data[j].uv = ((u.dot(p)+cx)/width, (v.dot(p)+cy)/height)
    mat = bpy.data.materials.new('Baked '+label)
    nodes = mat.node_tree.nodes
    nodes.clear()
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = bpy.data.images.load(str(path))
    tex.image.name = 'Cube'+label
    bg = nodes.new('ShaderNodeBackground')
    mat.node_tree.links.new(tex.outputs[0], bg.inputs[0])
    mat.node_tree.links.new(bg.outputs[0], nodes.new('ShaderNodeOutputMaterial').inputs[0])
    mesh.materials.append(mat)
    return mesh


# Only the three large wall installations have their shadows remapped with
# the wall shader. Bake clean plaster behind the other independent meshes.
detachable = [ob for label, members in groups.items()
              if label not in ('Headwall', 'Television') and not label.endswith('Wall')
              and label not in ('Floor', 'Ceiling', 'ShadeCloth', 'ShadeRail', 'Window')
              for ob in members]
with TemporaryDirectory() as tmp:
    meshes = []
    for label, (sides, density) in plans.items():
        members = groups.pop(label)
        for ob in detachable:
            ob.hide_render = label in ('CenterWall', 'RearWall', 'EntryWall', 'Floor')
        for ob in members:
            ob.visible_camera = True
        vertices, faces = collection_mesh(members)
        coords = np.array(vertices)
        center = Vector((coords.min(axis=0)+coords.max(axis=0))/2)
        if preview:
            density = int(density*.34)
        print(label, len(members), 'pieces', len(faces), 'triangles', flush=True)
        tiles = {s: photograph(center,coords,s,density,Path(tmp)/f'view{s}.png',len(sides)>1 or members[0] in detachable or label == 'ShadeCloth')
                 for s in sides}
        path = Path(tmp)/(label+'.png')
        mapping = pack(label, tiles, path)
        meshes.append((make_mesh(label,vertices,faces,center,density,mapping,path),center))
        for ob in members:
            ob.visible_camera = False
    assert not groups
    bpy.ops.object.select_all(action='DESELECT')
    for mesh, center in meshes:
        ob = bpy.data.objects.new(mesh.name, mesh)
        scene.collection.objects.link(ob)
        ob.location = center
        ob.select_set(True)
        bpy.context.view_layer.objects.active = ob
    destination = (ROOT/'proofs' if preview else ROOT.parent/'cube')/'HospiceCube.glb'
    destination.parent.mkdir(exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(destination),export_format='GLB',use_selection=True,
                              export_animations=False,export_normals=False,export_image_format='JPEG',
                              export_jpeg_quality=96,export_cameras=False,export_lights=False)
    print('Saved',destination, flush=True)
