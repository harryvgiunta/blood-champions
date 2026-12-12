"""Bake the Ashen Gargoyle from the local basalt gargoyle, in glTF metres.

python tools/prepare_ashen_gargoyle.py   (NumPy, SciPy, Pillow)
The body keeps its Quaternius-derived weights. Replace the old folded wings,
re-set the six wing joints, and author the flight takes directly on the skin's
rest frames, without reimporting the ground locomotion or its scale tracks.
"""
from __future__ import annotations

import hashlib
import io
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation

from glb_animation_merge import clip_durations, read_glb, write_glb
from prepare_warband_looks import Blob, accessor_data, smoothstep

CHAR = Path(__file__).resolve().parents[1] / 'assets/characters'
SOURCE = CHAR / 'devils/ironwood_gargoyle.glb'
SHA256 = '078a976ef32fbf2f3910e51c1e711430ecfd8d9bd61ead77f40752bfa49e7661'
OUT = CHAR / 'sanctuary/ironwood_ashen_gargoyle.glb'
PREFIX = 'AshenGargoyle'
SCALE = .55
FPS = 60
FRAMES = dict(Idle=96, Walk=42, Run=30, Attack=72, Hit=27, Death=66)
STRIDE = dict(Walk=1.89, Run=2.6)
SIDES = {'l': -1, 'r': 1}
# Shoulder, elbow, high carpal joint. Model one wing, mirror through the spine.
ARM = np.array([[.096, 1.30, .083], [.41, 1.45, .215], [.845, 1.62, .062]])


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def paint(doc, data, blob):
    """Pale fly ash over basalt. Broken incandescent cores, dark spalled edges.

    One shared set. The web, horn and hide differ in tint and in how much
    light comes through the same split; the eye is untextured hot glass.
    """
    size = 768

    def source(key):
        image = next(i for i in doc['images'] if i['name'] == 'stone_' + key)
        view = doc['bufferViews'][image['bufferView']]
        start = view['byteOffset']
        im = Image.open(io.BytesIO(data[start:start + view['byteLength']]))
        return np.asarray(im.resize((size, size), Image.Resampling.LANCZOS), float)

    grain = (source('albedo')[:, :, 0] - 61) / 15
    old = source('emission')[:, :, 0] / 100
    rng = np.random.default_rng(1847)
    v, u = (np.indices((size, size)) + .5) / size
    # Periodic warping breaks the straight thermal fractures into chips.
    x = u + .005*np.sin(38*np.pi*v) + .002*np.sin(86*np.pi*(u+v))
    y = v + .008*np.sin(18*np.pi*u) + .003*np.cos(64*np.pi*(u-v))
    sites = cKDTree(rng.random((39, 2)), boxsize=1)
    dist, cells = sites.query(np.stack([x % 1, y % 1], -1), k=2)
    gap = (dist[..., 1] - dist[..., 0]) * size
    width = 2.18 + .86*np.sin(10*np.pi*u + np.sin(24*np.pi*v)) + .29*grain
    vein = 1 - smoothstep(width, width+1.8, gap)
    heat = rng.random((39, 39))
    a, b = np.sort(cells, axis=2).transpose(2, 0, 1)
    hot = smoothstep(.24, .62, heat[a, b])
    glow = np.maximum(vein*hot, old) + .46*hot*np.exp(-gap/7)
    split = np.exp(-gap/5)
    chalk = (1 + .103*grain - .66*split - .28*old)[..., None] * [187, 185, 176]
    chalk += (vein*hot)[..., None] * [88, 14, 0]
    fire = np.stack([glow, .46*glow**1.45, .085*glow**2], -1) * 255
    relief = .13*grain - 1.9*split - .24*old
    dv, du = np.gradient(relief)
    n = (source('normal') - 127.5) / 127.5
    n[..., :2] *= 3
    n[..., 0] -= du
    n[..., 1] += dv
    rough = source('roughness')
    rough[..., 1] += 16 - 73*glow
    rough[..., 2] = 0
    images = []
    for name, rgb, res, fmt in [('Cinder', fire, size, 'PNG'), ('Relief', (unit(n)+1)*127.5, 512, 'PNG'),
                                ('Chalk', chalk, size, 'JPEG'), ('Rough', rough, 384, 'PNG')]:
        im = Image.fromarray(np.clip(rgb, 0, 255).astype('uint8')).resize((res, res))
        out = io.BytesIO()
        im.save(out, fmt, quality=92, optimize=True)
        images.append(dict(name=PREFIX+'_'+name, mimeType='image/'+fmt.lower(),
                           bufferView=blob.add_view(out.getvalue())))
    doc['images'] = images
    doc['textures'] = [dict(sampler=0, source=i) for i in range(len(images))]

    def stone(name, tint, emission):
        return dict(name=PREFIX+'_'+name, doubleSided=True, normalTexture=dict(index=1),
                    pbrMetallicRoughness=dict(baseColorTexture=dict(index=2), metallicFactor=0,
                                              baseColorFactor=[*tint, 1], metallicRoughnessTexture=dict(index=3)),
                    emissiveTexture=dict(index=0), emissiveFactor=[1, .84, .5],
                    extensions={'KHR_materials_emissive_strength': dict(emissiveStrength=emission)})

    _, dark, _, eye = doc['materials']
    dark['name'] = PREFIX+'_Maw'
    eye['name'] = PREFIX+'_Coal'
    eye['emissiveFactor'] = [1, .26, .018]
    doc['materials'] = [stone('Pumice', [.94, .99, 1], 4.2), dark,
                        stone('Flint', [.29, .25, .235], 1.3), eye,
                        stone('Sail', [.255, .295, .36], 2.7)]


class Rig:
    def __init__(self, doc, binary):
        self.skin = doc['skins'][0]
        self.joints = self.skin['joints']
        self.nodes = [doc['nodes'][i] for i in self.joints]
        self.names = [node['name'] for node in self.nodes]
        self.index = {name: i for i, name in enumerate(self.names)}
        self.parent = {self.joints.index(c): j for j, node in enumerate(self.nodes)
                       for c in node.get('children', [])}
        raw = accessor_data(doc, binary, self.skin['inverseBindMatrices'])
        self.bind = np.linalg.inv(raw.reshape(-1, 4, 4).transpose(0, 2, 1).astype(float))
        self.axes = self.bind[:, :3, :3]
        self.origins = self.bind[:, :3, 3]

    def refit(self, blob):
        self.origins *= SCALE
        self.axes[:] = Rotation.from_matrix(self.axes).as_matrix()
        for side, sign in SIDES.items():
            for n, point in enumerate(ARM, 1):
                self.origins[self.index[f'wing_{n:02}_{side}']] = point * [sign, 1, 1]
        for j, node in enumerate(self.nodes):
            # Skin order is root-to-tip, unlike the glTF node array.
            parent = np.eye(4) if j == 0 else self.bind[self.parent[j]]
            local = np.linalg.inv(parent) @ self.bind[j]
            node.pop('scale', None)
            node['rotation'] = Rotation.from_matrix(local[:3, :3]).as_quat().tolist()
            node['translation'] = local[:3, 3].tolist() if j else [0, 0, 0]
        ibm = np.linalg.inv(self.bind).transpose(0, 2, 1).reshape(-1, 16)
        self.skin['inverseBindMatrices'] = blob.add(ibm, 'MAT4', target=None)


def body(doc, data, rig):
    wing = [i for name, i in rig.index.items() if name.startswith('wing_')]
    for p in doc['meshes'][0]['primitives']:
        attr = p['attributes']
        pos, normals, uv, joints, weights = [accessor_data(doc, data, attr[k]) for k in
                                             ('POSITION', 'NORMAL', 'TEXCOORD_0', 'JOINTS_0', 'WEIGHTS_0')]
        faces = accessor_data(doc, data, p['indices']).reshape(-1, 3)
        remove = (np.isin(joints, wing) & (weights > 0)).any(axis=1)
        faces = faces[~remove[faces].any(axis=1)]
        used, indices = np.unique(faces.ravel(), return_inverse=True)
        xyz = pos[used] * SCALE
        normal = normals[used]
        if p['material'] == 3:
            # Turn the tiny basalt pupils into narrow angled slashes of light.
            sign = np.sign(xyz[:, 0])
            dx = xyz[:, 0] - sign*.079
            xyz[:, 0] += dx*1.18
            xyz[:, 1] += .66*sign*dx
            xyz[:, 2] -= .004
            normal[:, 0] = (normal[:, 0] - .66*sign*normal[:, 1])/2.18
        yield xyz, unit(normal), uv[used], joints[used], weights[used], indices


def wings(rig):
    """Radial panels run from the wrist to the notched edge. Struts ride the
    same weight field as the web, including across the elbow and wrist bends.
    """
    shoulder, elbow, wrist = ARM
    flank = np.array([.073, 1.006, .064])
    tips = np.array([[1.886, 1.315, .626], [1.697, .988, .81], [1.37, .793, .87],
                     [.979, .689, .79], [.55, .683, .548], flank, shoulder, elbow])
    vertices, normals, texcoords, triangles = [], [], [], []

    def patch(p, n, uv):
        grid = np.arange(p.size//3).reshape(p.shape[:2]) + len(vertices)
        i, j, k, l = [z.ravel() for z in (grid[:-1, :-1], grid[1:, :-1], grid[1:, 1:], grid[:-1, 1:])]
        triangles.extend([np.stack([i, j, k], -1), np.stack([i, k, l], -1)])
        vertices.extend(p.reshape(-1, 3))
        normals.extend(n.reshape(-1, 3))
        texcoords.extend(uv.reshape(-1, 2))

    radial = np.linspace(0, 1, 12)[:, None, None]
    across = np.linspace(0, 1, 9)[None, :, None]
    spars = []
    for i, tip in enumerate(tips):
        bow = [.095, .016, -.036] if i == 0 else [.033, .02, .014] if i < 5 else [0, 0, 0]
        spars.append(wrist + radial*(tip-wrist) + np.sin(np.pi*radial)*bow)
    for i, (a, b) in enumerate(zip(spars, spars[1:])):
        sheet = a + (b-a)*across
        fold = np.sin(np.pi*across)
        if i < 5:
            sheet += (wrist-sheet)*fold*radial**2*[.18, .135, .14, .16, .22][i]
            sheet += fold*np.sin(np.pi*radial)*[0, -.022, .052]
        else:
            sheet += fold*np.sin(np.pi*radial)*[0, 0, .027]
        dr, ds = np.gradient(sheet, axis=(0, 1))
        ds[0] = ds[1]
        uv = sheet[..., :2]*[.71, -.78] + sheet[..., 2:3]*[.04, .18]
        patch(sheet, unit(np.cross(dr, ds)), uv)
    web_count = len(vertices)

    def spar(path, radii, sides=10):
        path = np.asarray(path)
        axis = unit(np.gradient(path, axis=0))
        right = unit(np.cross(axis, [0, 0, 1]))
        ang = np.linspace(0, 2*np.pi, sides+1)[None, :, None]
        n = right[:, None]*np.cos(ang) + np.cross(axis, right)[:, None]*np.sin(ang)
        p = path[:, None] + n*np.asarray(radii)[:, None, None]
        uv = np.stack(np.meshgrid(np.linspace(0, .14, sides+1), np.linspace(0, .85, len(path))), -1)
        patch(p, n, uv)

    spar([shoulder, .5*(shoulder+elbow), elbow, .5*(elbow+wrist), wrist, wrist+[.038, .015, -.005]],
         [.067, .05, .06, .039, .05, 0], 14)
    for i, line in enumerate(spars[:5]):
        thickness = .038 if i == 0 else .022
        spar(np.vstack([line[:, 0], line[-1, 0]+(line[-1, 0]-line[-2, 0])*.45]),
             [*np.linspace(thickness, .009, len(line)), 0], 8)
    # A backward hook and a short dewclaw on the leading edge.
    for base, size in [(wrist, 1), (elbow, .66)]:
        spar(base + size*np.array([[0,0,0], [.034,.074,-.021], [.092,.137,-.018], [.195,.18,.027]]),
             np.array([.04, .029, .015, 0])*size)

    xyz = np.array(vertices)
    x = xyz[:, 0]
    f = smoothstep(.09, .26, x)
    g = smoothstep(.28, .59, x)
    h = smoothstep(.67, 1.1, x)
    weights = np.stack([1-f, f-g, g-h, h], -1)
    tri = np.concatenate(triangles)
    a, b, c = xyz[tri].transpose(1, 0, 2)
    face = np.cross(b-a, c-a)
    # Drop the collapsed half-quads at the radial poles and horn tips.
    valid = np.linalg.norm(face, axis=1) > 1e-9
    flip = (face * np.array(normals)[tri].mean(1)).sum(1) < 0
    tri[flip] = tri[flip, ::-1]
    for is_web in [False, True]:
        which = valid & ((tri[:, 0] < web_count) == is_web)
        idx, local = np.unique(tri[which].ravel(), return_inverse=True)
        for side, sign in SIDES.items():
            mirror = [sign, 1, 1]
            bones = [rig.index['spine_03']] + [rig.index[f'wing_{n:02}_{side}'] for n in range(1, 4)]
            skin = np.tile(np.array(bones, np.uint8), (len(idx), 1))
            yield (xyz[idx]*mirror, np.array(normals)[idx]*mirror, np.array(texcoords)[idx], skin,
                   weights[idx], local.reshape(-1, 3)[:, ::sign].ravel())


def mesh(doc, data, rig, blob):
    surfaces = [[part] for part in body(doc, data, rig)] + [[]]
    for mat, part in zip([2, 2, 4, 4], wings(rig)):
        surfaces[mat].append(part)
    prims = []
    for mat, parts in enumerate(surfaces):
        offsets = np.cumsum([0] + [len(p[0]) for p in parts[:-1]])
        ind = np.concatenate([p[-1]+off for off, p in zip(offsets, parts)])
        pos, n, uv, j, w = [np.concatenate(field) for field in list(zip(*parts))[:-1]]
        attrs = dict(POSITION=blob.add(pos.astype('f'), 'VEC3', bounds=True), NORMAL=blob.add(n, 'VEC3'),
                     TEXCOORD_0=blob.add(uv, 'VEC2'), JOINTS_0=blob.add(j, 'VEC4'),
                     WEIGHTS_0=blob.add(w/w.sum(1, keepdims=True), 'VEC4'))
        prims.append(dict(material=mat, attributes=attrs, indices=blob.add(ind, 'SCALAR', 5123, 34963)))
    doc['meshes'] = [dict(name=PREFIX, primitives=prims)]
    doc.update(accessors=blob.accessors, bufferViews=blob.views)
    return Skin(doc, blob.data)


class Skin:
    """One linear blend solve shared by the landing bake and readback."""
    def __init__(self, doc, data):
        prims = doc['meshes'][0]['primitives']

        def attribute(key):
            return np.concatenate([accessor_data(doc, data, p['attributes'][key]) for p in prims])

        self.pos = attribute('POSITION')
        self.points = np.column_stack([self.pos, np.ones(len(self.pos))])
        self.joints = attribute('JOINTS_0')
        self.weights = attribute('WEIGHTS_0')
        assert np.allclose(self.weights.sum(1), 1)

    def deform(self, transforms):
        moved = np.zeros_like(self.pos)
        for joint, w in zip(self.joints.T, self.weights.T):
            moved += np.einsum('ijk,ik->ij', transforms[joint, :3], self.points) * w[:, None]
        return moved


def angles(x=0, y=0, z=0):
    return Rotation.from_euler('xyz', np.stack(np.broadcast_arrays(x, y, z), -1), degrees=True).as_matrix()


def motion(name):
    """World-space joint swings from bind. Drive the shoulders into each
    power stroke before the wrist follows; fold the tips back on recovery.
    Keep the feet pointed astern even while the pelvis rocks under the ribs.
    """
    t = np.arange(FRAMES[name]+1)/FPS
    cycle = 2 if name == 'Idle' else 1
    speed = {'Walk': .52, 'Run': 1}.get(name, 0)
    cast = name == 'Attack'
    hit = name == 'Hit'
    death = name == 'Death'
    phase = 2*np.pi*cycle*t/t[-1]
    if death:
        phase = 2*np.pi*smoothstep(0, .98, t)
    rise = smoothstep
    load = rise(.03, .36, t)*(1-rise(.4, .58, t)) if cast else 0
    release = rise(.38, .6, t)*(1-rise(.65, 1.08, t)) if cast else 0
    flinch = rise(0, .105, t)*(1-rise(.13, .45, t)) if hit or death else 0
    drop = rise(.1, .7, t) if death else 0
    if cast:
        phase = phase*.52 + np.pi*.96*rise(.66, 1.2, t)
    if hit:
        phase = np.pi*.64*np.sin(np.pi*t/t[-1])
    if death:
        phase *= .32
    beat = np.cos(phase)
    sway = np.sin(phase/cycle)
    lift = -np.cos(phase-.53)*(1-.44*speed)
    bob = .093 + .062*lift - .074*load + .091*release + .047*flinch
    shift = np.stack([.024*sway, bob, -.018*np.sin(phase)+.071*load-.095*release+.10*flinch], -1)
    pitch = -22-32*speed + 4*np.sin(phase-.21) - 15*load + 19*release + 24*flinch - 73*drop
    bank = (2+speed*4)*sway + 11*flinch - 9*release + 5*drop
    yaw = 4*np.sin(phase/cycle+.2) - 18*load + 15*release
    pose = {
        'pelvis': angles(.25*pitch, -yaw*.4, bank*.6),
        'spine_01': angles(.52*pitch, 0, bank*.72),
        'spine_02': angles(.81*pitch, yaw*.52, bank*.92),
        'spine_03': angles(pitch, yaw, bank),
        'neck_01': angles(.56*pitch + 8*release, yaw*.85, bank*.66),
        'Head': angles(-5+2*np.sin(phase-.81)-11*load+29*release+19*flinch-59*drop, 5*sway, bank*.32),
    }
    pose['jaw'] = pose['Head'] @ angles(-4-2*np.sin(phase)-21*release-17*flinch-9*drop)
    for i in range(1, 4):
        pose[f'tail_{i:02}'] = angles(-28-22*speed+9*i+13*np.cos(phase-i*.75)-19*release-(19+9*i)*drop,
                                       (6+7*i)*np.sin(phase/cycle-i*.63), bank*.4)
    for side, s in SIDES.items():
        # The fold is strongest at the wingtip, travelling out late on
        # the upstroke. Counter-pitch the shoulder as the body dives.
        for i in range(3):
            sweep = phase - i*.49
            elevation = (23+3*i-6*speed)*np.cos(sweep) + 2 - 4*i
            trail = 8+speed*11+(6+6*i)*np.maximum(0, -np.sin(sweep))
            twist = -7 - 10*speed + 8*np.sin(sweep)
            elevation = elevation*(1-load-release-drop) + (15-12*i)*load + (16-7*i)*release + 12*flinch
            trail = trail*(1-release-drop) + (17+9*i)*load - 5*release + (16+14*i)*drop
            pose[f'wing_{i+1:02}_{side}'] = angles(twist*(1-drop)-47*drop, -s*trail,
                                                  s*(elevation-11*drop)+bank*(1-drop)*.64)
        tuck = 40-39*speed+5*np.sin(phase-.6)+s*8+17*load-15*release
        pose['thigh_'+side] = angles(tuck*(1-drop)-89*drop, -s*12, s*(14+3*beat+8*load))
        shin = -66-18*speed+6*np.sin(phase-1.2)+s*6-12*load
        pose['calf_'+side] = angles(shin*(1-drop)-91*drop, 0, -s*8)
        pose['foot_'+side] = angles(-62-9*speed+9*np.sin(phase-1.8)-24*drop, -s*14, s*5)
        # Gather into the sternum, then throw up and out. The right wrist
        # is the gameplay release socket; the left claw counters wide.
        lead = side == 'r'
        up = release if lead else .47*release
        open_arm = 19*speed + 18*flinch
        shoulder = -57 + open_arm + 6*np.sin(phase-.47) + 17*load + 96*up + 35*drop
        upper_yaw = -17-27*speed + 7*sway + 54*load + (73 if lead else 9)*release + 32*drop
        lower_yaw = 58-57*speed + 5*sway + 61*load + (31 if lead else -25)*release - 23*flinch
        elbow = -27 + 5*np.cos(phase-.45) + 42*load + 68*up + 19*flinch + 32*drop
        pose['upperarm_'+side] = angles(0, s*upper_yaw) @ angles(0, 0, s*shoulder)
        pose['lowerarm_'+side] = angles(0, s*lower_yaw) @ angles(0, 0, s*elbow)
        pose['hand_'+side] = angles(0, s*(lower_yaw+9*load)) @ angles(0, 0, s*(elbow-19+41*up))
        for finger in ('pinky', 'ring', 'middle', 'index'):
            for n in (1, 2, 3):
                curl = (12+4*load-16*release+3*np.cos(phase-.28*n))*n
                pose[f'{finger}_{n:02}_{side}'] = pose['hand_'+side] @ angles(0, 0, -s*curl)
    if death:
        shift[:, 1] -= .94*rise(.16, .69, t)
    return pose, shift


def keyframes(rig, name, blob, skin):
    pose, shift = motion(name)
    samples = FRAMES[name]+1
    times = blob.add((np.arange(samples, dtype='f')/FPS)[:, None], 'SCALAR', target=None, bounds=True)
    clip = dict(name=PREFIX+'_'+name, channels=[], samplers=[])

    def track(j, path, values):
        out = blob.add(values, 'VEC'+str(values.shape[-1]), target=None)
        clip['channels'].append(dict(sampler=len(clip['samplers']), target=dict(node=rig.joints[j], path=path)))
        clip['samplers'].append(dict(input=times, interpolation='LINEAR', output=out))

    axes = [np.eye(3)]
    for j, bone in enumerate(rig.names[1:], 1):
        parent = rig.parent[j]
        axes.append(pose.get(bone, axes[parent]))
        if bone not in pose:
            continue
        local = (axes[parent] @ rig.axes[parent]).swapaxes(-1, -2) @ (axes[j] @ rig.axes[j])
        q = Rotation.from_matrix(local).as_quat()
        invert = np.sum(q[1:]*q[:-1], axis=1) < 0
        q[1:] *= np.where(np.cumsum(invert) % 2, -1, 1)[:, None]
        track(j, 'rotation', q)
    pelvis = rig.index['pelvis']
    if name == 'Death':
        # Catch the first contact anywhere on the falling figure, then
        # pivot onto the chest. Move the pelvis, not the locomotion root.
        for frame, displacement in enumerate(shift):
            deforms = np.zeros((len(axes), 3, 4))
            deforms[0, :, :3] = axes[0]
            for j in range(1, len(axes)):
                parent = deforms[rig.parent[j]]
                pivot = rig.origins[j]
                rotation = axes[j][frame]
                deforms[j, :, :3] = rotation
                deforms[j, :, 3] = (parent[:, :3] - rotation) @ pivot + parent[:, 3]
            floor = skin.deform(deforms)[:, 1].min()
            displacement[1] = max(displacement[1], .002-floor)
    track(pelvis, 'translation', rig.nodes[pelvis]['translation'] + shift @ rig.axes[0])
    return clip


def measure(path):
    """Read skin and tracks back out, measure forward kinematics in metres."""
    doc, data = read_glb(path)
    rig = Rig(doc, data)
    prims = doc['meshes'][0]['primitives']
    skin = Skin(doc, data)
    pos = skin.pos
    low, high = pos.min(0), pos.max(0)
    lengths = clip_durations(doc)
    clips = {}
    for clip, name in zip(doc['animations'], FRAMES):
        tracks = {}
        for chan in clip['channels']:
            target = chan['target']
            sampler = clip['samplers'][chan['sampler']]
            values = accessor_data(doc, data, sampler['output'])
            tracks[rig.joints.index(target['node']), target['path']] = values
        fk = np.zeros((FRAMES[name]+1, len(rig.names), 4, 4))
        for j, node in enumerate(rig.nodes):
            rot = tracks.get((j, 'rotation'), node['rotation'])
            fk[:, j, :3, :3] = Rotation.from_quat(rot).as_matrix()
            fk[:, j, :3, 3] = tracks.get((j, 'translation'), node['translation'])
            fk[:, j, 3, 3] = 1
            if j:
                fk[:, j] = fk[:, rig.parent[j]] @ fk[:, j]
        loop = name in ('Idle', 'Walk', 'Run')
        assert not loop or np.allclose(fk[0], fk[-1], atol=1e-5)
        assert not fk[:, 0, :3, 3].any()
        heights, spans = [], []
        for transforms in fk @ np.linalg.inv(rig.bind):
            moved = skin.deform(transforms)
            heights.append([moved[:, 1].min(), moved[:, 1].max()])
            spans.append(np.ptp(moved[:, 0]))
        key = clip['name']
        entry = dict(name=key, duration=round(lengths[key], 6), loop=loop,
                     impact=.6 if name == 'Attack' else None,
                     wingspan=round(float(max(spans)), 4),
                     min_y=round(float(np.min(heights)), 4), max_y=round(float(np.max(heights)), 4))
        if name in STRIDE:
            entry['stride'] = STRIDE[name]
        if name == 'Attack':
            entry['release_hand_r'] = fk[36, rig.index['hand_r'], :3, 3].round(4).tolist()
        if name == 'Idle':
            aim = float(fk[:, rig.index['spine_03'], 1, 3].mean())
            entry['mean_head'] = fk[:, rig.index['head'], :3, 3].mean(0).round(4).tolist()
        clips[name.lower()] = entry
        print(entry)
    return dict(asset=path.name, mob='ashen_gargoyle', display_name='Ashen Gargoyle',
                skeleton='Armature/Skeleton3D', bone_count=len(rig.names), bone_names=rig.names,
                forward=[0, 0, -1], up=[0, 1, 0], unit='metres',
                rest_bounds_min=low.tolist(), rest_bounds_max=high.tolist(), height=float(high[1]-low[1]),
                wingspan=float(high[0]-low[0]), mesh_vertices=len(pos),
                mesh_triangles=sum(doc['accessors'][p['indices']]['count']//3 for p in prims),
                materials=[m['name'] for m in doc['materials']], embedded_images=len(doc['images']),
                texture_sets='Shared ash albedo, tangent normal, roughness and incandescent fracture mask',
                clips=clips, aim_height=round(aim, 4), head_zone=dict(bone='head', radius=.16, half_height=.105),
                authoring_fps=FPS, source='assets/characters/devils/ironwood_gargoyle.glb', source_sha256=SHA256,
                license='CC BY-NC-SA 4.0 (LICENSE.md section 3); upstream Quaternius Universal Base Characters CC0, see assets/characters/LICENSE.txt',
                surface_notes=['Reused body, claws, horn crown, skin weights and basalt texture inputs.',
                               'Refitted wing rig, new swept scalloped sails, hooked spars, ember eyes, fly ash and hot fissures.',
                               'All flight, upward cast, stagger and collapse motion authored for this rig.'])


def main():
    if hashlib.sha256(SOURCE.read_bytes()).hexdigest() != SHA256:
        raise ValueError('Gargoyle input changed; check mesh and skin layout before refitting')
    doc, data = read_glb(SOURCE)
    rig = Rig(doc, data)
    blob = Blob()
    rig.refit(blob)
    paint(doc, data, blob)
    # Keep the original mesh accessor table available while stripping out
    # the folded wings; the output blob owns all subsequent indices.
    skin = mesh(doc, data, rig, blob)
    doc['animations'] = [keyframes(rig, name, blob, skin) for name in FRAMES]
    doc['asset']['generator'] = 'Blood Champions / prepare_ashen_gargoyle.py'
    OUT.parent.mkdir(exist_ok=True)
    write_glb(OUT, doc, blob.data)
    meta = measure(OUT)
    OUT.with_suffix('.json').write_text(json.dumps(meta, indent=2)+'\n', encoding='utf-8')
    print(OUT.name, OUT.stat().st_size, meta['mesh_triangles'], meta['height'], meta['aim_height'])


if __name__ == '__main__':
    main()
