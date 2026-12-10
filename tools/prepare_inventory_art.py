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
COLS = 5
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
        ('antique', '64351b', .52, .38), ('champagne', 'ffe6a0', .64, .25),
        ('steel', 'bfdfed', .65, .29), ('blue_steel', '426785', .62, .32),
        ('iron', '243344', .61, .34), ('copper', 'c8794d', .62, .32),
        ('wood', '9f5337', .13, .48), ('lacquer', 'ba293b', .26, .30),
        ('ruby', 'fb3963', .26, .23), ('amber', 'ff9422', .30, .24),
        ('ice', '66dfff', .35, .24), ('jade', '2dceaa', .35, .28),
        ('violet', 'a980ff', .39, .28), ('bone', 'f4dfac', .10, .39),
        ('hide', '612b37', .17, .46), ('ink', '262938', .26, .37)):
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


def cut_gem(x, y, a, b, mat, z=.12, n=6, h=.21):
    # An offset table gives the crown facets unequal breadth and a definite light side.
    verts = [(x+a*cos(i*tau/n), y+b*sin(i*tau/n), z) for i in range(n)]
    verts += [(x-a*.07+a*.46*cos(i*tau/n+.22), y+b*.10+b*.46*sin(i*tau/n+.22), z+h) for i in range(n)]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2*n))]
    for i in range(n):
        j = (i+1)%n
        faces.extend(((i, j, n+i), (j, n+j, n+i)))
    return mesh('Cabochon', verts, faces, mat, .008)


def lathe(levels, mat, facets=24):
    # Turn a profile about Y (visible in silhouette, not end-on to camera).
    verts = [(radius*cos(i*tau/facets), y, radius*sin(i*tau/facets)) for y, radius in levels for i in range(facets)]
    last = (len(levels)-1)*facets
    faces = [tuple(range(facets)), tuple(reversed(range(last, last+facets)))]
    faces.extend((j*facets+i, (j+1)*facets+i, (j+1)*facets+(i+1)%facets, j*facets+(i+1)%facets) for j in range(len(levels)-1) for i in range(facets))
    return mesh('Turned ' + mat, verts, faces, mat, .012)


def bar(x1, y1, x2, y2, halfwidth, mat, z=.04, depth=.12):
    dx, dy = x2-x1, y2-y1
    k = halfwidth/(dx*dx+dy*dy)**.5
    a, b = -dy*k, dx*k
    return plate([(x1+a,y1+b), (x2+a,y2+b), (x2-a,y2-b), (x1-a,y1-b)], mat, z, depth, min(.025, halfwidth*.35))


def mint():
    plate(circle(.80, 56), 'bronze', -.12, .23, .05)
    plate(circle(.75, 56), 'bronze', .08, .10, .018)
    rim(.805, .085, .10, 'gilt', 56)
    # The die strikes a three-pronged crown, its base split by a recessed bar.
    plate([(-.50,.29),(-.17,.10),(0,.47),(.17,.10),(.50,.29),(.35,-.17),(0,-.25),(-.35,-.17)], 'gilt', .18, .15, .035)
    plate([(-.35,-.24),(0,-.32),(.35,-.24),(.32,-.37),(0,-.46),(-.32,-.37)], 'champagne', .18, .12, .021)
    cut_gem(0,-.04,.09,.14,'champagne',.33,4,.08)
    for phi in (24, 48, 81, 106, 140, 158, 206, 234, 261, 288, 320, 342):
        with pose(turn=phi):
            bar(0,.60,0,.66,.022,'gilt',.18,.032)


def coins(n):
    for i in range(n):
        with pose((i-(n-1)*.5)*.63, sin(i*2.4)*.27, i*.30, -10+i*13, roll=-12):
            mint()


def chest():
    plate([(-.83,-.54),(.83,-.54),(.83,.12),(-.83,.12)],'wood',0,.29,.055)
    plate([(-.90,.04),(-.78,.46),(-.57,.65),(.58,.65),(.81,.47),(.90,.05)],'lacquer',.03,.28,.06)
    for x in (-.59,.59):
        bar(x,-.53,x,.57,.092,'gilt',.28,.065)
    bar(-.86,.02,.86,.02,.06,'iron',.30,.07)
    plate([(-.18,.18),(.18,.18),(.18,-.10),(0,-.25),(-.18,-.10)],'gilt',.37,.08)
    cut_gem(0,-.03,.075,.098,'jade',.45,4,.045)


def crown():
    plate([(-.75,-.35),(-.91,.55),(-.42,.20),(-.36,.68),(0,.33),(.26,.85),(.45,.25),(.84,.61),(.69,-.35),(0,-.52)],'gilt',0,.26,.055)
    plate([(-.72,-.18),(0,-.33),(.72,-.18),(.68,-.37),(0,-.54),(-.68,-.37)],'bronze',.22,.095)
    cut_gem(0,-.13,.20,.26,'ruby',.26,4)
    for x in (-.45,.45): cut_gem(x,-.08,.083,.10,'ice',.25,4,.06)


def arrow():
    bar(0,-.87,0,.44,.068,'gilt',.02,.11)
    plate([(-.08,-.87),(-.30,-.73),(-.30,-.46),(-.08,-.56)],'jade',.02,.11)
    plate([(.07,-.84),(.28,-.68),(.28,-.44),(.07,-.58)],'ice',.02,.11)
    plate([(0,.98),(-.34,.30),(-.12,.34),(0,.20),(.12,.34),(.34,.30)],'steel',.02,.13)
    plate([(0,.93),(0,.25),(.12,.33),(.30,.30)],'blue_steel',.15,.026,.009)


def arrows(n):
    for i in range(n):
        a = i-(n-1)*.5
        with pose(a*.32, -.09*abs(a), .14*i, -34-a*(12 if n==2 else 26)):
            arrow()


def hammer():
    with pose(turn=-33):
        bar(0,-.96,0,.43,.111,'hide',0,.22)
        for y in (-.78,-.59,-.40): bar(-.10,y-.035,.10,y+.035,.025,'copper',.21,.04)
        plate([(-.65,.13),(-.77,.26),(-.71,.60),(-.57,.72),(.40,.72),(.67,.56),(.75,.30),(.53,.16)],'blue_steel',.01,.30,.06)
        for x in (-.55,.43): bar(x,.21,x,.68,.08,'steel',.29,.10)
        cut_gem(0,.45,.17,.20,'amber',.30,4,.07)


def blade():
    plate([(-.065,-.57),(-.18,.13),(-.12,.53),(.04,1.0),(.21,.19),(.070,-.57)], 'steel',.045,.13)
    plate([(.04,.96),(.20,.18),(.06,-.48),(-.02,.10)],'blue_steel',.17,.025,.008)
    bar(0,-.46,0,-.86,.074,'hide',.04,.16)
    plate([(-.29,-.40),(-.23,-.32),(0,-.4),(.23,-.32),(.29,-.40),(0,-.54)],'gilt',.18,.08)
    cut_gem(0,-.85,.10,.09,'gilt',.16,5,.06)


def knives():
    for i in (-1,0,1):
        with pose(i*.15,0,(i+1)*.15,-i*33-12): blade()


def wheel():
    for i in range(3):
        with pose(turn=i*120+20):
            with pose(y=.48,size=.72): blade()
    plate(circle(.26,12),'gilt',.22,.12)
    cut_gem(0,0,.16,.16,'ruby',.35)


def prism(x,y,w,h,mat,turn=0):
    with pose(x,y,turn=turn):
        verts = [(0,-h,0),(-w,-h*.44,.05),(-w,h*.40,.06),(0,h,.10),(w,h*.37,.02),(w,-h*.4,.03),(w*.18,-h*.48,.32),(w*.12,h*.44,.37)]
        mesh('Split crystal', verts, [(5,4,3,2,1,0),(0,1,6),(1,2,7,6),(2,3,7),(7,3,4),(7,4,5,6),(6,5,0)], mat, .014)


def rime():
    prism(-.45,-.20,.22,.65,'jade',31)
    prism(.40,-.22,.23,.70,'steel',-32)
    with pose(z=.20): prism(0,.08,.30,.89,'ice',-6)


def crystal():
    prism(0,0,.53,.92,'ruby',-13)
    with pose(turn=-13):
        for s in (-1,1):
            plate([(0,-.98),(s*.51,-.56),(s*.60,-.11),(s*.37,-.42),(s*.19,-.54)],'gilt',.19,.14)


def flame():
    plate([(-.20,-.79),(-.55,-.57),(-.70,-.13),(-.62,.30),(-.48,.11),(-.42,.58),(-.21,.88),(-.16,.47),(.03,.27),(.23,.99),(.48,.50),(.42,.17),(.66,.37),(.66,-.27),(.40,-.64),(0,-.80)],'copper',0,.21,.05)
    plate([(-.18,-.68),(-.43,-.43),(-.40,.17),(-.19,-.02),(.14,.59),(.21,.05),(.44,.13),(.34,-.39),(.10,-.67)],'amber',.19,.13)
    cut_gem(0,-.35,.13,.23,'champagne',.31,5,.08)


def storm():
    plate([(.08,.92),(.68,.92),(.24,.20),(.63,.22),(-.42,-.94),(-.24,-.16),(-.64,-.18)],'gilt',0,.20,.045)
    plate([(.13,.80),(.42,.80),(-.10,.04),(.27,.08),(-.31,-.63),(-.07,-.02),(-.35,-.03)],'champagne',.20,.055,.014)
    for x,y in ((-.61,.56),(.65,-.44)):
        cut_gem(x,y,.12,.23,'ice',.07,4,.12)


def breach():
    rim(.68,.16,0,'blue_steel',12)
    for i in range(4):
        with pose(turn=45+i*90):
            plate([(-.16,.49),(-.20,.71),(.02,.94),(.17,.65),(.12,.39)],'steel',.07,.13)
    cut_gem(0,0,.39,.50,'violet',.11,6,.30)


def keg():
    lathe([(-.67,.38),(-.57,.48),(-.22,.54),(.20,.54),(.57,.48),(.66,.38)], 'lacquer',16)
    for y in (-.47,.40): lathe([(y,.50),(y+.05,.52),(y+.14,.49)],'blue_steel',16)
    lathe([(.63,.18),(.78,.15)],'bronze')
    bar(.01,.75,.17,.95,.045,'bone',0,.09)
    cut_gem(.20,.99,.12,.13,'amber',.07,5,.10)
    plate([(-.05,.27),(.14,.27),(.02,.04),(.18,.06),(-.12,-.30),(-.04,-.08),(-.16,-.08)],'champagne',.53,.04,.009)


def vial(health):
    mat = 'jade' if health else 'ruby'
    lathe([(-.70,.19),(-.60,.39),(-.36,.55),(-.04,.57),(.20,.43),(.35,.19),(.54,.17)],mat,12)
    lathe([(.40,.19),(.44,.25),(.56,.25),(.59,.18)],'gilt',14)
    lathe([(.55,.16),(.77,.19),(.80,.14)],'wood',12)
    if health:
        plate([(-.09,.09),(.09,.09),(.09,-.10),(.26,-.10),(.26,-.26),(.09,-.26),(.09,-.43),(-.09,-.43),(-.09,-.26),(-.26,-.26),(-.26,-.10),(-.09,-.10)],'bone',.54,.07,.02)
    else:
        cut_gem(.01,-.24,.20,.30,'lacquer',.53,5,.12)


def wing():
    # Swept wing feathers share one forged root, but leave sky between their tips.
    for i,(x,y,turn,s) in enumerate(((0,.0,-38,1),(-.08,-.13,-16,.88),(-.18,-.18,8,.72))):
        with pose(x,y,i*.06,turn,size=s):
            plate([(-.15,-.70),(-.29,-.23),(-.24,.18),(.22,.99),(.19,.36),(.09,.0),(-.01,-.13),(.05,-.16)],'jade' if i==1 else 'ice',.01,.13)
    with pose(-.27,-.46,turn=-30):
        plate([(-.31,.23),(.17,.20),(.24,-.09),(.52,-.22),(.58,-.42),(-.28,-.41),(-.36,-.22)],'blue_steel',.20,.17)
        bar(-.28,.17,.18,.15,.057,'gilt',.37,.06)


def pendant():
    with pose(y=.46): rim(.21,.065,.04,'gilt',32)
    plate([(0,.45),(-.48,-.03),(-.28,-.49),(0,-.83),(.33,-.50),(.50,-.03)],'gilt',0,.19,.05)
    cut_gem(0,-.16,.36,.47,'jade',.19,6,.23)


def ring():
    with pose(pitch=30,roll=-13): rim(.67,.16,0,'gilt')
    plate([(-.40,.47),(-.27,.70),(.31,.69),(.41,.46),(.24,.25),(-.23,.26)],'bronze',.28,.12)
    cut_gem(0,.48,.34,.23,'violet',.39,6,.18)


def bell():
    lathe([(-.48,.68),(-.40,.71),(-.31,.57),(-.05,.43),(.31,.36),(.48,.22),(.52,.08)],'gilt')
    lathe([(-.49,.69),(-.41,.72),(-.35,.62)],'champagne')
    with pose(y=.62): rim(.18,.064,0,'bronze',32)
    cut_gem(0,-.57,.16,.17,'copper',-.05,8,.10)


def scroll():
    with pose(turn=-28):
        plate([(-.56,-.57),(.55,-.57),(.52,.55),(-.54,.55)],'bone',0,.12)
        for y in (-.54,.53):
            with pose(y=y,turn=90): lathe([(-.65,.12),(-.62,.18),(.61,.18),(.65,.12)],'bone')
        bar(-.54,-.44,.53,.44,.095,'hide',.14,.075)
        plate(circle(.27,12,x=-.01,y=-.02),'lacquer',.22,.11)
        cut_gem(0,-.02,.12,.15,'gilt',.33,4,.06)


def claw():
    for i in (-1,0,1):
        with pose(i*.29,-.08*abs(i),.04*abs(i),-15-i*13,size=1-.10*abs(i)):
            plate([(-.16,.44),(-.22,.16),(-.16,-.20),(.12,-.61),(.25,-.77),(.14,-.33),(.13,.13),(.20,.39)],'bone',.01,.21)
            plate([(-.20,.33),(-.20,.49),(-.01,.61),(.18,.51),(.20,.33)],'copper',.13,.16)


MOTIFS = {'coin':lambda:coins(1), 'coin_pair':lambda:coins(2), 'coin_triple':lambda:coins(3), 'guild_cache':chest, 'crown':crown,
          'shaft':lambda:arrows(1), 'paired_shafts':lambda:arrows(2), 'volley':lambda:arrows(3), 'warhammer':hammer, 'blade_wheel':wheel,
          'knife_fan':knives, 'rime':rime, 'crystal':crystal, 'fire_seed':flame, 'storm':storm,
          'breach_seal':breach, 'powder_keg':keg, 'healing_potion':lambda:vial(True), 'wind_font':wing, 'ichor_vial':lambda:vial(False),
          'pendant':pendant, 'ring':ring, 'bell':bell, 'sealed_scroll':scroll, 'wolf_paw':claw}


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


def collectibles():
    scene = stage(10, True)
    materials()
    regions = {}
    for i,(name,sculpt) in enumerate(MOTIFS.items()):
        PARTS.clear()
        with pose(turn=(-8 if name in ('coin','guild_cache','pendant','bell','powder_keg','ichor_vial') else 0), pitch=13, roll=-13):
            sculpt()
        regions[name] = arrange(PARTS, i, COLS)
    light_tray()
    finish_sheet(scene, 'motifs', COLS, regions)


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
        collectibles()
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import inventory_equipment
        inventory_equipment.render(sys.modules[__name__])
