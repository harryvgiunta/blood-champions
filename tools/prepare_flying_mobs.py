"""Original flying enemies: mesh, PBR atlases, articulated rigs and 60 Hz clips.

Run with Blender 5.1: --background --python-exit-code 1 --python
 tools/prepare_flying_mobs.py -- cursed_grimoire (or screech_bat).
The system-Python wrapper is tools/build_flying_mobs.py. No downloaded inputs.
Authoring coordinates: +Y forward, +Z up; glTF exports -Z forward, +Y up.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import random
import struct
import sys
from types import SimpleNamespace

import bpy
import numpy as np
from mathutils import Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import prepare_forest_mobs as meshlib
import forest_surface

ROOT = TOOLS.parent
FPS = 60
SEED = 20261210
DURATIONS = {"idle": 1.6, "walk": 1.0, "run": .6, "attack": 1.2, "hit": .35, "death": .8}
BAT_DURATIONS = {**DURATIONS, "death": 1.4, "spray": .6}
PREFIX = {"cursed_grimoire": "Grimoire", "screech_bat": "ScreechBat"}
SURFACES = {
    "fur": {"size": 1024, "normal": 1.5, "rough": (.78, .97)},
    "membrane": {"size": 1024, "normal": .65, "rough": (.57, .83)},
    "leather": {"size": 1024, "normal": 1.2, "rough": (.53, .87)},
    "pages": {"size": 1024, "normal": .8, "rough": (.75, .96)},
    "iron": {"size": 512, "normal": .8, "rough": (.4, .74)},
    "ivory": {"size": 512, "normal": .65, "rough": (.35, .65)},
    "mouth": {"size": 256, "normal": .05, "rough": (.86, .98)},
    "furnace": {"size": 512, "normal": .3, "rough": (.55, .8)},
    "rune": {"size": 256, "normal": .2, "rough": (.35, .58)},
    "vein": {"size": 512, "normal": .3, "rough": (.45, .68)},
}


def sample(surface, points, palette, seed, grade):
    """Rest-space pigment/relief fields, never camera or lighting dependent."""
    x, y, z = points.T
    grain = np.sin(x * 939 + np.sin(z * 137)) * np.sin(z * 713 + y * 283)
    mottling = (np.sin(x * 37 + np.sin(z * 29)) * np.cos(y * 53 + z * 43) + 1) * .5
    fine = (grain + 1) * .5
    h = .4 + .12 * grain
    rough = np.full(len(x), .82, dtype=np.float32)
    emission = None
    if surface == "fur":
        # Broken strands follow the head/torso's vertical growth, with a
        # warmer chest bib and cooler dark dorsal pigment (not baked light).
        strands = np.sin(x * 1600 + np.sin(z * 85) * 2 + y * 730)
        clumps = np.sin(x * 210 + np.sin(z * 33) * 3 + y * 100)
        bib = np.clip((y - .015) * 6, 0, 1) * np.exp(-((z - .44) / .23) ** 2)
        color = np.array([.075, .083, .105])[None, :] + bib[:, None] * np.array([.10, .08, .07])
        color = color * (1 + .2 * clumps[:, None] + .12 * strands[:, None])
        h = .45 + .14 * strands + .16 * clumps
        rough = .87 + .06 * fine
    elif surface == "membrane":
        wrinkles = np.sin(x * 160 + z * 110 + np.sin(y * 90) * 3)
        pigment = [.40, .28, .17] if palette["mob"] == "cursed_grimoire" else [.19, .07, .105]
        color = np.array(pigment)[None, :] * (.7 + .45 * mottling[:, None])
        h = .45 + .12 * wrinkles + .08 * grain
        rough = .67 + .1 * fine
    elif surface == "leather":
        cracks = np.abs(np.sin(x * 52 + np.sin(z * 47) * 2) * np.sin(z * 61 + y * 17))
        color = np.array([.24, .075, .048])[None, :] * (.85 + .15 * mottling[:, None])
        color *= (.7 + .3 * np.clip(cracks * 8, 0, 1))[:, None]
        h = .4 + .23 * fine + .15 * cracks
        rough = .64 + .16 * fine
    elif surface == "pages":
        fibres = np.sin(z * 1800 + x * 35) * .5 + .5
        foxing = np.clip((mottling - .65) * 3, 0, 1)
        color = np.array([.73, .59, .38])[None, :] * (.84 + .16 * fibres[:, None])
        color -= foxing[:, None] * np.array([.15, .18, .14])
        # Separate pages have real edges. These faint archival rules and ink
        # ticks also read when the leaves open during the spell release.
        ink = (np.sin(z * 210) > .93) & (np.sin(x * 340 + np.sin(z * 73)) > .05)
        color *= np.where(ink, .58, 1)[:, None]
        h = .4 + .17 * fibres + .05 * grain
        rough = .87 + .05 * fine
    elif surface == "iron":
        color = np.array([.24, .26, .29])[None, :] * (.65 + .4 * mottling[:, None])
        color += np.clip(mottling - .64, 0, 1)[:, None] * np.array([.25, .08, .01])
        rough = .48 + .18 * fine
    elif surface == "ivory":
        color = np.array([.74, .66, .47])[None, :] * (.8 + .2 * mottling[:, None])
        rough = .43 + .12 * fine
    elif surface == "mouth":
        color = np.array([.012, .0015, .005])[None, :] * (.8 + .2 * mottling[:, None])
        h = np.full(len(x), .5, dtype=np.float32)
        rough = .91 + .04 * fine
    elif surface == "furnace":
        core = np.exp(-((x / .11) ** 2 + ((z - .39) / .075) ** 2) * 1.3)
        color = np.array([.11, .006, .002])[None, :] + core[:, None] * np.array([.45, .08, .006])
        emission = core[:, None] * np.array([1.0, .16, .012])
        rough[:] = .65
    elif surface == "rune":
        color = np.array([.95, .035, .018])[None, :] * (.8 + .2 * fine[:, None])
        emission = color * .9
        rough[:] = .4
    else:
        color = np.array([.58, .015, .16])[None, :] * (.75 + .25 * fine[:, None])
        emission = color * .32
        rough[:] = .55
    return {"albedo": np.clip(color, 0, 1), "height": h, "roughness": rough, "emission": emission}


meshlib.styles = SimpleNamespace(SURFACES=SURFACES, MATERIAL_PREFIX="Flying_",
    material_name=lambda name: "Flying_" + name.capitalize(), palette=lambda mob, surface: {"mob": mob})
meshlib.surfaces = SimpleNamespace(sample=sample, normal_map=forest_surface.normal_map)
meshlib.SEED = SEED
meshlib.FPS = FPS
PARTS = []
JOINTS = {}
PARENTS = {}
RIG = None
MESH = None


def bone(name, head, tail, parent="pelvis"):
    JOINTS[name] = (tuple(head), tuple(tail))
    PARENTS[name] = (parent, False)


def add(obj, binding):
    if isinstance(binding, str):
        meshlib.rigid_weight(obj, binding)
    else:
        meshlib.DEFORM = list(JOINTS)
        meshlib.assign_envelope_weights(obj, binding)
    PARTS.append(obj)
    return obj


def tube(name, coords, radii, surface, binding, sides=8):
    obj = meshlib.tapered_tube(name, [Vector(p) for p in coords], radii, sides,
                             meshlib.material(surface), wobble=0, salt=0)
    return add(obj, binding)


def ellipsoid(name, center, scale, surface, binding):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    obj.data.materials.append(meshlib.material(surface))
    return add(obj, binding)


def slab(name, center, scale, surface, binding, bevel=.012):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    mod = obj.modifiers.new("Hand-rounded edges", "BEVEL")
    mod.width, mod.segments = bevel, 3
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.materials.append(meshlib.material(surface))
    meshlib.flat_shade(obj)
    return add(obj, binding)


def wing_rig(mob):
    for sign, side in ((-1, "l"), (1, "r")):
        mirror = lambda p: (p[0] * sign, p[1], p[2])
        shoulder, elbow, wrist = [mirror(p) for p in ((.18, 0, .62), (.48, -.025, .84), (.82, .035, .97))]
        bone("wing_arm_" + side, shoulder, elbow, "spine")
        bone("wing_hand_" + side, elbow, wrist, "wing_arm_" + side)
        tips = [(1.46, -.02, .72), (1.17, -.055, .24), (.69, -.06, .13), (.23, -.015, .22)]
        if mob == "cursed_grimoire":
            tips = [(1.40, -.02, .84), (1.16, -.06, .38), (.73, -.08, .24), (.26, -.04, .31)]
        for index, tip in enumerate(tips):
            bone(f"finger_{index}_{side}", wrist, mirror(tip), "wing_hand_" + side)
        bone("thumb_" + side, wrist, mirror((.90, .055, 1.11)), "wing_hand_" + side)


def wings(mob):
    """Ruled anatomical membranes: radial wrist loops and interpolated finger weights."""
    for sign, side in ((-1, "l"), (1, "r")):
        arm, hand = "wing_arm_" + side, "wing_hand_" + side
        shoulder, elbow = map(Vector, JOINTS[arm])
        wrist = Vector(JOINTS[hand][1])
        tube("Wing upperarm " + side, [shoulder, elbow], [.048, .035], "fur" if mob == "screech_bat" else "leather", arm)
        tube("Wing forearm " + side, [elbow, wrist], [.036, .023], "leather", hand)
        tube("Hooked thumb " + side, [wrist, Vector(JOINTS['thumb_' + side][1]), Vector((sign * .85, .085, 1.13))], [.025, .013, .001], "ivory", "thumb_" + side)
        for j in range(4):
            name = f"finger_{j}_{side}"
            tip = Vector(JOINTS[name][1])
            midpoint = wrist.lerp(tip, .53) + Vector((0, .012, .014))
            tube("Wing digit " + name, [wrist, midpoint, tip], [.022, .013, .004], "leather", name)
        for panel in range(3):
            a, b = [Vector(JOINTS[f"finger_{j}_{side}"][1]) for j in (panel, panel + 1)]
            verts, faces, weights = [], [], []
            rows, columns = 13, 13
            for row in range(rows):
                r = .025 + .975 * row / (rows - 1)
                for column in range(columns):
                    t = column / (columns - 1)
                    edge = a.lerp(b, t)
                    # Scallop between fingers, billow between ribs, irregular
                    # trailing edge bites rather than rectangular wing cards.
                    rr = r * (1 - .23 * math.sin(math.pi * t) ** .8 * r ** 2)
                    p = wrist.lerp(edge, rr)
                    p.y -= .045 * math.sin(math.pi * t) * math.sin(math.pi * r)
                    if row == rows - 1 and column in (4, 9) and panel != 0:
                        p = p.lerp(wrist, .12 if column == 4 else .065)
                    verts.append(p)
                    weights.append((1 - t, t))
            for row in range(rows - 1):
                for column in range(columns - 1):
                    i = row * columns + column
                    faces.append((i, i + 1, i + columns + 1, i + columns))
            obj = meshlib.link_mesh(f"Patagium_{side}_{panel}", verts, faces, meshlib.material("membrane"))
            ga = obj.vertex_groups.new(name=f"finger_{panel}_{side}")
            gb = obj.vertex_groups.new(name=f"finger_{panel + 1}_{side}")
            for index, (wa, wb) in enumerate(weights):
                if wa: ga.add([index], wa, "REPLACE")
                if wb: gb.add([index], wb, "REPLACE")
            PARTS.append(obj)
            # Fine vascular branches are bound to the same two fingers as
            # their underlying membrane; they never float off during folding.
            for t in (.26, .65):
                points = []
                for rr in (.18, .34, .51, .67, .83):
                    edge = a.lerp(b, t)
                    r = rr * (1 - .23 * math.sin(math.pi * t) ** .8 * rr ** 2)
                    p = wrist.lerp(edge, r)
                    p.y -= .045 * math.sin(math.pi * t) * math.sin(math.pi * rr)
                    p.y += .004
                    points.append(p)
                vein = meshlib.tapered_tube("Membrane capillary", points, [.0038, .0032, .0025, .0018, .0006], 5, meshlib.material("vein"), wobble=0)
                meshlib.blend_weight(vein, f"finger_{panel}_{side}", f"finger_{panel + 1}_{side}", lambda p, t=t: t)
                PARTS.append(vein)
        # Propatagium closes the anatomical gap from shoulder to wrist.
        obj = meshlib.link_mesh("Leading membrane " + side, [shoulder, elbow, wrist, Vector((sign * .22, -.01, .27))], [(0, 1, 2), (0, 2, 3)], meshlib.material("membrane"))
        add(obj, {arm: (.8, 1), hand: (.8, 1), f"finger_3_{side}": (.8, 1)})


def ear(side, sign):
    """Cupped pinna with a rolled rim and a separately colored concha."""
    rows, cols, verts, faces = 12, 12, [], []
    for i in range(rows):
        t = i / (rows - 1)
        width = .072 * max(.008, math.sin(math.pi * t)) ** .8
        for j in range(cols):
            q = j / (cols - 1) * 2 - 1
            verts.append((sign * (.105 + t * .11) + width * q, .12 - .06 * t - .045 * (1 - q * q) * math.sin(math.pi * t), .76 + .35 * t))
    for i in range(rows - 1):
        for j in range(cols - 1):
            a = i * cols + j
            faces.append((a, a + 1, a + cols + 1, a + cols))
    obj = meshlib.link_mesh("Cupped ear " + side, verts, faces, meshlib.material("membrane"))
    meshlib.solidify(obj, .009)
    add(obj, "ear_" + side)
    for j in (0, cols - 1):
        path = [verts[i * cols + j] for i in range(rows)]
        tube("Ear fur rim", path, [.011 * (1 - i / rows * .7) for i in range(rows)], "fur", "ear_" + side, 6)


def face_relief(name, outline, edge_y, center_y, surface, binding):
    """Angular radial relief or recessed bowl, authored in the facial X/Z plane."""
    center_x = sum(p[0] for p in outline) / len(outline)
    center_z = sum(p[1] for p in outline) / len(outline)
    verts = [(x, edge_y, z) for x, z in outline] + [(center_x, center_y, center_z)]
    faces = [(index, (index + 1) % len(outline), len(outline)) for index in range(len(outline))]
    obj = meshlib.link_mesh(name, verts, faces, meshlib.material(surface))
    meshlib.solidify(obj, .003)
    add(obj, binding)
    return obj


def bat():
    bone("pelvis", (0, 0, .28), (0, 0, .47), "root")
    bone("spine", (0, 0, .47), (0, .01, .68))
    bone("head", (0, .07, .68), (0, .19, .78), "spine")
    bone("jaw", (0, .16, .65), (0, .28, .58), "head")
    for sign, side in ((-1, "l"), (1, "r")):
        bone("ear_" + side, (sign * .105, .12, .76), (sign * .215, .06, 1.11), "head")
        bone("leg_" + side, (sign * .10, 0, .29), (sign * .18, .02, .13))
        bone("foot_" + side, (sign * .18, .02, .13), (sign * .19, .12, .045), "leg_" + side)
    wing_rig("screech_bat")
    meshlib.JOINTS = JOINTS
    def volumes(mb):
        for center, scale in [((0, -.015, .43), (.17, .125, .24)), ((0, .015, .58), (.195, .13, .16)), ((0, .055, .71), (.15, .125, .14)), ((0, .145, .745), (.12, .075, .065)), ((-.105, .17, .69), (.055, .055, .065)), ((.105, .17, .69), (.055, .055, .065))]:
            meshlib.metaball_ellipsoid(mb, center, scale)
        for sign in (-1, 1):
            meshlib.metaball_capsule(mb, (sign * .13, 0, .57), (sign * .29, -.01, .70), .069)
            meshlib.metaball_capsule(mb, (sign * .08, 0, .29), (sign * .17, .01, .13), .062)
    body = meshlib.metaball_mesh("Continuous bat body skull and haunch skin", volumes, .014, .65, .72, meshlib.material("fur"))
    # Sculpt the oral opening back into the continuous skull, rather than
    # hiding a black disk behind an inflated muzzle.
    for vertex in body.data.vertices:
        p = vertex.co
        cavity = max(0, 1 - (abs(p.x) / .15) ** 4) * max(0, 1 - ((p.z - .631) / .12) ** 4)
        if p.y > .10:
            p.y -= (p.y - .10) * cavity
    body.data.update()
    add(body, {"pelvis": (.35, 1), "spine": (.35, 1), "head": (.25, 1.8), "wing_arm_l": (.2, .8), "wing_arm_r": (.2, .8), "leg_l": (.15, 1), "leg_r": (.15, 1)})
    mouth = face_relief("Wide open screech throat", [(-.11, .665), (-.075, .695), (0, .684), (.075, .695), (.11, .665), (.095, .584), (.055, .55), (0, .54), (-.055, .55), (-.095, .584)], .267, .19, "mouth", "head")
    mouth.vertex_groups.clear()
    meshlib.blend_weight(mouth, "head", "jaw", lambda p: (.665 - p.z) / .105)
    tube("Lower jaw rim", [(-.105, .255, .601), (-.066, .275, .55), (0, .28, .535), (.066, .275, .55), (.105, .255, .601)], [.017, .021, .025, .021, .017], "fur", "jaw")
    ellipsoid("Tongue", (0, .254, .556), (.042, .015, .011), "mouth", "jaw")
    # Broad folded horseshoe noseleaf and a pointed median lancet.
    face_relief("Noseleaf lancet", [(-.037, .712), (-.025, .752), (0, .81), (.025, .752), (.037, .712), (0, .695)], .271, .315, "leather", "head")
    for sign, side in ((-1, "l"), (1, "r")):
        ear(side, sign)
        face_relief("Angry bat eye socket", [(sign * .037, .749), (sign * .137, .789), (sign * .141, .75), (sign * .065, .727)], .239, .225, "mouth", "head")
        face_relief("Angled ruby eye", [(sign * .052, .747), (sign * .122, .773), (sign * .112, .748), (sign * .065, .738)], .249, .254, "rune", "head")
        tube("Angled heavy brow", [(sign * .033, .262, .759), (sign * .088, .257, .788), (sign * .145, .21, .79)], [.018, .023, .005], "fur", "head")
        tube("Creased muzzle", [(sign * .025, .291, .713), (sign * .058, .286, .726), (sign * .094, .268, .691), (sign * .11, .259, .659)], [.009, .016, .015, .004], "leather", "head")
        ellipsoid("Nostril", (sign * .025, .302, .718), (.012, .006, .007), "mouth", "head")
        tube("Swept lateral fang", [(sign * .084, .282, .687), (sign * .092, .299, .654), (sign * .071, .291, .617)], [.013, .009, .0005], "ivory", "head")
        for tooth in range(3):
            x = sign * (.019 + tooth * .024)
            tube("Upper incisor", [(x, .279, .684), (x * .94, .285, .668 - tooth * .002)], [.0065, .0005], "ivory", "head", 6)
            tube("Lower needle tooth", [(x, .282, .55 + tooth * .009), (x * .95, .292, .573 + tooth * .009)], [.006, .0005], "ivory", "jaw", 6)
        for tuft in range(6):
            z = .67 + tuft * .025
            p = Vector((sign * (.135 + .007 * math.sin(tuft)), .07, z))
            tube("Cheek and ear-base fur", [p, p + Vector((sign * .035, .005, .005)), p + Vector((sign * (.055 + tuft * .002), -.01, .03))], [.023, .015, .0005], "fur", "head", 5)
        for j in (-1, 0, 1):
            toe = [(sign * .17 + j * .024, .025, .14), (sign * .19 + j * .026, .075, .07), (sign * .19 + j * .027, .105, .035)]
            tube("Leathery toe", toe, [.019, .014, .008], "fur", "foot_" + side, 7)
            tube("Hooked talon tip", [toe[-1], (sign * .19 + j * .027, .13, .02), (sign * .18 + j * .027, .15, .049)], [.009, .006, .0006], "ivory", "foot_" + side, 7)
    # Silhouette fur locks are oriented tufts, not hair particles; their
    # narrow tapered tips survive export and share the torso's skin weights.
    rng = random.Random(SEED)
    for i in range(100):
        angle = i * 2.399963
        z = .29 + .37 * (i / 99)
        radius = .14 + .045 * math.sin((z - .29) / .37 * math.pi)
        p = Vector((math.cos(angle) * radius, math.sin(angle) * .125, z))
        out = Vector((math.cos(angle) * .027, math.sin(angle) * .027, -.035 - rng.random() * .025))
        tube("Directional fur lock", [p, p + out * .45, p + out], [.017, .012, .0005], "fur", "spine" if z > .43 else "pelvis", 5)
    wings("screech_bat")


def grimoire():
    bone("pelvis", (0, 0, .38), (0, 0, .57), "root")
    bone("spine", (0, 0, .57), (0, 0, .73))
    bone("head", (0, .17, .61), (0, .20, .77), "cover_front")
    bone("jaw", (0, .215, .45), (0, .24, .38), "head")
    # The head is parented to the front board; both boards hinge on the spine.
    bone("cover_front", (-.29, .125, .47), (-.29, .125, .70), "spine")
    bone("cover_back", (-.29, -.125, .47), (-.29, -.125, .70), "spine")
    for j in range(6):
        bone(f"page_{j}", (-.265, -.09 + j * .036, .46), (-.265, -.09 + j * .036, .70), "spine")
    wing_rig("cursed_grimoire")
    meshlib.JOINTS = JOINTS
    slab("Rounded leather spine", (-.285, 0, .47), (.10, .32, .84), "leather", "spine", .03)
    for y, binding in ((.15, "cover_front"), (-.15, "cover_back")):
        slab("Embossed leather board", (0, y, .47), (.66, .055, .88), "leather", binding, .018)
        # Raised border is real stitched leather and corner plates are L-shaped.
        front = y + (.033 if y > 0 else -.033)
        for x in (-.305, .305):
            tube("Cover edge piping", [(x, front, .065), (x, front, .875)], [.009, .009], "leather", binding)
        for z in (.065, .875):
            tube("Cover edge piping", [(-.305, front, z), (.305, front, z)], [.009, .009], "leather", binding)
        for x in (-.27, .27):
            for z in (.10, .84):
                slab("Iron corner foot", (x, front, z), (.105, .019, .042), "iron", binding, .007)
                slab("Iron corner upright", (x + (-.031 if x < 0 else .031), front, z + (.031 if z < .4 else -.031)), (.04, .019, .10), "iron", binding, .006)
                ellipsoid("Hammered rivet", (x, front + (.014 if y > 0 else -.014), z), (.015, .008, .015), "iron", binding)
        for z in (.23, .71):
            slab("Riveted iron binding strap", (-.245, front, z), (.15, .023, .045), "iron", binding, .004)
            for x in (-.29, -.20):
                ellipsoid("Strap rivet", (x, front + (.016 if y > 0 else -.016), z), (.012, .007, .012), "iron", binding)
    # Six independently skinned signatures, each with four real wavy leaves.
    for group in range(6):
        for leaf in range(4):
            y = -.109 + group * .038 + leaf * .0075
            verts, faces = [], []
            for iz in range(9):
                z = .075 + iz / 8 * .79
                for ix in range(12):
                    x = -.266 + ix / 11 * .55
                    wave = .0035 * math.sin(ix * .65 + iz * .4 + group + leaf) * ix / 11
                    verts.append((x, y + wave, z + .003 * math.sin(ix + group)))
            for iz in range(8):
                for ix in range(11):
                    a = iz * 12 + ix
                    faces.append((a, a + 1, a + 13, a + 12))
            obj = meshlib.link_mesh("Aged folio leaf", verts, faces, meshlib.material("pages"))
            meshlib.solidify(obj, .0018)
            add(obj, f"page_{group}")
    for z in (.25, .69):
        slab("Hinged clasp", (.31, .095, z), (.075, .14, .047), "iron", "cover_front", .008)
        ellipsoid("Clasp pin", (.348, .105, z), (.013, .018, .02), "iron", "cover_front")
    # Carved skull planes surround a broad torn maw. The bridge is nearly
    # flush with the board: no rounded snout can obscure the defining mouth.
    face_relief("Angular skull forehead", [(-.17, .75), (-.11, .81), (0, .765), (.11, .81), (.17, .75), (.145, .66), (0, .61), (-.145, .66)], .19, .25, "leather", "head")
    upper_rim = [(-.205, .465), (-.165, .515), (-.126, .505), (-.09, .542), (-.045, .518), (0, .54), (.048, .522), (.092, .543), (.137, .505), (.177, .515), (.205, .467)]
    lower_rim = [(.205, .467), (.179, .357), (.138, .30), (.094, .316), (.045, .277), (0, .286), (-.05, .274), (-.095, .308), (-.145, .294), (-.184, .36), (-.205, .465)]
    mouth = face_relief("Jagged glowing abyss", upper_rim + lower_rim[1:-1], .224, .186, "furnace", "head")
    mouth.vertex_groups.clear()
    meshlib.blend_weight(mouth, "head", "jaw", lambda p: (.43 - p.z) / .16)
    tube("Torn upper lip", [(x, .244, z) for x, z in upper_rim], [.012] * len(upper_rim), "leather", "head", 6)
    tube("Serrated lower mandible", [(x, .239, z) for x, z in lower_rim], [.014] * len(lower_rim), "leather", "jaw", 6)
    face_relief("Triangular nasal hollow", [(-.022, .609), (0, .639), (.022, .609), (.035, .565), (0, .577), (-.035, .565)], .252, .225, "mouth", "head")
    for sign in (-1, 1):
        face_relief("Chiseled temple and cheek", [(sign * .16, .725), (sign * .208, .669), (sign * .19, .567), (sign * .218, .492), (sign * .165, .526), (sign * .114, .58), (sign * .144, .635)], .195, .267, "leather", "head")
        face_relief("V-cut eye socket", [(sign * .025, .651), (sign * .158, .714), (sign * .15, .646), (sign * .056, .614)], .25, .225, "mouth", "head")
        face_relief("Wicked ember eye", [(sign * .041, .648), (sign * .139, .688), (sign * .127, .649), (sign * .058, .631)], .261, .268, "rune", "head")
        tube("Knife-edged demonic brow", [(sign * .019, .268, .66), (sign * .089, .271, .699), (sign * .166, .21, .735)], [.014, .022, .005], "leather", "head", 5)
        tube("Carved horn", [(sign * .11, .204, .75), (sign * .19, .218, .78), (sign * .19, .21, .84), (sign * .155, .205, .87)], [.032, .025, .014, .001], "iron", "head")
        for j in range(4):
            x = sign * (.022 + j * .044)
            top = .526 - .012 * j
            length = (.043, .069, .05, .083)[j]
            tube("Irregular upper maw fang", [(x, .247, top), (x * .96, .267, top - length * .56), (x * .91, .253, top - length)], [.011 + j * .0015, .007, .0005], "ivory", "head", 7)
            low = .291 + .012 * j
            length = (.036, .047, .039, .061)[j]
            tube("Irregular lower maw fang", [(x, .245, low), (x * .96, .257, low + length * .6), (x * .89, .25, low + length)], [.01, .006, .0005], "ivory", "jaw", 7)
    # Incised luminous rune strokes, placed clear of the iron and face.
    for sign in (-1, 1):
        for z in (.32, .48, .64):
            x = sign * .252
            for path in [[(x - .014, .184, z - .025), (x + .014, .184, z + .025)], [(x + .014, .184, z - .025), (x - .014, .184, z + .025)], [(x, .184, z), (x, .184, z + .043)]]:
                tube("Engraved blood rune", path, [.0035] * len(path), "rune", "cover_front", 5)
    # Central sealing sigil below the mouth.
    tube("Seal diamond", [(0, .184, .14), (.045, .184, .185), (0, .184, .23), (-.045, .184, .185), (0, .184, .14)], [.005] * 5, "rune", "cover_front", 6)
    wings("cursed_grimoire")


def create_rig(mob):
    # Topological ordering permits face bones to follow an animated cover.
    pending = dict(JOINTS)
    ordered = []
    while pending:
        for name in list(pending):
            if PARENTS[name][0] == "root" or PARENTS[name][0] in ordered:
                ordered.append(name)
                del pending[name]
    meshlib.JOINTS, meshlib.PARENTS, meshlib.DEFORM = JOINTS, PARENTS, ordered
    rig = meshlib.build_armature()
    rig.name = PREFIX[mob] + "Armature"
    rig.data.name = rig.name
    return rig


def rotate(name, angle, axis=(1, 0, 0)):
    meshlib.set_axis_rotation(RIG.pose.bones[name], angle, Vector(axis))


def bat_special_pose(clip, time):
    """Baked airborne power stroke or asymmetric loss of lift; root stays put."""
    if clip == "spray":
        cycle = time / BAT_DURATIONS[clip] * math.tau
        # The wrist and membrane fan lag the humerus through a full power cycle.
        for sign, side in ((-1, "l"), (1, "r")):
            wave = math.sin(cycle + sign * .10)
            rotate("wing_arm_" + side, sign * (.56 * wave - .20), (0, 1, 0))
            rotate("wing_hand_" + side, sign * (.29 * math.sin(cycle - .65) + .18), (0, 1, 0))
            for finger in range(4):
                rotate(f"finger_{finger}_{side}", sign * ((finger - 1) * .16 * math.sin(cycle - .9) + .12 * finger - .2), (0, 0, 1))
            rotate("thumb_" + side, sign * .12 * wave, (0, 1, 0))
            rotate("ear_" + side, sign * (.19 + .055 * math.sin(cycle + sign * .4)), (0, 1, 0))
            rotate("leg_" + side, .25 + .10 * math.sin(cycle + sign * .25))
            rotate("foot_" + side, -.08 * math.sin(cycle + .6))
        rotate("pelvis", -.10 + .025 * math.sin(cycle), (0, 1, 0))
        rotate("spine", -.10 + .045 * math.sin(cycle - .3))
        rotate("head", -.20 + .025 * math.sin(cycle + .2))
        rotate("jaw", -.68 + .035 * math.sin(cycle * 2))
        meshlib.set_pelvis_offset(RIG, Vector((0, 0, .018 * math.sin(cycle))))
        return

    # Left membrane fails first; the right wing attempts one last power stroke.
    key = lambda points: meshlib.keyed(time, points)
    settle = meshlib.smoothstep(.65, 1.2, time)
    for sign, side in ((-1, "l"), (1, "r")):
        failure = meshlib.smoothstep(.06 if side == "l" else .30, .60 if side == "l" else .90, time)
        struggle = key([(0, 0), (.18, -.62), (.38, .38), (.72, 0), (1.4, 0)]) if side == "r" else 0
        rotate("wing_arm_" + side, sign * (.85 * failure + struggle), (0, 1, 0))
        rotate("wing_hand_" + side, sign * (1.45 * failure - .20 * struggle), (0, 1, 0))
        for finger in range(4):
            rotate(f"finger_{finger}_{side}", sign * (.20 + finger * .12) * failure, (0, 1, 0))
        rotate("thumb_" + side, sign * .65 * failure, (0, 1, 0))
        rotate("ear_" + side, sign * key([(0, 0), (.20, .16), (.75, -.34), (1.2, -.48)]), (0, 1, 0))
        rotate("leg_" + side, key([(0, 0), (.28, 1.05), (.65, 1.24), (1.2, .72)]) + sign * .10 * settle)
        rotate("foot_" + side, key([(0, 0), (.32, .88), (.75, .60), (1.2, .38)]))
    pitch = key([(0, 0), (.20, -.16), (.52, .48), (.95, 1.48), (1.2, 1.42)])
    roll = key([(0, 0), (.22, -.25), (.55, -.70), (.98, -.25), (1.2, -.16)])
    meshlib.set_world_rotation(RIG.pose.bones["pelvis"], meshlib.world_quaternion(pitch, 0, roll))
    rotate("spine", key([(0, 0), (.28, -.12), (.65, .32), (1.2, .16)]))
    rotate("head", key([(0, 0), (.22, -.25), (.7, .38), (1.2, .24)]))
    rotate("jaw", key([(0, 0), (.20, -.45), (.65, -.18), (1.2, -.07)]))
    # Ground the deformed skin, not a guessed bone sole. Only the pelvis pose
    # is corrected; the armature/root and planar position never travel.
    bpy.context.view_layer.update()
    evaluated = MESH.evaluated_get(bpy.context.evaluated_depsgraph_get())
    skin = evaluated.to_mesh()
    minimum = min(v.co.z for v in skin.vertices)
    evaluated.to_mesh_clear()
    lift = max(0.0, .015 - minimum)
    meshlib.set_pelvis_offset(RIG, Vector((0, 0, lift - max(0.0, minimum - .015) * settle)))


def pose(mob, clip, time):
    meshlib.reset_pose(RIG)
    if mob == "screech_bat" and clip in ("spray", "death"):
        bat_special_pose(clip, time)
        bpy.context.view_layer.update()
        return
    duration = DURATIONS[clip]
    phase = time / duration
    loop = clip in ("idle", "walk", "run")
    cycle = phase * 2 * math.pi
    amplitude = {"idle": .24, "walk": .43, "run": .67}.get(clip, .25)
    attack = meshlib.keyed(time, [(0, 0), (.20, .45), (.39, 1), (.50, 1), (.64, .75), (.92, .15), (1.2, 0)]) if clip == "attack" else 0
    hit = meshlib.keyed(time, [(0, 0), (.08, 1), (.18, .5), (.35, 0)]) if clip == "hit" else 0
    death = meshlib.smoothstep(.04, .8, time) if clip == "death" else 0
    for sign, side in ((-1, "l"), (1, "r")):
        wave = math.sin(cycle + sign * .10) if loop else math.sin(time * 7) * (1 - death)
        # Wings downstroke at the humerus; wrist recovers late and the fan
        # closes asymmetrically on upstroke. These are baked joint rotations.
        rotate("wing_arm_" + side, sign * (amplitude * wave - .25 * attack + .95 * death + sign * .25 * hit), (0, 1, 0))
        rotate("wing_hand_" + side, sign * (.18 * math.sin(cycle - .65 + sign * .1) + .20 * attack + .80 * death), (0, 1, 0))
        for finger in range(4):
            fold = .13 * math.sin(cycle - .9) if loop else .06 * math.sin(time * 9)
            rotate(f"finger_{finger}_{side}", sign * ((finger - 1) * fold + (.12 * finger - .2) * attack + (.24 + finger * .13) * death), (0, 0, 1))
        rotate("thumb_" + side, sign * (.10 * wave + .50 * death), (0, 1, 0))
    rotate("spine", -.1 * attack + .22 * hit + .65 * death + (.035 * math.sin(cycle) if loop else 0))
    rotate("pelvis", .025 * math.sin(cycle) if loop else -.10 * attack + .2 * death, (0, 1, 0))
    rotate("head", (-.20 * attack - .25 * hit + .4 * death) if mob == "screech_bat" else 0)
    jaw_opening = -.68 if mob == "screech_bat" else -.12
    rotate("jaw", jaw_opening * attack + .12 * death + (.025 * math.sin(cycle + .8) if loop else 0))
    if loop:
        meshlib.set_pelvis_offset(RIG, Vector((0, 0, .018 * math.sin(cycle - .6))))
    if mob == "screech_bat":
        for sign, side in ((-1, "l"), (1, "r")):
            rotate("ear_" + side, sign * (.07 * math.sin(cycle + sign * .4) + .19 * attack - .38 * death), (0, 1, 0))
            rotate("leg_" + side, .14 * math.sin(cycle + sign * .25) + .25 * attack + .95 * death)
            rotate("foot_" + side, -.12 * math.sin(cycle + .6) + .55 * death)
    else:
        rotate("cover_front", .98 * attack + .04 * math.sin(cycle) + .02 * death, (0, 0, 1))
        rotate("cover_back", -.28 * attack - .025 * math.sin(cycle + .4) - .02 * death, (0, 0, 1))
        for j in range(6):
            flutter = (.018 + .025 * attack) * math.sin(time * (18 + j * 2) + j)
            # Cyclic flutter matches loop endpoints; attack pages have a fast
            # staggered unfurl then close during recovery.
            if loop: flutter = .027 * math.sin(cycle * 2 + j * .8)
            rotate(f"page_{j}", .72 * attack * (j / 5) + flutter * (1 - death), (0, 0, 1))
    bpy.context.view_layer.update()


def actions(mob):
    RIG.animation_data_create()
    result = []
    for clip, duration in (BAT_DURATIONS if mob == "screech_bat" else DURATIONS).items():
        action = bpy.data.actions.new(PREFIX[mob] + "_" + clip.capitalize())
        action.use_fake_user = True
        RIG.animation_data.action = action
        frames = round(duration * FPS)
        for frame in range(frames + 1):
            pose(mob, clip, frame / FPS)
            for pb in RIG.pose.bones:
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis": pb.keyframe_insert("location", frame=frame)
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for point in curve.keyframe_points: point.interpolation = "LINEAR"
        action.use_frame_range = True
        action.frame_start, action.frame_end = 0, frames
        result.append(action)
    RIG.animation_data.action = None
    meshlib.reset_pose(RIG)
    return result


def animated_bounds(mesh, clips, include_death=False):
    """Evaluate every baked sample, including wing tips, in exported axes."""
    low = np.full(3, np.inf)
    high = np.full(3, -np.inf)
    death_bounds = None
    dependency_graph = bpy.context.evaluated_depsgraph_get()
    for action in clips:
        RIG.animation_data.action = action
        RIG.animation_data.action_slot = action.slots[0]
        for frame in range(round(action.frame_end) + 1):
            bpy.context.scene.frame_set(frame)
            evaluated = mesh.evaluated_get(dependency_graph)
            evaluated_mesh = evaluated.to_mesh()
            coords = np.empty(len(evaluated_mesh.vertices) * 3, dtype=np.float32)
            evaluated_mesh.vertices.foreach_get("co", coords)
            coords = coords.reshape(-1, 3)
            exported = np.column_stack((coords[:, 0], coords[:, 2], -coords[:, 1]))
            low = np.minimum(low, exported.min(axis=0))
            high = np.maximum(high, exported.max(axis=0))
            if include_death and action.name == "ScreechBat_Death" and frame == round(action.frame_end):
                death_bounds = {"min": exported.min(axis=0).tolist(), "max": exported.max(axis=0).tolist()}
            evaluated.to_mesh_clear()
    RIG.animation_data.action = None
    meshlib.reset_pose(RIG)
    bounds = {"min": low.tolist(), "max": high.tolist()}
    return (bounds, death_bounds) if include_death else bounds


def metadata(mob, output, mesh, clips):
    doc, raw = meshlib.glb_document(output)
    primitives = [p for m in doc["meshes"] for p in m["primitives"]]
    positions = [doc["accessors"][p["attributes"]["POSITION"]] for p in primitives]
    bounds_min = [min(a["min"][i] for a in positions) for i in range(3)]
    bounds_max = [max(a["max"][i] for a in positions) for i in range(3)]
    durations = {a["name"]: max(doc["accessors"][s["input"]]["max"][0] for s in a["samplers"]) for a in doc["animations"]}
    # Read binary root translation samples, not optional accessor min/max.
    json_length = struct.unpack_from("<I", raw, 12)[0]
    binary_start = 20 + json_length + 8
    root_index = next(i for i, n in enumerate(doc["nodes"]) if n.get("name") == "root")
    drift = 0.0
    for a in doc["animations"]:
        for channel in a["channels"]:
            if channel["target"] != {"node": root_index, "path": "translation"}: continue
            accessor = doc["accessors"][a["samplers"][channel["sampler"]]["output"]]
            view = doc["bufferViews"][accessor["bufferView"]]
            offset = binary_start + view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            values = np.ndarray((accessor["count"], 3), dtype="<f4", buffer=raw, offset=offset, strides=(view.get("byteStride", 12), 4))
            drift = max(drift, float(np.ptp(values, axis=0).max()))
    head = JOINTS["head"][0]
    bat_bounds = animated_bounds(mesh, clips, True) if mob == "screech_bat" else None
    data = {
        "asset": output.name, "mob": mob, "display": mob.replace("_", " ").title(),
        "skeleton": RIG.name + "/Skeleton3D", "bone_count": len(doc["skins"][0]["joints"]),
        "bone_names": [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]],
        "unit": "metres", "forward": [0, 0, -1], "up": [0, 1, 0],
        "authoring_forward": [0, 1, 0], "authoring_up": [0, 0, 1],
        "rest_bounds_min": bounds_min, "rest_bounds_max": bounds_max,
        "animated_bounds_m": bat_bounds[0] if bat_bounds else animated_bounds(mesh, clips),
        **({"end_death_bounds_m": bat_bounds[1], "death_ground_clearance_m": bat_bounds[1]["min"][1]} if bat_bounds else {}),
        "rest_head_position": [head[0], head[2], -head[1]],
        "mesh_triangles": sum(doc["accessors"][p["indices"]]["count"] // 3 for p in primitives),
        "mesh_vertices": sum(p["count"] for p in positions), "mesh_count": len(doc["meshes"]),
        "surface_count": len(primitives), "max_skin_influences": 4,
        "materials": [m["name"] for m in doc["materials"]], "embedded_images": len(doc["images"]),
        "material_maps": [{"name": m["name"], "atlas_size": SURFACES[m["name"].removeprefix("Flying_").lower()]["size"],
            "base_color": m["pbrMetallicRoughness"].get("baseColorTexture"), "metallic_roughness": m["pbrMetallicRoughness"].get("metallicRoughnessTexture"),
            "normal": m.get("normalTexture"), "emission": m.get("emissiveTexture"), "double_sided": m.get("doubleSided", False)} for m in doc["materials"]],
        "texture_convention": "Embedded PNG; pigment sRGB, OpenGL tangent normal and roughness linear; 12-pixel dilated islands; no baked lighting or AO.",
        "uv_map": "UVMap", "animations": durations,
        "clips": {key: {"name": PREFIX[mob] + "_" + key.capitalize(), "duration": durations[PREFIX[mob] + "_" + key.capitalize()], "loop": key in ("idle", "walk", "run", "spray"), **({"impact": .5, "release": .5} if key == "attack" else {})} for key in (BAT_DURATIONS if mob == "screech_bat" else DURATIONS)},
        "authoring_fps": FPS, "root_translation_drift": drift,
        "flight": "Walk/Run are slow/fast in-place flight. Physics owns altitude; no root translation. Boss shares this mesh with visual-only scale and explicit collision resizing.",
        "source": "Original geometry, procedural pigment and authored skeletal motion. No third-party assets or redistributed reference images. Shared atlas machinery: tools/prepare_forest_mobs.py.",
        "license": "CC-BY-NC-SA-4.0", "authoring_tool": bpy.app.version_string, "seed": SEED,
        "reproducer": "python tools/build_flying_mobs.py " + mob,
    }
    output.with_suffix(".json").write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print("FLYING_METADATA", json.dumps(data, indent=2))
    return data


def captures(mob, work, clips):
    scene = bpy.context.scene
    directory = work / "captures"
    directory.mkdir(parents=True, exist_ok=True)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x, scene.render.resolution_y = 960, 640
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new("Neutral review world")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (.08, .08, .08, 1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = .5
    target = Vector((0, 0, .57))
    for name, loc, power, size in (("Key", (2, 3, 4), 450, 3), ("Fill", (-2, 2, 1.5), 240, 3), ("Rim", (-1, -3, 3), 400, 2)):
        data = bpy.data.lights.new(name, "AREA")
        data.energy, data.size = power, size
        light = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(light)
        light.location = loc
        light.rotation_euler = (target - light.location).to_track_quat("-Z", "Y").to_euler()
    camera_data = bpy.data.cameras.new("Review camera")
    camera_data.type, camera_data.ortho_scale = "ORTHO", 3.45
    camera = bpy.data.objects.new("Review camera", camera_data)
    bpy.context.collection.objects.link(camera)
    scene.camera = camera
    views = {"front": (0, 4, .67), "side": (4, 0, .65), "threeq": (2.6, 4, 1.75), "back": (0, -4, .75)}
    review = [("rest", 0, v) for v in views]
    review += [("walk", t, "front") for t in (0, .125, .25, .375, .5, .625, .75, .875)]
    review += [("run", t, "threeq") for t in (.15, .45)]
    review += [("attack", t, "threeq") for t in (.20, .50, .80)]
    review += [("hit", .08, "threeq"), ("death", .8, "threeq")]
    if mob == "screech_bat":
        review += [("spray", t, "threeq") for t in (0, .15, .30, .45, .60)]
        review += [("death", t, "threeq") for t in (0, .20, .50, 1.10, 1.40)]
        review += [("death", 1.40, "side"), ("death", 1.40, "front")]
    views["front_close"] = (0, 4, .68)
    views["attack_close"] = (-3, 4, 1.0) if mob == "cursed_grimoire" else (1.5, 4, 1.0)
    review += [("rest", 0, "front_close"), ("attack", .5, "attack_close")]
    by_key = {a.name.split("_")[-1].lower(): a for a in clips}
    for key, t, view in review:
        RIG.animation_data.action = None if key == "rest" else by_key[key]
        if key == "rest": meshlib.reset_pose(RIG)
        elif RIG.animation_data.action.slots:
            RIG.animation_data.action_slot = RIG.animation_data.action.slots[0]
        scene.frame_set(round(t * FPS))
        close = view.endswith("close")
        camera_data.ortho_scale = (.98 if mob == "cursed_grimoire" else .9) if close else 3.45
        view_target = Vector((0, .1, .56 if mob == "cursed_grimoire" else .67)) if close else target
        camera.location = views[view]
        camera.rotation_euler = (view_target - camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(directory / f"{key}_{t:.3f}_{view}.png")
        bpy.ops.render.render(write_still=True)
    print("FLYING_CAPTURES", directory)


def main():
    global RIG, MESH
    parser = argparse.ArgumentParser()
    parser.add_argument("mob", choices=PREFIX)
    parser.add_argument("--no-captures", action="store_true")
    parser.add_argument("--captures-only", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    mob = args.mob
    work = ROOT / ".runtime" / "flying-source" / mob
    work.mkdir(parents=True, exist_ok=True)
    if args.captures_only:
        bpy.ops.wm.open_mainfile(filepath=str(work / "authored.blend"))
        RIG = bpy.data.objects[PREFIX[mob] + "Armature"]
        captures(mob, work, list(bpy.data.actions))
        return
    random.seed(SEED)
    meshlib.reset_scene()
    (bat if mob == "screech_bat" else grimoire)()
    RIG = create_rig(mob)
    mesh = meshlib.join_parts(PARTS[0], PARTS[1:], PREFIX[mob] + "Skin")
    meshlib.unwrap_per_material(mesh)
    meshlib.bake_materials(mesh, mob, work / "textures")
    for material in mesh.data.materials:
        material.use_backface_culling = False
        if material.name == "Flying_Iron":
            material.node_tree.nodes.get("Principled BSDF").inputs["Metallic"].default_value = .78
    meshlib.skin_to_rig(mesh, RIG)
    MESH = mesh
    clips = actions(mob)
    meshlib.RIG, meshlib.MESH = RIG, mesh
    output = ROOT / "assets" / "characters" / "flying" / ("ironwood_" + mob + ".glb")
    output.parent.mkdir(parents=True, exist_ok=True)
    meshlib.setup_nla_and_export(clips, output)
    metadata(mob, output, mesh, clips)
    bpy.ops.wm.save_as_mainfile(filepath=str(work / "authored.blend"))
    if not args.no_captures:
        captures(mob, work, clips)


if __name__ == "__main__":
    main()
