"""Bake the Ranger strike recipes into the shipped GLB (NumPy + SciPy).

    python tools/prepare_strike_choreography.py [--output path/to/preview.glb]

Reads the shipped GLB and its adjacent JSON, never an intermediate/source rig.
With --output, writes the complete file and measurements beside the preview.
Model space: +Z forward, +Y up, -X anatomical right. Times are in seconds.
"""
import argparse
from importlib import import_module
import json
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation as Rot, Slerp

from glb_animation_merge import read_glb, write_glb
from prepare_staff_spells import (FPS, MODEL, Y, Z, Pose, curve, export, frame,
                                 limb, replace, strip_library, unit, values)
from prepare_wide_sweep import HEAVY_CLIPS, SECTION as HEAVY_SECTION, close_fingers

SECTION = 'ironwood_strike_choreography_section'
RECORD = 'strike_choreography_authoring'
MODULES = ('strike_light_keys', 'strike_heavy_keys', 'strike_ranged_keys', 'strike_starter_keys')
RADIUS = {'slim': .019, 'steel': .028, 'hide': .032, 'branch': .036}


def registry():
    clips = {}
    for module in MODULES:
        recipes = import_module(module).CLIPS
        if not recipes or clips.keys() & recipes.keys():
            raise ValueError(f'{module}: missing or overlapping strike recipes')
        clips.update((name, (module, spec)) for name, spec in recipes.items())
    return clips


def boundary(doc, binary):
    return [len(doc['accessors']), len(doc['bufferViews']), len(binary)]


def heavy_end(prefix):
    names = [a['name'] for a in prefix]
    heavy = [n for n in HEAVY_CLIPS if n in names]
    if not heavy or names[-len(heavy):] != heavy:
        raise ValueError('Expected the marked heavy section directly before the strikes')
    return prefix[-len(heavy)].get('extras', {}).get(HEAVY_SECTION, {}).get('end')


def pop_strike_section(doc, binary, meta):
    """Peel only our marked tail. No recipes needed by an older independent bake."""
    actions = doc['animations']
    sections = [i for i, a in enumerate(actions) if SECTION in a.get('extras', {})]
    if not sections and RECORD not in meta:
        return ()
    if len(sections) != 1 or RECORD not in meta:
        raise ValueError('Missing or duplicate strike boundary/metadata; refusing to truncate')
    i, = sections
    layout = actions[i]['extras'][SECTION]
    names = tuple(layout['names'])
    if (not names or len(names) != len(set(names)) or tuple(a['name'] for a in actions[i:]) != names
            or list(names) != list(meta[RECORD]['clips']) or any(n not in meta['animations'] for n in names)
            or layout['start'] != heavy_end(actions[:i]) or layout['end'] != boundary(doc, binary)):
        raise ValueError('Strike tail does not match the heavy boundary, metadata or action order')
    ac, bv, offset = layout['start']
    if any(not isinstance(v, int) or not 0 < v < end for v, end in zip(layout['start'], layout['end'])):
        raise ValueError('Invalid strike section start')
    inputs = {s[k] for a in actions[i:] for s in a['samplers'] for k in ('input', 'output')}
    geometry = {s['inverseBindMatrices'] for s in doc['skins'] if 'inverseBindMatrices' in s}
    for mesh in doc['meshes']:
        for primitive in mesh['primitives']:
            geometry.update(primitive['attributes'].values())
            if 'indices' in primitive:
                geometry.add(primitive['indices'])
            for target in primitive.get('targets', ()):
                geometry.update(target.values())
    if (inputs != set(range(ac, len(doc['accessors']))) or inputs & geometry
            or any(a.get('bufferView', -1) >= bv for a in doc['accessors'][:ac])
            or any(im.get('bufferView', -1) >= bv for im in doc.get('images', ()))
            or any(v.get('byteOffset', 0)+v['byteLength'] > offset for v in doc['bufferViews'][:bv])):
        raise ValueError('Strike section overlaps another payload')
    strip_library(doc, binary, names, SECTION)
    for name in names:
        del meta['animations'][name]
    del meta[RECORD]
    return names


def table(name, rows, columns, duration):
    rows = np.asarray(rows, dtype=float)
    if (rows.ndim != 2 or rows.shape[1] != columns+1 or len(rows) < 2
            or not np.isfinite(rows).all() or np.any(np.diff(rows[:, 0]) <= 0)
            or abs(rows[0, 0]) > 1e-8 or abs(rows[-1, 0]-duration) > 1e-8):
        raise ValueError(f'{name}: expected finite ordered (seconds + {columns} values) keys spanning 0..{duration}')
    rows = rows.copy()
    rows[0, 0], rows[-1, 0] = 0., duration
    return curve(rows)


def chain(side, *bones):
    return tuple(f'{b}_{side}' for b in bones)


def point(p, bone, local):
    origin, rotation = p.world(bone)
    return origin + rotation.apply(local)


def source_arms(doc, binary, source, rest, phase):
    """Absolute *parent-local* arm rotations on this very rig. No source torso,
    displacement or scale. Unkeyed finger joints take the glTF node default.
    Copy out of the bytearray before export (which grows that same buffer).
    """
    action = next((a for a in doc['animations'] if a['name'] == source), None)
    if action is None:
        raise ValueError(f'Missing arm source: {source}')
    names = {n for n in rest.r if n.startswith(('clavicle_', 'upperarm_', 'lowerarm_', 'hand_',
                                               'index_', 'middle_', 'ring_', 'pinky_', 'thumb_'))}
    sampled = {n: [rest.bind[n]]*len(phase) for n in names}
    duration = max(doc['accessors'][s['input']]['max'][0] for s in action['samplers'])
    for channel in action['channels']:
        target = channel['target']
        bone = doc['nodes'][target['node']]['name']
        if bone not in names or target['path'] != 'rotation':
            continue
        s = action['samplers'][channel['sampler']]
        ts = values(doc, binary, s['input']).ravel().astype(float)
        quats = values(doc, binary, s['output']).astype(float)
        mode = s.get('interpolation', 'LINEAR')
        if (len(quats) != len(ts) or not len(ts) or not np.isfinite(ts).all() or np.any(np.diff(ts) <= 0)
                or not np.isfinite(quats).all() or mode not in ('STEP', 'LINEAR')):
            raise ValueError(f'{source}/{bone}: invalid or unsupported {mode} quaternion sampler')
        q = Rot.from_quat(quats)
        t = np.clip(phase*duration, ts[0], ts[-1])
        sampled[bone] = (q[np.searchsorted(ts, t, side='right')-1] if mode == 'STEP' or len(ts) == 1
                         else Slerp(ts, q)(t))
    return sampled


def mesh_values(doc, binary, index):
    a = doc['accessors'][index]
    v = doc['bufferViews'][a['bufferView']]
    width = {'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[a['type']]
    dtype = np.dtype({5121: 'u1', 5123: '<u2', 5126: '<f4'}[a['componentType']])
    return np.ndarray((a['count'], width), dtype, buffer=binary,
                      offset=v.get('byteOffset', 0)+a.get('byteOffset', 0),
                      strides=(v.get('byteStride', width*dtype.itemsize), dtype.itemsize)).copy()


class BootSkin:
    """Measure the actual two skinned shoes. Inverse-bind positions and weights
    come from the same mesh the player wears, including ball and toe weights.
    """
    def __init__(self, doc, binary):
        node = next((n for n in doc['nodes'] if n['name'] == 'Male_Ranger_Feet_Boots'), None)
        if node is None:
            raise ValueError('Missing Male_Ranger_Feet_Boots skin')
        skin = doc['skins'][node['skin']]
        names = [doc['nodes'][i]['name'] for i in skin['joints']]
        inv = mesh_values(doc, binary, skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1)
        attrs = [p['attributes'] for p in doc['meshes'][node['mesh']]['primitives']]
        def data(k):
            return np.concatenate([mesh_values(doc, binary, a[k]) for a in attrs])
        pos, ids, w = data('POSITION'), data('JOINTS_0'), data('WEIGHTS_0')
        local = np.einsum('vsij,vj->vsi', inv[ids], np.column_stack((pos, np.ones(len(pos))))) * w[:,:,None]
        self.weights = {}
        for side in 'lr':
            mask = np.array([n.endswith('_'+side) for n in names])[ids[np.arange(len(ids)), w.argmax(axis=1)]]
            terms = []
            for i, bone in enumerate(names):
                v, slot = np.nonzero((ids[mask] == i) & (w[mask] > 0))
                if len(v):
                    terms.append((bone, v, local[mask][v,slot]))
            self.weights[side] = int(mask.sum()), terms

    def vertices(self, pose, side):
        count, terms = self.weights[side]
        xyz = np.zeros((count, 3))
        for bone, v, local in terms:
            origin, rot = pose.world(bone)
            xyz[v] += local[:,:3] @ rot.as_matrix().T + local[:,3:] * origin
        return xyz


class Foot:
    def __init__(self, rest, boots, side):
        self.chain = chain(side, 'thigh', 'calf', 'foot')
        (hip, _), (knee, _), (ankle, self.rot) = [rest.world(b) for b in self.chain]
        self.reach = np.linalg.norm(knee-hip)+np.linalg.norm(ankle-knee)
        d = unit(ankle-hip)
        self.pole = unit(knee-hip-d*((knee-hip)@d))
        self.ankle = ankle
        xyz = boots.vertices(rest, side)
        self.surface = xyz-ankle
        self.height = xyz[:,1].min()
        # Distinct tread vertices near floor in the base pose. Track the same
        # vertices as they step/pivot; the identity of the lowest one can change.
        self.tread = np.flatnonzero(xyz[:,1] < self.height+.015)
        # Roll about the shoe's lateral axis and heel/toe, not the ankle.
        forward = rest.world('ball_'+side)[0]-ankle
        self.forward = unit(forward-Y*forward[1])
        self.lateral = np.cross(Y, self.forward)
        tread = self.surface[xyz[:,1] < self.height+.035]
        self.center = (tread.min(0)+tread.max(0))*.5
        axial = (tread-self.center)@self.forward
        self.heel, self.toe = axial.min(), axial.max()

    def target(self, key):
        dx, lift, dz, yaw, pitch = key
        if lift < -1e-6:
            raise ValueError(f'{self.chain[-1]}: negative sole clearance {lift:.4f} m')
        turn = Rot.from_rotvec(Y*np.deg2rad(yaw))
        rock = Rot.from_rotvec(self.lateral*np.deg2rad(pitch))
        r = turn*rock
        pivot = self.center+self.forward*(self.toe if pitch >= 0 else self.heel)
        shift = self.center + turn.apply(pivot-self.center-rock.apply(pivot))
        ankle = self.ankle+shift+[dx, 0, dz]
        ankle[1] = lift-(self.surface@r.as_matrix()[1]).min()
        return ankle, r*self.rot, turn.apply(self.pole)


def body_pose(rest, key):
    x,y,z,hip,chest,pitch,bank,head = key
    p = rest.clone()
    p.t['pelvis'] = rest.t['pelvis'] + rest.world(rest.parent['pelvis'])[1].inv().apply([x,y,z])
    p.spin('pelvis', hip, .2*pitch, .2*bank)
    for b, w in (('spine_01', .25), ('spine_02', .33), ('spine_03', .42)):
        p.spin(b, (chest-hip)*w, .8*pitch*w, .8*bank*w)
    for b, w in (('neck_01', .45), ('Head', .55)):
        p.spin(b, (head-chest)*w, -.65*pitch*w, -.7*bank*w)
    return p


def plant(p, rest, feet, targets):
    # A loaded, near-straight resting knee may need a few mm of common pelvis
    # seating after grounding the mesh. Don't shorten the step or stretch it.
    lower = 0.
    for side, foot in feet.items():
        delta = p.world(foot.chain[0])[0]-targets[side][0]
        vertical = (foot.reach-.0005)**2 - delta[0]**2-delta[2]**2
        if vertical <= 0:
            raise ValueError(f'{foot.chain[0]}: step exceeds leg span horizontally')
        needed = delta[1]-np.sqrt(vertical)
        if needed > .035:
            raise ValueError(f'{foot.chain[0]}: stance would require {needed:.3f} m of extra pelvis drop')
        lower = max(lower, needed)
    p.t['pelvis'] = p.t['pelvis']-p.world(p.parent['pelvis'])[1].inv().apply(Y*lower)
    for side, foot in feet.items():
        ankle, rot, pole = targets[side]
        miss = limb(p, rest, foot.chain, ankle, pole, rot, extension_margin=.0004)
        if miss > .008:
            raise ValueError(f'{foot.chain[-1]}: unreachable ankle ({miss:.4f} m)')
    return lower


class Arms:
    def __init__(self, doc, rest, meta, spec):
        size = spec.get('grip', 'steel')
        self.depth = float(spec.get('depth', 0.))
        if not np.isfinite(self.depth):
            raise ValueError('Nonfinite grip depth')
        self.socket = {'r': Rot.from_quat(meta['sword_grip']['rotation'])}
        mirror = np.diag([-1., 1., 1.])
        self.socket['l'] = Rot.from_matrix(mirror @ self.socket['r'].as_matrix() @ mirror)
        self.palms = {s: np.asarray(meta['palms'][n]) for s,n in [('l','left'), ('r','right')]}
        if size == 'staff':
            self.grip = {'r': np.asarray(meta['sword_grip']['position']), 'l': self.palms['l']}
        else:
            self.grip = {s: np.array([sign*(.029+RADIUS[size]), .097, .014]) for s,sign in [('l',1),('r',-1)]}
            if 'arms' in spec:
                close_fingers(rest, doc, size, sides='rl' if self.depth else 'r')
        # Virtual distal link terminates at the palm rather than the wrist.
        # This allows the unarmed hand to follow the forearm naturally, with
        # its base wrist articulation intact, without pulling the elbow around.
        self.free_rest = rest.clone()
        self.free_rest.t['hand_l'] = rest.t['hand_l']+rest.r['hand_l'].apply(self.palms['l'])
        self.rolls = {}
        self.bends = {}

    def solve(self, p, rest, chest, h, free):
        turn = Rot.from_rotvec(Y*np.deg2rad(chest))
        targets = {}
        if h is not None:
            yaw, elev, roll = h[:3]
            mount = turn * Rot.from_euler('YXZ', [yaw, -elev, roll], degrees=True)
            axis = mount.apply(Z)
            shoulders = (p.world('upperarm_l')[0]+p.world('upperarm_r')[0])*.5
            center = shoulders+turn.apply(h[3:])
            for side in ('rl' if self.depth else 'r'):
                sign = -1 if side == 'r' else 1
                station = center-sign*self.depth*.5*axis
                # Bank around the continuous keyed shaft frame. The off hand
                # closes from the other side of the hilt, as in the heavy carry.
                hand = mount * Rot.from_rotvec(Z*np.deg2rad(-70 if side == 'l' else 0)) * frame(Z,Y) * frame(self.socket[side].apply(-Z),Y).inv()
                wrist = station-hand.apply(self.grip[side])
                self.arm(p, rest, side, wrist, turn, hand)
                targets[side] = station, self.grip[side]
        if free is not None:
            palm = p.world('upperarm_l')[0]+turn.apply(free)
            self.arm(p, self.free_rest, 'l', palm, turn, None)
            targets['l'] = palm, self.palms['l']
        return targets

    def arm(self, p, rest, side, target, turn, hand):
        bones = chain(side, 'upperarm', 'lowerarm', 'hand')
        shoulder = p.world(bones[0])[0]
        reach = sum(np.linalg.norm(rest.t[b]) for b in bones[1:])
        # Protract/elevate the clavicle toward a long reach, with a bounded
        # swing around its real joint. Neither link length is ever modified.
        clav, q = p.world('clavicle_'+side)
        axis = np.cross(unit(shoulder-clav), unit(target-clav))
        angle = np.clip((np.linalg.norm(target-shoulder)/reach-.85)*2.8, 0., .40)
        if np.linalg.norm(axis) > 1e-5 and angle > 0:
            p.orient('clavicle_'+side, Rot.from_rotvec(unit(axis)*angle)*q)
        # Carry the elbow plane through a side-on reach. Projecting the fixed
        # pole independently on both sides of a singularity flips it by 180°.
        direction = turn.inv().apply(unit(target-p.world(bones[0])[0]))
        hint = np.array([-.86 if side == 'r' else .86, -.60, -.14])
        pole = hint-direction*(hint@direction)
        previous = self.bends.get(side)
        if previous is not None:
            old_dir, old_pole = previous
            swing = np.r_[np.cross(old_dir, direction), 1+old_dir@direction]
            if np.linalg.norm(swing) < 1e-5:
                raise ValueError(f'{bones[0]}: reach direction reversed within one frame')
            prior = Rot.from_quat(swing).apply(old_pole)
            angle = np.arctan2(direction@np.cross(prior, pole), prior@pole)
            pole = Rot.from_rotvec(direction*np.clip(angle, -.48, .48)).apply(prior)
        elif np.linalg.norm(pole) < .02:
            pole = -Z+direction*direction[2]
        self.bends[side] = direction, unit(pole)
        pole = turn.apply(pole)
        miss = limb(p, rest, bones, target, pole, hand, self.rolls, extension_margin=.001)
        if miss > .012:
            raise ValueError(f'{bones[-1]}: outside reach by {miss:.4f} m, target {np.round(target, 3)}')


def bake(doc, binary, meta, boots, name, module, spec):
    seconds = float(spec['duration'])
    cues = np.asarray(spec['cues'], dtype=float)
    if (not np.isfinite(seconds) or seconds <= 0 or cues.ndim != 1 or not len(cues)
            or not np.isfinite(cues).all() or np.any(np.diff(cues) <= 0) or np.any((cues < 0) | (cues > seconds))):
        raise ValueError('Invalid duration or cue clock')
    if ('source_time' in spec and 'source' not in spec or 'arms' in spec and 'source' in spec
            or spec.get('depth', 0) and 'arms' in spec and 'free' in spec):
        raise ValueError('Incompatible source/arm/free-hand tracks')
    body = table('body', spec['body'], 8, seconds)
    steps = {s: table('foot_'+s, spec['feet'][s], 5, seconds) for s in 'lr'}
    hands = table('arms', spec['arms'], 6, seconds) if 'arms' in spec else None
    free = table('free', spec['free'], 3, seconds) if 'free' in spec else None
    times = np.unique(np.r_[np.arange(np.ceil(seconds*FPS))/FPS, cues, seconds])
    # Distinct decimal author times can be the same float32 glTF key.
    times = times[np.unique(times.astype('<f4'), return_index=True)[1]]
    if not any(a['name'] == spec['base'] for a in doc['animations']):
        raise ValueError(f"Missing base pose: {spec['base']}")
    rest = Pose(doc, binary, spec['base'])
    for node in doc['nodes']:
        bone = node['name']
        if bone != 'pelvis':  # FK must use exactly the translations the exporter leaves in place.
            rest.t[bone] = np.asarray(node.get('translation', [0.,0.,0.]))
    rest.r['root'] = rest.bind['root']
    arms = Arms(doc, rest, meta, spec)
    source = {}
    if 'source' in spec:
        phase = times/seconds
        if 'source_time' in spec:
            phase = table('source_time', spec['source_time'], 1, seconds)(times).ravel()
            if np.any((phase < -1e-8) | (phase > 1+1e-8)):
                raise ValueError('source_time phase must be in [0,1]')
        source = source_arms(doc, binary, spec['source'], rest, phase)
    feet = {s: Foot(rest, boots, s) for s in 'lr'}
    joints = [doc['nodes'][j]['name'] for j in doc['skins'][0]['joints']]
    poses, hips, contacts = [], [], []
    worst = {}
    def peak(metric, value, bone, t):
        if not np.isfinite(value):
            raise ValueError(f'{metric}: nonfinite {bone} at {t:.4f}s')
        if metric not in worst or value > worst[metric]['value']:
            worst[metric] = {'value': float(value), 'bone': bone, 'seconds': float(t)}
    for i,t in enumerate(times):
        try:
            b = body(t)
            p = body_pose(rest, b)
            keys = {s: steps[s](t) for s in feet}
            targets = {s: foot.target(keys[s]) for s,foot in feet.items()}
            lower = plant(p, rest, feet, targets)
            peak('extra_pelvis_seating_m', lower, 'pelvis', t)
            for bone, track in source.items():
                p.r[bone] = track[i]
            grips = arms.solve(p, rest, b[4], hands(t) if hands else None, free(t) if free else None)
            for s,(station, offset) in grips.items():
                err = np.linalg.norm(point(p, 'hand_'+s, offset)-station)
                peak('palm_target_error_m', err, 'hand_'+s, t)
            if hands and arms.depth:
                primary = point(p, 'hand_r', arms.grip['r'])
                support = point(p, 'hand_l', arms.grip['l'])
                axis = (p.world('hand_r')[1]*arms.socket['r']).apply(-Z)
                gap = np.linalg.norm(support-(primary-arms.depth*axis))
                peak('rear_grip_error_m', gap, 'hand_l', t)
                if gap > .014:
                    raise ValueError(f'hand_l: {gap:.4f} m from posed rear station')
            soles = {}
            for s in feet:
                xyz = boots.vertices(p,s)
                soles[s] = float(xyz[:,1].min())
                err = abs(soles[s]-keys[s][1])
                peak('sole_height_error_m', err, 'foot_'+s, t)
                peak('ankle_target_error_m', np.linalg.norm(p.world('foot_'+s)[0]-targets[s][0]), 'foot_'+s,t)
                foot = feet[s]
                ankle, rot, _ = targets[s]
                expected = ankle+(rot*foot.rot.inv()).apply(foot.surface[foot.tread])
                error = np.linalg.norm((xyz[foot.tread]-expected)[:,(0,2)], axis=1).max()
                peak('tread_planar_error_m', error, 'foot_'+s, t)
                if error > .012:
                    raise ValueError(f'foot_{s}: skinned tread misses planted/stepping track by {error:.4f} m')
                if err > .009:
                    raise ValueError(f'foot_{s}: sole at {soles[s]:.4f} m; requested {keys[s][1]:.4f} m')
            if any(np.float32(t) == cues.astype('f4')):
                def vector(v):
                    return np.asarray(v).round(6).tolist()
                contacts.append({'seconds': float(np.float32(t)), 'sole_y_m': soles,
                                 'pelvis_m': vector(p.world('pelvis')[0]),
                                 'ankles_m': {s: vector(p.world('foot_'+s)[0]) for s in feet},
                                 'palms_m': {s: vector(point(p, 'hand_'+s, arms.palms[s])) for s in feet},
                                 'right_grip_m': vector(point(p, 'hand_r', arms.grip['r'])),
                                 'socket_axis': vector((p.world('hand_r')[1]*arms.socket['r']).apply(-Z))})
                if source:
                    contacts[-1]['source_phase'] = float(phase[i])
            q = np.array([p.r[j].as_quat() for j in joints])
            if not np.isfinite(q).all() or not np.isfinite(p.t['pelvis']).all():
                raise ValueError('Nonfinite pose')
            if poses:
                angle = np.rad2deg(2*np.arccos(np.clip(np.abs(np.sum(last*q, axis=1)), 0, 1)))
                j = int(angle.argmax())
                peak('local_frame_step_deg', angle[j], joints[j], t)
                if angle[j] > 65.:
                    raise ValueError(f'{joints[j]}: {angle[j]:.1f} degree jump from {times[i-1]:.4f}s')
            last = q
            poses.append(p.r)
            hips.append(p.t['pelvis'])
        except ValueError as exc:
            raise ValueError(f'{name} @ {t:.5f}s: {exc}') from exc
    export(doc, binary, name, times, poses, hips)
    record = {'id': spec['id'], 'keys': f'tools/{module}.py', 'base': spec['base'],
              'duration': float(np.float32(times[-1])), 'fps': FPS, 'frames': len(times),
              'cue_seconds': cues.tolist(), 'cue_samples': contacts, 'measurements': worst}
    if hands or 'grip' in spec:
        record['grip'] = spec.get('grip', 'steel')
        record['depth_m'] = arms.depth
    if source:
        record['arm_source'] = spec['source']
        if 'source_time' in spec:
            record['source_time'] = np.asarray(spec['source_time']).tolist()
    print(f'{name}: {len(times)} keys, {len(contacts)} cues; peaks: {worst}')
    return record


def append_strike_section(doc, binary, meta, names=None):
    catalog = registry()
    names = tuple(catalog if names is None else names)
    if not names or names != tuple(n for n in catalog if n in names):
        raise ValueError(f'Unknown, missing or unordered strike recipes: {names}')
    start = boundary(doc, binary)
    existing = {a['name'] for a in doc['animations']}
    if (len(existing) != len(doc['animations']) or catalog.keys() & (existing | meta['animations'].keys())
            or RECORD in meta or heavy_end(doc['animations']) != start):
        raise ValueError('Strike name collision or incomplete heavy boundary; refusing to append')
    for name in names:
        spec = catalog[name][1]
        for key in ('base','source'):
            if key in spec and spec[key] not in existing:
                raise ValueError(f'{name}: missing independent {key} clip {spec[key]}')
    boots = BootSkin(doc, binary)
    first = len(doc['animations'])
    records = {}
    for name in names:
        try:
            records[name] = bake(doc, binary, meta, boots, name, *catalog[name])
        except (KeyError, ValueError) as exc:
            raise ValueError(f'{name}: {exc}') from exc
        meta['animations'][name] = records[name]['duration']
    doc['animations'][first].setdefault('extras', {})[SECTION] = {'start': start, 'end': boundary(doc,binary), 'names': list(names)}
    meta[RECORD] = {'source': 'tools/prepare_strike_choreography.py', 'fps': FPS, 'clips': records}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=MODEL, metavar='PREVIEW.glb')
    output = parser.parse_args().output.resolve()
    if output.suffix.lower() != '.glb':
        parser.error('--output must name a GLB (metadata uses its adjacent .json)')
    doc, binary = read_glb(MODEL)
    meta = json.loads(MODEL.with_suffix('.json').read_text(encoding='utf-8'))
    pop_strike_section(doc, binary, meta)
    append_strike_section(doc, binary, meta)
    text = json.dumps(meta, indent=2, allow_nan=False)+'\n'
    output.parent.mkdir(parents=True, exist_ok=True)
    replace(output, lambda tmp: write_glb(tmp, doc, binary))
    replace(output.with_suffix('.json'), lambda tmp: tmp.write_text(text, encoding='utf-8'))
    print('Export:', output, f'({len(doc["animations"])} clips)')


if __name__ == '__main__':
    main()
