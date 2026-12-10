"""Supplemental portraits for catalog items without a shipped UI still."""
from math import radians
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler


# Tiles of the specimen maker's shared pigment sheet. Drop the display carpentry;
# below the vessel's foot the brass, velvet and oak belong only to its tray.
GOODS = {
    'wolf_pelt': (4, 5), 'wolf_bone': (8, 9), 'wolf_tooth': (8, 10),
    'wolf_paw': (3, 4, 6, 7), 'cruor_t1': (3, 11),
    'ichor_vial': (0, 2, 13, 15), 'healing_potion': (0, 2, 3, 12, 15),
}


def isolate(obj, tiles):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    uvs = bm.loops.layers.uv.active
    removed = []
    for face in bm.faces:
        uv = face.loops[0][uvs].uv
        tile = int(uv.x*4) + 4*int((1-uv.y)*4)
        if tile not in tiles or (tile in (0, 1, 2) and max(v.co.z for v in face.verts) <= .0471):
            removed.append(face)
    bmesh.ops.delete(bm, geom=removed, context='FACES')
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()
    obj.location = (0,0,0)
    obj.rotation_mode = 'XYZ'
    obj.rotation_euler = Euler(tuple(map(radians,(-76,-5,-12))))
    bpy.context.view_layer.update()


def axe(p, kind):
    p.bar(0,-1.06,0,.57,.093,'wood',0,.18)
    wrap = 'bone' if kind=='flint' else 'hide'
    for y in (-.82, -.66, -.50): p.bar(-.085,y-.04,.09,y+.04,.035,wrap,.18,.045)
    if kind=='flint':
        p.plate([(-.16,.47),(.05,.60),(.34,.64),(.64,.43),(.72,.19),(.52,.18),(.40,.11),(.17,.15),(-.14,.29)],'blue_steel',.03,.20)
        for y in (.26,.40): p.bar(-.13,y,.15,y+.12,.052,'bone',.24,.055)
    elif kind=='throw':
        p.plate([(-.23,.36),(-.16,.62),(.16,.62),(.37,.70),(.62,.81),(.74,.53),(.71,.30),(.55,.07),(.38,.20),(.12,.33)],'steel',.02,.22,.047)
        p.plate([(.60,.75),(.72,.53),(.67,.29),(.54,.11),(.53,.38)],'blue_steel',.235,.024,.009)
    else:
        p.plate([(-.22,.32),(-.21,.63),(.09,.66),(.33,.72),(.57,.82),(.75,.59),(.71,.36),(.55,.06),(.29,.20),(.12,.32)],'blue_steel',.03,.23)
        p.plate([(.57,.77),(.72,.57),(.68,.35),(.54,.10),(.53,.39)],'steel',.25,.035,.013)
        for y in (.32,.47): p.bar(-.14,y,.12,y+.09,.045,'bone',.25,.05)


def crossbow(p, repeating):
    p.plate([(-.20,-.96),(.17,-.96),(.14,-.55),(.09,-.28),(.12,.57),(.0,.70),(-.12,.56),(-.13,-.28),(-.23,-.73)], 'wood',0,.21)
    for sign in (-1,1):
        p.plate([(0,.47),(sign*.44,.57),(sign*.78,.42),(sign*.97,.13),(sign*.88,.21),(sign*.43,.38),(0,.32)],'steel',.10,.16)
        p.bar(sign*.94,.17,0,-.25,.015,'bone',.24,.031)
    if repeating:
        p.plate([(-.22,-.18),(.22,-.18),(.21,.37),(-.17,.40)],'iron',.29,.20)
        for x in (-.12,0,.12): p.bar(x,-.16,x,.31,.029,'gilt',.48,.05)
        p.bar(.14,-.16,.34,-.27,.039,'copper',.26,.10)
    else:
        p.bar(0,-.24,0,.68,.035,'gilt',.31,.08)
        p.plate([(-.09,.57),(0,.87),(.09,.57)],'steel',.39,.06)
        p.rim(.17,.045,.27,'bronze',20)


def spear(p):
    p.bar(0,-1.18,0,.57,.050,'wood',0,.12)
    p.plate([(-.045,.52),(-.18,.73),(0,1.20),(.16,.74),(.05,.52)],'steel',0,.15)
    p.plate([(0,1.13),(.15,.73),(.02,.56)],'blue_steel',.15,.02,.008)
    for y in (-.14,-.04,.06): p.bar(-.05,y-.018,.05,y+.018,.020,'hide',.12,.02)


def knife(p):
    p.plate([(-.065,-.90),(-.10,-.32),(-.17,.17),(-.13,.60),(.10,1.01),(.19,.18),(.07,-.27),(.08,-.90)],'steel',0,.14)
    p.plate([(.10,.95),(.17,.16),(.04,-.26),(-.02,.12)],'blue_steel',.14,.024,.01)
    p.bar(0,-.84,0,-.27,.073,'hide',.12,.10)
    for y in (-.73,-.60,-.47,-.34): p.bar(-.07,y-.03,.07,y+.03,.023,'copper',.22,.03)


def render(p):
    cols = 4
    sc = p.stage(2*cols,True)
    p.materials()
    asset = Path(__file__).resolve().parents[1]/'assets/props/armory_goods/armory_goods.glb'
    bpy.ops.import_scene.gltf(filepath=str(asset))
    specimens = {o.name:o for o in bpy.context.selected_objects if o.type=='MESH'}
    for name,o in specimens.items():
        if name not in GOODS: bpy.data.objects.remove(o,do_unlink=True)
    layout = {}
    for name,tiles in GOODS.items():
        obj = specimens[name]
        isolate(obj,tiles)
        layout[name] = p.arrange([obj],len(layout),cols)
    recipes = {'axe_makeshift':lambda:axe(p,'iron'),'hatchet_makeshift':lambda:axe(p,'flint'),
               'throwing_axe':lambda:axe(p,'throw'),'javelin_iron':lambda:spear(p),
               'dagger_throwing':lambda:knife(p),'xbow_heavy':lambda:crossbow(p,False),
               'xbow_auto':lambda:crossbow(p,True)}
    for name,recipe in recipes.items():
        p.PARTS.clear()
        with p.pose(turn=-38, pitch=12, roll=-14): recipe()
        layout[name] = p.arrange(p.PARTS,len(layout),cols)
    p.light_tray()
    p.finish_sheet(sc,'equipment',cols,layout)
