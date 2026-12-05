"""Bake the original invocations into the shipped, Y-up Ranger, in place.

python tools/prepare_staff_spells.py   (requires numpy and scipy; no downloads)
Default: keep the entire shipped library and add/refresh the five invocations.
--rebuild-original-four also rekeys the older Cinder/Ray/Bloom/Ember section.
Both sections are appended in the shipped skin's frames, without a rig re-export.
"""
import argparse
import json
import os
from pathlib import Path
from tempfile import NamedTemporaryFile

import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation as Rot

from glb_animation_merge import clip_durations, read_glb, write_glb
from staff_spell_clearance import StaffClearance
from staff_spell_poses import INVOCATIONS, SPELLS

MODEL = Path(__file__).resolve().parents[1] / 'assets/characters/ironwood_ranger.glb'
FPS = 60
X, Y, Z = np.eye(3)


def unit(v):
    length = np.linalg.norm(v)
    if length < 1e-6:
        raise ValueError('Degenerate bend plane or grip')
    return v / length


def frame(axis, hint):
    """Frame from a long axis and a direction defining roll about that axis."""
    a = unit(axis)
    c = unit(np.cross(a, hint))
    return Rot.from_matrix(np.column_stack((a, np.cross(c, a), c)))


def values(doc, binary, index):
    a = doc['accessors'][index]
    v = doc['bufferViews'][a['bufferView']]
    width = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4}[a['type']]
    assert a['componentType'] == 5126 and v.get('byteStride', 4*width) == 4*width
    start = v.get('byteOffset', 0) + a.get('byteOffset', 0)
    return np.frombuffer(binary, '<f4', width*a['count'], start).reshape(-1, width)


class Pose:
    def __init__(self, doc, binary, clip):
        nodes = doc['nodes']
        self.parent = {nodes[i]['name']: n['name'] for n in nodes for i in n.get('children', ())}
        self.t = {n['name']: np.array(n.get('translation', (0., 0., 0.))) for n in nodes}
        self.r = {n['name']: Rot.from_quat(n.get('rotation', (0, 0, 0, 1))) for n in nodes}
        self.bind = self.r.copy()
        action = next(a for a in doc['animations'] if a['name'] == clip)
        for ch in action['channels']:
            name = nodes[ch['target']['node']]['name']
            path = ch['target']['path']
            v = values(doc, binary, action['samplers'][ch['sampler']]['output'])[0]
            if path == 'rotation':
                self.r[name] = Rot.from_quat(v)
            elif path == 'translation':
                self.t[name] = np.array(v, float)
            elif path == 'scale' and not np.allclose(v, 1., atol=1e-4):
                raise ValueError(f'{name} is no longer an unscaled joint')

    def clone(self):
        other = object.__new__(Pose)
        other.parent, other.bind = self.parent, self.bind
        other.r, other.t = self.r.copy(), self.t.copy()
        return other

    def world(self, bone):
        if bone not in self.parent:
            return self.t[bone], self.r[bone]
        p, q = self.world(self.parent[bone])
        return p + q.apply(self.t[bone]), q * self.r[bone]

    def orient(self, bone, world):
        self.r[bone] = self.world(self.parent[bone])[1].inv() * world

    def spin(self, bone, yaw=0., pitch=0., roll=0.):
        self.orient(bone, Rot.from_euler('yxz', [yaw, pitch, roll], degrees=True) * self.world(bone)[1])


def limb(pose, rest, chain, end, pole, end_rotation, rolls=None, grip_frame=None, *, extension_margin=.003):
    """Two-link solve preserving the authored hinge frames, not just endpoint aim."""
    a, b, c = chain
    old_a, old_b, old_c = (rest.world(j) for j in chain)
    u, v = old_b[0]-old_a[0], old_c[0]-old_b[0]
    root = pose.world(a)[0]
    d = unit(end-root)
    length1, length2 = np.linalg.norm(u), np.linalg.norm(v)
    length = np.clip(np.linalg.norm(end-root), abs(length1-length2)+.001, length1+length2-extension_margin)
    along = (length1**2 - length2**2 + length**2) / (2*length)
    elbow = root + along*d + np.sqrt(max(0., length1**2 - along**2))*unit(pole-d*np.dot(d, pole))
    endpoint = root + length*d
    # Keep the humerus and forearm in the same signed hinge plane as the
    # clothed carry. A shortest-arc aim alone rolls the elbow inside out.
    normal = np.cross(elbow-root, endpoint-elbow)
    original_normal = np.cross(u, v)
    pose.orient(a, frame(elbow-root, normal) * frame(u, original_normal).inv() * old_a[1])
    forearm = frame(endpoint-elbow, normal) * frame(v, original_normal).inv() * old_b[1]
    if grip_frame is not None:
        # Preserve the cuff-clearing axial roll, swinging the forearm only as
        # far as the solved wrist/elbow triangle requires.
        source = unit(grip_frame.apply(rest.t[c]))
        dest = unit(endpoint-elbow)
        forearm = Rot.from_quat(np.r_[np.cross(source, dest), 1+source@dest]) * grip_frame
    elif c.startswith('hand') and end_rotation is not None:
        # Share pronation along the forearm instead of twisting it all at the
        # wrist. Extract only the twist about its length, never alter the elbow.
        delta = end_rotation * (forearm * rest.r[c]).inv()
        q = delta.as_quat(canonical=True)
        axis = unit(endpoint-elbow)
        twist = 2*np.arctan2(q[:3] @ axis, q[3])
        previous = rolls.get(c, twist)
        twist += 2*np.pi * round((previous-twist)/(2*np.pi))
        rolls[c] = twist
        forearm = Rot.from_rotvec(axis * np.clip(twist, -1.10, 1.10)) * forearm
    pose.orient(b, forearm)
    pose.orient(c, forearm * rest.r[c] if end_rotation is None else end_rotation)
    return np.linalg.norm(endpoint-end)


def curve(rows):
    table = np.array(rows)
    return PchipInterpolator(table[:, 0], table[:, 1:], extrapolate=False)


def grasp(shaft, palm, offset, socket, knuckles, shoulder, pole, lengths, previous, cuffs):
    # A fixed, cuff-clearing wrist shape and the hand socket define a bent
    # forearm. Rotating this assembly about the shaft sweeps the elbow through
    # a circle. Intersect that circle with the upper-arm reach sphere; pick
    # the comfortable, temporally continuous branch (no elbow-plane flips).
    base = frame(shaft, knuckles) * frame(socket.apply(-Z), Y).inv()
    arm, fore = lengths
    lever = base.apply(offset + cuffs.inv().apply(fore*Y))
    axial = (lever @ shaft)[:,None]*shaft
    radial = lever-axial
    tangent = np.cross(shaft, radial)
    center = palm-shoulder-axial
    dot = lambda a,b: np.sum(a*b, axis=1)
    x, y = dot(center,radial), dot(center,tangent)
    phase = np.arctan2(y,x)
    target = (dot(center,center)+dot(radial,radial)-arm**2)/(2*np.maximum(1e-8,np.hypot(x,y)))
    half = np.arccos(np.clip(target,-1,1))
    angle = np.r_[phase-half,phase+half]
    hands = Rot.from_rotvec(angle[:,None]*shaft)*base
    forearms = hands*Rot.concatenate([cuffs,cuffs]).inv()
    wrists = palm-hands.apply(offset)
    elbows = wrists-forearms.apply(fore*Y)
    reach = np.linalg.norm(elbows-shoulder,axis=1)
    preferred = shoulder+arm*unit(pole)
    cost = 80.*np.abs(reach-arm) + np.linalg.norm(elbows-preferred,axis=1)
    cost += 1.2*np.maximum(0., elbows[:,1]-shoulder[1]-.05)
    if previous is not None:
        old_hand, old_fore = previous
        cost += .35*(old_hand.inv()*hands).magnitude() + .22*(old_fore.inv()*forearms).magnitude()
    best = np.argmin(cost)
    return hands[best], elbows[best]-shoulder, forearms[best]


class InvocationArms:
    """Outboard staff arc, with the other hand free to write a separate sign.

    Only the *static* relationship of the fingers, bracer and cylinder comes
    from Bloom's carry. Neither elbow motion nor shaft aim is sampled from it.
    """
    def __init__(self, calibration, rest, meta, sign):
        self.offset = np.array(meta['sword_grip']['position'])
        wrist, hand = calibration.world('hand_r')
        elbow, fore = calibration.world('lowerarm_r')
        axis = (hand * Rot.from_quat(meta['sword_grip']['rotation'])).apply(-Z)
        source = frame(axis, wrist + hand.apply(self.offset) - elbow)
        self.grip = source.inv()*hand
        self.cuff = source.inv()*fore
        self.arm_length = np.linalg.norm(rest.t['lowerarm_r'])
        self.left_palm = np.array(meta['palms']['left'])
        palm_normal = np.cross(rest.t['index_01_l']-rest.t['pinky_01_l'], Y)
        local_palm = frame(Y, palm_normal).inv()
        self.ready = frame(.20*X-.48*Y+.85*Z, -X-.2*Y)*local_palm
        finish = frame(np.asarray(sign[0]), np.asarray(sign[1]))*local_palm
        self.sign_turn = (self.ready.inv()*finish).as_rotvec()
        self.extension = []
        for finger, amount in zip(('thumb','index','middle','ring','pinky'), sign[2]):
            for j in rest.r:
                if not j.startswith(finger+'_') or not j.endswith('_l'):
                    continue
                full = rest.bind[j]
                if '_01_' in j:
                    spread = {'thumb': -11, 'index': -8, 'middle': -3, 'ring': 3, 'pinky': 9}
                    full = full * Rot.from_rotvec(X*np.deg2rad(spread[finger]))
                self.extension.append((j, amount*(rest.r[j].inv()*full).as_rotvec()))

    def solve(self, p, rest, side, h, rolls):
        swing, spread, rake = np.radians(h[:3])
        sign = h[6]
        chain = [b+'_'+side for b in ('upperarm','lowerarm','hand')]
        if side == 'r':
            # The shoulder carries the arc; the wrist is not a swivel joint.
            p.spin('clavicle_r', -3*np.sin(swing), 0., -8*max(0., np.sin(swing)))
            root = p.world(chain[0])[0]
            upper = -np.sin(spread)*X + np.cos(spread)*(-np.cos(swing)*Y + np.sin(swing)*Z)
            elbow = root + self.arm_length*upper
            axis = np.cos(rake)*Y + np.sin(rake)*Z
            # Keep the elbow on the inboard side even with the pole level;
            # shaft and bracer stay in the calibrated grasp throughout the arc.
            carrier = frame(axis, -.85*X + .53*(-np.sin(rake)*Y + np.cos(rake)*Z))
            fore, hand = carrier*self.cuff, carrier*self.grip
            wrist = elbow + fore.apply(rest.t['hand_r'])
            return limb(p, rest, chain, wrist, upper, hand, grip_frame=fore)

        p.spin('clavicle_l', -5*sign, 0., 7*sign)
        palm = p.world(chain[0])[0] + h[3:6]
        hand = self.ready * Rot.from_rotvec(sign*self.sign_turn)
        for j, extension in self.extension:
            p.r[j] = rest.r[j] * Rot.from_rotvec(extension*sign)
        return limb(p, rest, chain, palm-hand.apply(self.left_palm), .85*X-.58*Y-.16*Z, hand, rolls)


def bake(name, spell, rest, relaxed, meta, skin, invocation=None):
    times = np.arange(round(spell['duration'] * FPS)+1) / FPS
    if invocation is not None:
        # Bone Spear's .46 s falls between 60 Hz frames. Export a key at the
        # actual cue as well, rather than pushing its contact onto either frame.
        times = np.unique(np.r_[times, spell['cue']])
    body = curve(spell['body'])
    hands = curve(spell['arms'] if invocation is not None else spell['hands'])
    grip = Rot.from_quat(meta['sword_grip']['rotation'])
    mirror = np.diag((-1., 1., 1.))
    left_grip = Rot.from_matrix(mirror @ grip.as_matrix() @ mirror)
    left_palm = np.array(meta['palms']['left'])
    free = invocation is not None or len(spell['hands'][0]) == 10
    # Catch the shaft across the proximal fingers, not in the wrist crease.
    if not free:
        left_palm += .030*Y
    # Shapes measured on the skinned wrist guard. The left hand's mirrored
    # socket does not mirror the centre of its palm, hence the separate set.
    cuffs = {
        'r': Rot.from_euler('xyz', [(0,28,55), (10,20,60), (10,24,60), (20,20,60),
                                    (20,20,65), (20,24,65), (30,20,65)], degrees=True),
        'l': Rot.from_euler('xyz', [(x,-y,-z) for x in (10,20,30,40)
                                    for y in (0,10,20) for z in (45,55,65,70)], degrees=True)}
    bloom = spell['id'] == 'grave_bloom'
    across = np.array((-.39,-.36,-.06))
    # Free palm's normal from the knuckle ridge, not a guessed wrist Euler.
    palm_normal = unit(np.cross(rest.t['index_01_l']-rest.t['pinky_01_l'], Y))
    rotations, hips = [], []
    misses = {'foot': 0., 'grip': 0.}
    closest_shaft = (float('inf'), '', 0.)
    fastest_joint = (0., '', 0.)
    rolls = {}
    previous_knuckles = {}
    for t in times:
        p = rest.clone()
        x, y, z, hip, chest, pitch, tilt, gaze = body(t)
        p.t['pelvis'] = rest.t['pelvis'] + rest.world(rest.parent['pelvis'])[1].inv().apply([x,y,z])
        p.spin('pelvis', hip, .2*pitch, .2*tilt)
        for bone, share in (('spine_01', .24), ('spine_02', .34), ('spine_03', .42)):
            p.spin(bone, (chest-hip)*share, .8*pitch*share, .8*tilt*share)
        for bone, share in (('neck_01', .45), ('Head', .55)):
            p.spin(bone, -.80*chest*share, (gaze-.80*pitch)*share, -.6*tilt*share)
        for side, sign in (('r', -1), ('l', 1)):
            chain = [s+'_'+side for s in ('thigh', 'calf', 'foot')]
            ankle, sole = rest.world(chain[-1])
            # Preserve the carry's slight toe-out and planted knee direction.
            upper, knee = [rest.world(j)[0] for j in chain[:2]]
            pole = knee-upper
            base_axis = unit(ankle-upper)
            pole = unit(pole-base_axis*np.dot(pole, base_axis))
            misses['foot'] = max(misses['foot'], limb(p, rest, chain, ankle, pole, sole))

        h = hands(t)
        if invocation is None:
            origin, shaft = h[:3], unit(h[3:6])
        for side, sign in (('r', -1), ('l', 1)):
            if invocation is not None:
                misses['grip'] = max(misses['grip'], invocation.solve(p, rest, side, h, rolls))
                continue
            chain = [s+'_'+side for s in ('upperarm', 'lowerarm', 'hand')]
            cuff_frame = None
            palm = origin if side == 'r' else (h[6:9] if free else origin+shaft*h[6])
            shoulder = p.world(chain[0])[0]
            lift = np.clip((palm[1]-shoulder[1]+.06)*40., -2, 11.)
            reach = np.clip((palm[2]-shoulder[2]-.15)*34., 0., 10.)
            p.spin('clavicle_'+side, -sign*reach, 0., sign*lift)
            pole = across * (-sign, 1, 1)
            if side == 'l' and free:
                # Open fingers lead the scoop; the palm faces skyward as the
                # bones bloom. Lance's free hand instead sights and retracts.
                hint = (Y - .24*Z) if bloom else (-.74*X - .45*Y + .40*Z)
                fingers = (.24*X + .27*Y + .93*Z) if bloom else (-.10*X + .43*Y + .90*Z)
                hand = frame(fingers, hint) * frame(Y, palm_normal).inv()
                # Idle_Loop is a partially closed fist, not a released palm.
                # Bloom opens to the straight bind phalanges and spreads
                # the MCPs, holding the shape across the actual cast frame.
                cue = spell['cue']
                opening = np.interp(t, [0, cue-.10, cue-.02, cue+.07, times[-1]], [.35,.47,1.,1.,.35])
                for j in rest.r:
                    if j.startswith(('thumb_', 'index_', 'middle_', 'ring_', 'pinky_')) and j.endswith('_l'):
                        target = rest.bind[j] if bloom else relaxed.r[j]
                        if bloom and '_01_' in j:
                            spread = {'index': -9, 'middle': -3, 'ring': 3, 'pinky': 10, 'thumb': -9}
                            target = target * Rot.from_rotvec(X*np.deg2rad(spread[j.split('_')[0]]))
                        p.r[j] = rest.r[j] * Rot.from_rotvec((rest.r[j].inv()*target).as_rotvec()*opening)
            else:
                # The shaft is cylindrical. Specify the knuckle side of the
                # grip independently of its aim: projecting the elbow onto a
                # forward thrust becomes singular and suddenly rolls the fist.
                socket = grip if side == 'r' else left_grip
                knuckles = ((-.65*sign*X+.65*Y+.28*Z) if spell['id'] in ('fire_ray','cinder_lance')
                            else (.26*(-sign)*X+.14*Y+Z))
                offset = meta['sword_grip']['position'] if side == 'r' else left_palm
                lengths = [np.linalg.norm(rest.t[j]) for j in chain[1:]]
                hand, pole, cuff_frame = grasp(shaft, palm, offset, socket, knuckles, p.world(chain[0])[0],
                                               pole, lengths, previous_knuckles.get(side), cuffs[side])
                previous_knuckles[side] = (hand,cuff_frame)
            offset = np.array(meta['sword_grip']['position']) if side == 'r' else left_palm
            wrist = palm-hand.apply(offset)
            misses['grip'] = max(misses['grip'], limb(p, rest, chain, wrist, pole, hand, rolls, cuff_frame))
        # Check the baked poses together with interpolated samples below.
        if rotations:
            for bone in ('upperarm_l','upperarm_r','lowerarm_l','lowerarm_r','hand_l','hand_r'):
                step = (rotations[-1][bone].inv()*p.r[bone]).magnitude()
                fastest_joint = max(fastest_joint, (np.rad2deg(step), bone, t))
        rotations.append(p.r)
        hips.append(p.t['pelvis'])
    # A clip is keyed at 60 Hz. Also inspect each half-key and the exact
    # off-grid cue via the glTF LINEAR quaternion/translation interpolation.
    checks = np.unique(np.r_[times, (times[:-1]+times[1:])*.5, spell['cue']])
    for t in checks:
        key = np.clip(np.searchsorted(times, t, side='right')-1, 0, len(times)-2)
        u = (t-times[key])/(times[key+1]-times[key])
        sample = rest.clone()
        a,b = rotations[key:key+2]
        sample.r = {j: q*(Rot.from_rotvec((q.inv()*b[j]).as_rotvec()*u)) for j,q in a.items()}
        sample.t['pelvis'] = (1-u)*hips[key]+u*hips[key+1]
        wrist, rotation = sample.world('hand_r')
        origin = wrist + rotation.apply(meta['sword_grip']['position'])
        axis = (rotation*grip).apply(-Z)
        if invocation is not None and min(origin[1] - 1.035*axis[1], origin[1] + .715*axis[1]) < .01:
            raise ValueError(f'{name}: staff enters ground plane at {t:.3f}s')
        clearance, surface = skin.measure(sample, origin, axis, None if free else hands(t)[6])
        closest_shaft = min(closest_shaft, (clearance, surface, t))
    print(f'{name}: {len(times)} poses; max ankle error {misses["foot"]:.4f} m, palm error {misses["grip"]:.4f} m')
    print('  minimum shaft centerline clearance (m), peak joint step (degrees):', closest_shaft, fastest_joint)
    if closest_shaft[0] < .030 or fastest_joint[0] > 55.:
        raise ValueError(f'{name}: revise obstructed or discontinuous arm/shaft path')
    if misses['foot'] > .003 or misses['grip'] > .012:
        raise ValueError(f'{name}: pose outside anatomical reach')
    return times, rotations, hips


def export(doc, binary, name, times, rotations, hips):
    """One contiguous library suffix, with duplicated constants shared per clip."""
    cache = {}
    def accessor(array, kind):
        array = np.asarray(array, '<f4').reshape(len(array), -1)
        key = kind, array.tobytes()
        if key not in cache:
            assert len(binary) % 4 == 0
            view = {'buffer': 0, 'byteOffset': len(binary), 'byteLength': array.nbytes}
            binary.extend(key[1])
            doc['bufferViews'].append(view)
            cache[key] = len(doc['accessors'])
            doc['accessors'].append({'bufferView': len(doc['bufferViews'])-1, 'componentType': 5126,
                                     'count': len(array), 'type': kind, 'min': array.min(0).tolist(),
                                     'max': array.max(0).tolist()})
        return cache[key]
    action = {'name': name, 'channels': [], 'samplers': []}
    def channel(i, path, array):
        ts = times
        if np.max(np.abs(array-array[0])) < 1e-6:
            ts, array = times[[0,-1]], array[[0,-1]]
        sampler = {'input': accessor(ts, 'SCALAR'), 'output': accessor(array, 'VEC4' if path == 'rotation' else 'VEC3'),
                   'interpolation': 'LINEAR'}
        action['channels'].append({'sampler': len(action['samplers']), 'target': {'node': i, 'path': path}})
        action['samplers'].append(sampler)
    for i in doc['skins'][0]['joints']:
        node = doc['nodes'][i]
        bone = node['name']
        if bone == 'pelvis':
            channel(i, 'translation', np.array(hips))
        q = np.array([r[bone].as_quat() for r in rotations])
        for j in range(1,len(q)):
            if q[j] @ q[j-1] < 0.:
                q[j] *= -1.
        if np.min(np.abs(q @ Rot.from_quat(node.get('rotation', (0,0,0,1))).as_quat())) < 1.-1e-9:
            channel(i, 'rotation', q)
    doc['animations'].append(action)


def strip_library(doc, binary, spells, marker):
    # Keep the *entire* previous asset (including its historic unused views),
    # and replace just our tail. Never guess at ownership from live accessors:
    # previous versions of the baker left dead channels among the live ones.
    owned = [a for a in doc['animations'] if a['name'] in spells]
    if owned:
        count = len(owned)
        if [a['name'] for a in owned] != list(spells) or doc['animations'][-count:] != owned:
            raise ValueError('Staff library is not the final animation section')
        layout = owned[0].get('extras', {}).get(marker)
        if layout is None:
            raise ValueError('Missing staff section boundary; refusing to truncate unowned data')
        start = tuple(layout['start'])
        if layout['end'] != [len(doc['accessors']), len(doc['bufferViews']), len(binary)]:
            raise ValueError('Unrelated data follows the staff section; do not truncate it')
        ac, bv, offset = start
        if (doc['accessors'][ac]['bufferView'] != bv or doc['bufferViews'][bv]['byteOffset'] != offset
                or any(s[k] >= ac for a in doc['animations'][:-count] for s in a['samplers'] for k in ('input','output'))):
            raise ValueError('Unrelated animation data overlaps the staff section')
        del doc['animations'][-count:], doc['accessors'][ac:], doc['bufferViews'][bv:], binary[offset:]
    return [len(doc['accessors']), len(doc['bufferViews']), len(binary)]


def replace(path, emit):
    with NamedTemporaryFile(dir=path.parent, prefix=path.name+'.', suffix='.tmp', delete=False) as temp:
        target = Path(temp.name)
    try:
        emit(target)
        os.replace(target, path)  # Do not write through a linked baseline asset.
    finally:
        target.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rebuild-original-four', action='store_true',
                        help='rebuild the earlier four staff motions as well as the five invocations')
    args = parser.parse_args()
    metadata = MODEL.with_suffix('.json')
    meta = json.loads(metadata.read_text(encoding='utf-8'))
    doc, binary = read_glb(MODEL)
    # The optional heavy-melee section lives after the staff libraries. Its
    # owner validates and pops it before either staff section can be rebuilt.
    # Import here: the melee baker itself uses the pose/export helpers above.
    from prepare_wide_sweep import pop_heavy_section, append_heavy_section
    from prepare_strike_choreography import pop_strike_section, append_strike_section
    strikes = pop_strike_section(doc, binary, meta)
    heavy = pop_heavy_section(doc, binary)
    # Our new suffix never aliases an earlier author's clip name, sampler or
    # binary view. Pop it first; the entire old GLB is now the append base.
    invocation_marker = 'ironwood_invocation_section'
    invocation_start = strip_library(doc, binary, INVOCATIONS, invocation_marker)
    rest = Pose(doc, binary, 'Sword_Block_Loop')
    relaxed = Pose(doc, binary, 'Idle_Loop')
    skin = StaffClearance(doc, binary)
    def append_section(spells, marker, start, calibration=None):
        rows = {}
        for name, spell in spells.items():
            arms = InvocationArms(calibration, rest, meta, spell['sign']) if calibration is not None else None
            times, rotations, hips = bake(name, spell, rest, relaxed, meta, skin, arms)
            export(doc, binary, name, times, rotations, hips)
            duration = round(clip_durations(doc)[name], 6)
            meta['animations'][name] = duration
            rows[name] = {'ability': spell['id'], 'seconds': duration, 'frames': len(times), 'cue_seconds': spell['cue']}
        doc['animations'][-len(spells)]['extras'] = {marker: {
            'start': start, 'end': [len(doc['accessors']), len(doc['bufferViews']), len(binary)]}}
        return {'source': 'tools/prepare_staff_spells.py', 'keys': 'tools/staff_spell_poses.py',
                'fps': FPS, 'clips': rows,
                'clearance': 'tools/staff_spell_clearance.py: 30 mm shaft radius against posed base outfit, 120 Hz plus exact cues'}

    existing = [a['name'] for a in doc['animations'] if a['name'] in SPELLS]
    if args.rebuild_original_four or not existing:
        marker = 'ironwood_staff_section'
        start = strip_library(doc, binary, SPELLS, marker)
        meta['staff_spell_authoring'] = append_section(SPELLS, marker, start)
        invocation_start = [len(doc['accessors']), len(doc['bufferViews']), len(binary)]
    elif existing != list(SPELLS):
        raise ValueError('Incomplete original staff library; refusing to replace other authors’ clips')
    calibration = Pose(doc, binary, 'Staff_Grave_Bloom')
    meta['invocation_authoring'] = append_section(INVOCATIONS, invocation_marker, invocation_start, calibration)
    append_heavy_section(doc, binary, meta, heavy)
    if strikes:
        append_strike_section(doc, binary, meta, strikes)
    replace(MODEL, lambda tmp: write_glb(tmp, doc, binary))
    if meta != json.loads(metadata.read_text(encoding='utf-8')):
        replace(metadata, lambda tmp: tmp.write_text(json.dumps(meta, indent=2)+'\n', encoding='utf-8'))
    print('Export:', len(doc['animations']), 'clips;', MODEL)


if __name__ == '__main__':
    main()
