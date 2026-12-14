"""Bake the deep wall fixtures from six directions, retaining their actual geometry."""
from pathlib import Path
from tempfile import TemporaryDirectory
from mathutils import Vector, Quaternion
from math import pi
import bpy
import numpy as np


def fixtures():
    prefixes = {'06 ': 'Headwall', '08 ': 'Artwork', '09 ': 'Television'}
    return {prefixes[c.name[:3]]: list(c.objects) for c in bpy.context.scene.collection.children
            if c.name[:3] in prefixes}


def collection_mesh(objects):
    graph = bpy.context.evaluated_depsgraph_get()
    vertices, faces = [], []
    for ob in objects:
        if ob.type not in ('MESH', 'CURVE'):
            continue
        evaluated = ob.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        mesh.calc_loop_triangles()
        start = len(vertices)
        vertices.extend(evaluated.matrix_world @ v.co for v in mesh.vertices)
        faces.extend(tuple(i+start for i in t.vertices) for t in mesh.loop_triangles)
        evaluated.to_mesh_clear()
    return vertices, faces


def bleed(pixels):
    # Extend foreground color past UV boundaries for filtering at a distance.
    rgb = pixels[:, :, :3].copy()
    valid = pixels[:, :, 3] > .49
    for _ in range(8):
        for axis in [0, 1]:
            for step in [-1, 1]:
                mask = ~valid & np.roll(valid, step, axis=axis)
                rgb[mask] = np.roll(rgb, step, axis=axis)[mask]
                valid |= mask
    return rgb


def bake(folder, render, quick):
    scene = bpy.context.scene
    camera = scene.camera
    cam = camera.data
    cam.type = 'ORTHO'
    cam.shift_y = 0
    cam.clip_start = .005
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    # Isolate only primary rays. Other objects still cast shadows and reflect.
    for ob in scene.objects:
        if ob.type in ('MESH', 'CURVE'):
            ob.visible_camera = False
    tile_density = 235 if quick else 700
    directions = [Vector(v) for v in [(1,0,0), (-1,0,0), (0,1,0), (0,-1,0), (0,0,1), (0,0,-1)]]
    for label, members in fixtures().items():
        for ob in members:
            ob.visible_camera = True
        vertices, faces = collection_mesh(members)
        coords = np.array(vertices)
        center = Vector((coords.min(axis=0)+coords.max(axis=0))/2)
        tiles = []
        with TemporaryDirectory() as tmp:
            for i, d in enumerate(directions):
                rot = (-d).to_track_quat('-Z', 'Y')
                if i >= 4:
                    rot = rot @ Quaternion((0,0,1), pi/2)
                u, v = rot @ Vector((1,0,0)), rot @ Vector((0,1,0))
                w = int(np.ptp(coords @ u)*tile_density) + 32
                h = int(np.ptp(coords @ v)*tile_density) + 32
                camera.location = center + d*4
                camera.rotation_euler = rot.to_euler()
                cam.ortho_scale = w/tile_density
                path = Path(tmp)/f'{label}{i}.png'
                render(path, w, h)
                image = bpy.data.images.load(str(path))
                px = np.empty(w*h*4, dtype=np.float32)
                image.pixels.foreach_get(px)
                tiles.append((u, v, bleed(px.reshape(h, w, 4))))
                bpy.data.images.remove(image)
        for ob in members:
            ob.visible_camera = False
        # Opposing faces share a row. Lay out each pair side by side.
        width = max(2*tile.shape[1] for _, _, tile in tiles)
        height = sum(tile.shape[0] for _, _, tile in tiles[::2])
        atlas = np.zeros((height, width, 4), dtype=np.float32)
        atlas[:, :, 3] = 1
        projections = []
        y = 0
        for i, (u, v, tile) in enumerate(tiles):
            h, w = tile.shape[:2]
            x = (i%2)*w
            atlas[y:y+h, x:x+w, :3] = tile
            projections.append((u, v, x+w/2, y+h/2))
            if i%2:
                y += h
        # The source PNG pixels are already display encoded. A float image would
        # apply an additional linear-to-display conversion when saving the atlas.
        img = bpy.data.images.new(label, width, height, alpha=False, float_buffer=False)
        img.pixels.foreach_set(atlas.ravel())
        img.filepath_raw = str(folder/(label+'.png'))
        img.file_format = 'PNG'
        img.save()
        bpy.data.images.remove(img)
        # OBJ has one indexed UV per vertex per projection. Blender +Y becomes Godot -Z.
        with open(folder/(label+'.obj'), 'w', encoding='ascii') as obj:
            print('o', label, file=obj)
            for x, y, z in vertices:
                print(f'v {x:.6f} {z:.6f} {-y:.6f}', file=obj)
            indices = {}
            for face in faces:
                a, b, c = [vertices[j] for j in face]
                normal = (b-a).cross(c-a)
                if normal.length < 1e-10:
                    continue
                side = max(range(6), key=lambda i: directions[i].dot(normal))
                u, v, cx, cy = projections[side]
                corners = []
                for j in face:
                    if (j, side) not in indices:
                        p = (vertices[j]-center)*tile_density
                        print(f'vt {(u.dot(p)+cx)/width:.7f} {(v.dot(p)+cy)/height:.7f}', file=obj)
                        indices[j, side] = len(indices)+1
                    corners.append(f'{j+1}/{indices[j, side]}')
                print('f', *corners, file=obj)
