"""Blender source for the basalt field lighting and the transparent inventory icons.

Run through build_inventory_art.py. The basalt maps come from the Weeping Hollow.
XY is the face of the stamp; Z is the depth above it. One orthographic photograph
of the whole tray keeps exposure and material response consistent across items.
"""
from contextlib import contextmanager
from math import cos, sin, tau, radians
from pathlib import Path
import json
import sys

import bpy
from mathutils import Euler, Matrix, Vector

CELL = 192
OUT = Path(sys.argv[sys.argv.index('--') + 1])
PALETTE = {}
POSE = Matrix.Identity(4)
PARTS = []


def rgba(hexcode):
    def linear(pair):
        c = int(pair, 16) / 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(linear(hexcode[i:i + 2]) for i in (0, 2, 4)) + (1,)


def materials():
    # Cast edges are warm; an oxidised shade under the edge keeps the silhouette
    # intact over both cyan and the hot red Greed tier.
    for name, hexcode, metal, rough in (
        ('gilt', 'ffc94e', .70, .26), ('bronze', '9d541d', .65, .34),
        ('steel', 'bfdfed', .65, .29), ('blue_steel', '426785', .62, .32),
        ('iron', '243344', .61, .34), ('copper', 'c8794d', .62, .32),
        ('wood', '9f5337', .13, .48), ('bone', 'f4dfac', .10, .39),
        ('hide', '612b37', .17, .46)):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes.get('Principled BSDF')
        bsdf.inputs['Base Color'].default_value = rgba(hexcode)
        bsdf.inputs['Metallic'].default_value = metal
        bsdf.inputs['Roughness'].default_value = rough
        PALETTE[name] = mat


@contextmanager
def pose(x=0, y=0, z=0, turn=0, pitch=0, roll=0, size=1):
    global POSE
    old = POSE
    POSE = old @ Matrix.Translation((x, y, z)) @ Euler(tuple(map(radians, (pitch, roll, turn)))).to_matrix().to_4x4() @ Matrix.Scale(size, 4)
    try:
        yield
    finally:
        POSE = old


def mesh(name, verts, faces, mat, bevel=0):
    geo = bpy.data.meshes.new(name)
    geo.from_pydata(verts, [], faces)
    geo.update()
    obj = bpy.data.objects.new(name, geo)
    bpy.context.scene.collection.objects.link(obj)
    obj.matrix_world = POSE
    geo.materials.append(PALETTE[mat])
    if bevel:
        mod = obj.modifiers.new('Polished arris', 'BEVEL')
        mod.width, mod.segments = bevel, 3
        mod.harden_normals = True
        normal = obj.modifiers.new('Weighted planes', 'WEIGHTED_NORMAL')
        normal.keep_sharp = True
    PARTS.append(obj)
    return obj


def plate(outline, mat, floor=0, depth=.13, bevel=.03):
    p = list(outline)
    if sum(x * p[(i+1) % len(p)][1] - y * p[(i+1) % len(p)][0] for i, (x, y) in enumerate(p)) < 0:
        p.reverse()
    n = len(p)
    faces = [tuple(reversed(range(n))), tuple(range(n, 2*n))]
    faces.extend((i, (i+1) % n, n+(i+1) % n, n+i) for i in range(n))
    return mesh(mat + ' relief', [(x, y, z) for z in (floor, floor+depth) for x, y in p], faces, mat, bevel)


def circle(r, n=48, x=0, y=0):
    return [(x+r*cos(i*tau/n), y+r*sin(i*tau/n)) for i in range(n)]

def rim(r, width, z, mat, n=48):
    layers = [(r-width, z), (r, z), (r, z+width*.72), (r-width, z+width*.72)]
    verts = [(x, y, h) for radius, h in layers for x, y in circle(radius, n)]
    faces = [(j*n+i, j*n+(i+1)%n, ((j+1)%4)*n+(i+1)%n, ((j+1)%4)*n+i) for j in range(4) for i in range(n)]
    return mesh('Struck rim', verts, faces, mat, width*.20)


def bar(x1, y1, x2, y2, halfwidth, mat, z=.04, depth=.12):
    dx, dy = x2-x1, y2-y1
    k = halfwidth/(dx*dx+dy*dy)**.5
    a, b = -dy*k, dx*k
    return plate([(x1+a,y1+b), (x2+a,y2+b), (x2-a,y2-b), (x1-a,y1-b)], mat, z, depth, min(.025, halfwidth*.35))


def stage(width, alpha):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.seed = 4711
    scene.cycles.max_bounces = 5
    scene.cycles.samples = 32 if alpha else 1
    scene.cycles.use_denoising = alpha
    scene.render.film_transparent = alpha
    scene.render.image_settings.color_mode = 'RGBA' if alpha else 'RGB'
    scene.render.image_settings.file_format = 'PNG'
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = 'Khronos PBR Neutral' if alpha else 'Standard'
    scene.world = bpy.data.worlds.new('Softbox studio')
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value = (.16,.19,.24,1)
    data = bpy.data.cameras.new('Tray camera')
    data.type, data.ortho_scale = 'ORTHO', width
    camera = bpy.data.objects.new('Tray camera', data)
    scene.collection.objects.link(camera)
    camera.location.z = 20
    scene.camera = camera
    return scene


def field(work):
    scene = stage(3.2, False)
    scene.camera.location.z = 3.2
    scene.cycles.device = 'CPU'
    scene.cycles.samples = 5
    scene.cycles.seed = 0
    scene.cycles.max_bounces = 1
    scene.render.threads_mode = 'FIXED'
    scene.render.threads = 10
    scene.render.image_settings.compression = 22
    sky = scene.world.node_tree.nodes['Background']
    sky.inputs[0].default_value = (.68, .72, .72, 1)
    sky.inputs[1].default_value = .44

    bpy.ops.mesh.primitive_plane_add(size=2)
    slab = bpy.context.object
    slab.scale = (1.6, 1., 1.)
    mat = bpy.data.materials.new('Hollow basalt')
    slab.data.materials.append(mat)
    mat.use_nodes = True
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    bsdf = nodes['Principled BSDF']
    bsdf.inputs['Roughness'].default_value = .78
    bsdf.inputs['Specular IOR Level'].default_value = .34
    uv = nodes.new('ShaderNodeTexCoord')
    pigment = nodes.new('ShaderNodeTexImage')
    pigment.image = bpy.data.images.load(str(work / 'pigment.png'))
    link(uv.outputs['UV'], pigment.inputs['Vector'])
    link(pigment.outputs['Color'], bsdf.inputs['Base Color'])
    texture = nodes.new('ShaderNodeTexImage')
    texture.image = bpy.data.images.load(str(work / 'normal.png'))
    texture.image.colorspace_settings.name = 'Non-Color'
    link(uv.outputs['UV'], texture.inputs['Vector'])
    normal = nodes.new('ShaderNodeNormalMap')
    normal.inputs['Strength'].default_value = .32
    link(texture.outputs['Color'], normal.inputs['Color'])
    link(normal.outputs['Normal'], bsdf.inputs['Normal'])
    angle = radians(-7)
    for corner in slab.data.uv_layers.active.data:
        u, v = corner.uv
        x, y = (u - .5) * 1440, (v - .5) * 900
        corner.uv = (.51 + (x * cos(angle) + y * sin(angle)) / 1120,
                     .48 + (-x * sin(angle) + y * cos(angle)) / 1120)
    slab.data.update()

    for name, pos, power, size, colour in (
            ('North softbox', (-1.9, 1.8, 2.7), 85, 3.6, (1, .97, .92)),
            ('Edge softbox', (2.55, -.9, 2.15), 36, 3.4, (.93, .97, 1))):
        lamp = bpy.data.lights.new(name, 'AREA')
        lamp.energy, lamp.shape, lamp.size, lamp.color = power, 'DISK', size, colour
        obj = bpy.data.objects.new(name, lamp)
        scene.collection.objects.link(obj)
        obj.location = pos
        obj.rotation_euler = (-obj.location).to_track_quat('-Z', 'Y').to_euler()
    shoot(scene, work / 'lit.png', 1440, 900)


def shoot(scene, file, width, height):
    scene.render.resolution_x, scene.render.resolution_y = width, height
    scene.render.filepath = str(OUT / file)
    bpy.ops.render.render(write_still=True)


def arrange(parts, index, cols):
    points = [obj.matrix_world @ v.co for obj in parts for v in obj.data.vertices]
    xmin, xmax = min(p.x for p in points), max(p.x for p in points)
    ymin, ymax = min(p.y for p in points), max(p.y for p in points)
    scale = 1.75/max(xmax-xmin,ymax-ymin)
    col, row = index % cols, index // cols
    center = (cols-1)/2
    transform = Matrix.Translation(((col-center)*2,(center-row)*2,0)) @ Matrix.Scale(scale,4) @ Matrix.Translation((-(xmin+xmax)/2,-(ymin+ymax)/2,0))
    for obj in parts:
        obj.matrix_world = transform @ obj.matrix_world
    return [col*CELL,row*CELL,CELL,CELL]


def light_tray():
    scene = bpy.context.scene
    for name,at,size,energy,color in (
        ('Silk key',(-8,10,14),7,4400,(1,.90,.77)), ('Ice strip',(10,4,7),5,1750,(.62,.83,1)),
        ('Low bounce',(2,-10,7),5,850,(1,.74,.47))):
        lamp = bpy.data.lights.new(name,'AREA')
        lamp.energy,lamp.size,lamp.color = energy,size,color
        obj = bpy.data.objects.new(name,lamp)
        scene.collection.objects.link(obj)
        obj.location = at
        obj.rotation_euler = (-Vector(at)).to_track_quat('-Z','Y').to_euler()


def finish_sheet(scene, name, cols, regions):
    shoot(scene,name+'.png',cols*CELL,cols*CELL)
    (OUT/(name+'.json')).write_text(json.dumps({'blender':bpy.app.version_string,'regions':regions},indent=2)+'\n',encoding='utf-8')


if __name__ == '__main__':
    OUT.mkdir(parents=True,exist_ok=True)
    field(Path(sys.argv[sys.argv.index('--') + 2]))
    if '--field-only' not in sys.argv:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import inventory_equipment
        inventory_equipment.render(sys.modules[__name__])
