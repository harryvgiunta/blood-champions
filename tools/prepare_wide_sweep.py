"""Bake the two-hand Ranger cuts. Run: python tools/prepare_wide_sweep.py

Uses the same glTF pose sampler / animation-section writer as the staff invocations.
Input: Ranger GLB (Sword_Idle and skin), Ranger socket metadata. NumPy + SciPy.
"""
import json

import numpy as np
from scipy.spatial.transform import Rotation as Rot

from glb_animation_merge import read_glb, write_glb
from prepare_staff_spells import (FPS, MODEL, Y, Z, Pose, curve, export, frame,
                                 limb, replace, strip_library, unit)
from spear_sweeps import SPEAR_SWEEPS

NAME = 'Sword_Wide_Sweep'
SECTION = 'ironwood_wide_sweep_section'
DEPTH = .195  # greatsword's rear station, measured from hand_r towards the pommel
# Skin-fit STEEL grasp in scripts/melee_hand_contact.gd, not the loose-tool palm.
GRIP = {'r': np.array([-.057, .097, .014]), 'l': np.array([.057, .097, .014])}

# Time, pelvis lateral/drop/advance (m), pelvis/chest yaw, pitch, sidebend (deg).
BODY = curve([
    (0,     0,     0,     0,      0,   0, 0,  0),
    (.095, -.014, -.014, -.009, -12, -20, 1,  2),
    (.185, -.032, -.041, -.022, -23, -47, 3,  5),
    (.245, -.036, -.049, -.019, -19, -51, 5,  6),
    (.31,  -.019, -.043,  .004,  -3, -28, 6,  4),
    (.38,   .010, -.019,  .023,  15,  14, 5, -1),
    (.475,  .034, -.013,  .022,  25,  49, 3, -5),
    (.545,  .037, -.031,  .014,  21,  54, 5, -6),
    (.635,  .017, -.023,  .004,   8,  24, 3, -3),
    (.75,   0,     0,     0,      0,   0, 0,  0),
])

# Shaft azimuth/elevation in +Z model forward. On recovery the elevation
# continues *over* vertical. There is no fast reverse cut across the cue plane.
carry_yaw = np.degrees(np.arctan2(-.83, .30))
carry_pitch = np.degrees(np.arctan2(.72, np.hypot(.83, .30)))
# The last three columns are the grip midpoint in the turned shoulder frame.
EDGE = curve([
    (0,    carry_yaw, carry_pitch, -.013, -.271, .314),
    (.12,  -98, 28,  -.025, -.191, .310),
    (.225,-110, 12,  -.035, -.115, .292),
    (.285, -94,  8,  -.013, -.115, .324),
    (.38,    0,  1,  -.025, -.118, .316),
    (.455,  81, -7,  -.054, -.126, .288),
    (.52,  110, -9,  -.053, -.148, .310),
    (.575, 112, 12,  -.044, -.164, .313),
    (.65,  112, 83,  -.035, -.213, .329),
    (.75,  carry_yaw+180, 180-carry_pitch, -.013, -.271, .314),
])
ROLL = curve([
    (0,    -86, -156), (.12,  -81, -159), (.225, -81, -190),
    (.31,  -86, -237), (.38,  -95, -275), (.445,-108, -279),
    (.51, -151, -279), (.57, -177, -276), (.63, -212, -296),
    (.69, -242, -323), (.75, -266, -336),
])


def close_fingers(carry, doc, grip_size, sides=('r', 'l')):
    """Bake pad flexion from the shipped melee_hand_contact fit."""
    bind = carry.clone()
    bind.r = bind.bind.copy()
    nodes = {n['name']: n for n in doc['nodes']}
    # For each metacarpal, accumulate bend in the palm frame, not joint Euler space.
    curls, opposition = {
        'slim': ([(51,42,62), (39,55,64), (30,57,59), (12,65,42)], ((-86,-21,79), (29,4,-56))),
        'steel': ([(45,34,50), (39,45,52), (32,45,47), (17,48,35)], ((-101,-28,71), (27,9,-57))),
        'hide': ([(42,32,46), (37,41,48), (32,41,42), (16,45,33)], ((-106,-32,68), (26,11,-59))),
        'branch': ([(39,30,43), (36,38,45), (31,38,39), (15,42,31)], ((-112,-36,65), (24,12,-60))),
    }[grip_size]
    for side in sides:
        sign = 1 if side == 'r' else -1
        palm = bind.world('hand_'+side)[1].inv()
        for digit, flex in zip(('index', 'middle', 'ring', 'pinky', 'thumb'), [*curls, None]):
            parent = Rot.identity()
            for i in range(3):
                bone = f'{digit}_0{i+1}_{side}'
                base = palm * bind.world(bone)[1]
                if flex:
                    turn = Rot.from_rotvec(Z * np.deg2rad(sign * sum(flex[:i+1])))
                else:
                    child = doc['nodes'][nodes[bone]['children'][0]]['name']
                    neutral = unit(base.apply(bind.t[child]))
                    yaw, tilt = np.deg2rad([angles[i] for angles in opposition])
                    target = np.array([sign*np.sin(yaw)*np.cos(tilt), np.cos(yaw)*np.cos(tilt), np.sin(tilt)])
                    turn = Rot.from_quat(np.r_[np.cross(neutral, target), 1+neutral@target])
                bent = turn * base
                carry.r[bone] = parent.inv() * bent
                parent = bent


def bake(doc, binary, meta, name, spec):
    rest = Pose(doc, binary, 'Sword_Idle')
    close_fingers(rest, doc, 'hide' if name in SPEAR_SWEEPS else 'steel')
    grip = spec['grip']
    socket = Rot.from_quat(meta['sword_grip']['rotation'])
    mirror = np.diag([-1., 1., 1.])
    sockets = {'r': socket, 'l': Rot.from_matrix(mirror @ socket.as_matrix() @ mirror)}
    # Use the heavy carry's signed elbow/knee planes but share wrist twist
    # relative to the undeformed hand, not the imported strike fist.
    for side in grip:
        rest.r['hand_'+side] = rest.bind['hand_'+side]
    feet = {}
    for side in grip:
        chain = [j+'_'+side for j in ('thigh', 'calf', 'foot')]
        hip, knee, ankle = (rest.world(j)[0] for j in chain)
        down = unit(ankle-hip)
        feet[side] = chain, ankle, unit(knee-hip-down*((knee-hip)@down)), rest.world(chain[-1])[1]
    times = np.arange(round(spec['seconds']*FPS)+1)/FPS
    poses, hips, rolls = [], [], {}
    max_hand = max_foot = max_joint = 0.
    for t in times:
        p = rest.clone()
        x, y, z, hip, chest, pitch, lean = spec['body'](t)
        p.t['pelvis'] = rest.t['pelvis'] + rest.world(rest.parent['pelvis'])[1].inv().apply([x, y, z])
        p.spin('pelvis', hip, .2*pitch, .2*lean)
        for j, w in (('spine_01', .25), ('spine_02', .33), ('spine_03', .42)):
            p.spin(j, (chest-hip)*w, .8*pitch*w, .8*lean*w)
        for j, w in (('neck_01', .45), ('Head', .55)):
            p.spin(j, -.74*chest*w, -.6*pitch*w, -.7*lean*w)
        for chain, ankle, pole, sole in feet.values():
            max_foot = max(max_foot, limb(p, rest, chain, ankle, pole, sole))

        yaw, elev, xx, yy, zz = spec['edge'](t)
        right_roll, left_roll = spec['roll'](t)
        axis = Rot.from_euler('YX', [yaw, -elev], degrees=True).apply(Z)
        chest_frame = Rot.from_euler('y', chest, degrees=True)
        shoulders = (p.world('upperarm_r')[0]+p.world('upperarm_l')[0])*.5
        center = shoulders + chest_frame.apply([xx, yy, zz])
        for side, sign in (('r', -1), ('l', 1)):
            chain = [j+'_'+side for j in ('upperarm', 'lowerarm', 'hand')]
            station = center - sign*.5*spec['depth']*axis
            # Explicit roll in the continuous shaft frame avoids a projected
            # shoulder vector swapping the fist at a shoulder-line crossing.
            twist = right_roll if side == 'r' else left_roll
            mount = Rot.from_euler('YXZ', [yaw, -elev, twist], degrees=True)
            hand = mount * frame(Z, Y) * frame(sockets[side].apply(-Z), Y).inv()
            wrist = station - hand.apply(grip[side])
            pole = chest_frame.apply([.86*sign, -.60, -.14])
            miss = limb(p, rest, chain, wrist, pole, hand, rolls)
            max_hand = max(max_hand, miss)
            if poses:
                for j in chain:
                    max_joint = max(max_joint, np.rad2deg((poses[-1][j].inv()*p.r[j]).magnitude()))
        poses.append(p.r)
        hips.append(p.t['pelvis'])
    print(f'{name}: {len(times)} samples, miss (foot/palm): {max_foot:.5f}/{max_hand:.5f} m, peak local arm step: {max_joint:.2f} deg')
    if max_foot > .001 or max_hand > .001 or max_joint > 35.:
        raise ValueError('Unreachable contact or discontinuous bend; refusing to publish')
    return times, poses, hips


def _append_sweep(doc, binary, meta, name, spec):
    times, poses, hips = bake(doc, binary, meta, name, spec)
    export(doc, binary, name, times, poses, hips)
    meta['animations'][name] = float(times[-1])
    record = {'source': 'tools/prepare_wide_sweep.py', 'base': 'Sword_Idle', 'clip': name,
              'fps': FPS, 'frames': len(times), 'cue_seconds': spec['cue'], 'support_depth_m': spec['depth']}
    if name == NAME:
        meta['wide_sweep_authoring'] = record
    else:
        record['keys'] = 'tools/spear_sweeps.py'
        meta.setdefault('spear_sweep_authoring', {})[name] = record


# Each registered spec produces exactly one action and its metadata.
# Registry order is the layout order; SECTION is the marker on the *first*
# clip, including in older Ranger files containing only the original sweep.
HEAVY_CLIPS = {NAME: {'body': BODY, 'edge': EDGE, 'roll': ROLL, 'seconds': .75,
                      'depth': DEPTH, 'grip': GRIP, 'cue': .38}, **SPEAR_SWEEPS}


def pop_heavy_section(doc, binary):
    """Remove only a complete, boundary-checked heavy tail. Return its names."""
    present = {a['name'] for a in doc['animations']}
    names = tuple(n for n in HEAVY_CLIPS if n in present)
    if names:
        strip_library(doc, binary, names, SECTION)
    return names


def append_heavy_section(doc, binary, meta, names=None):
    """Build all registered clips, or restore the exact subset previously popped."""
    names = tuple(HEAVY_CLIPS if names is None else names)
    if not names:
        return
    if names != tuple(n for n in HEAVY_CLIPS if n in names):
        raise ValueError(f'Unrecognized or unordered heavy section: {names}')
    if any(a['name'] in HEAVY_CLIPS for a in doc['animations']):
        raise ValueError('Existing heavy section must be popped before appending')
    def boundary():
        return [len(doc['accessors']), len(doc['bufferViews']), len(binary)]
    first = len(doc['animations'])
    start = boundary()
    for name in names:
        _append_sweep(doc, binary, meta, name, HEAVY_CLIPS[name])
    if tuple(a['name'] for a in doc['animations'][first:]) != names:
        raise ValueError('Heavy bakers appended unexpected actions')
    doc['animations'][first].setdefault('extras', {})[SECTION] = {'start': start, 'end': boundary()}


def main():
    metadata = MODEL.with_suffix('.json')
    meta = json.loads(metadata.read_text(encoding='utf-8'))
    doc, binary = read_glb(MODEL)
    from prepare_strike_choreography import pop_strike_section, append_strike_section
    strikes = pop_strike_section(doc, binary, meta)
    pop_heavy_section(doc, binary)
    start = len(binary)
    append_heavy_section(doc, binary, meta)
    if strikes:
        append_strike_section(doc, binary, meta, strikes)
    replace(MODEL, lambda tmp: write_glb(tmp, doc, binary))
    if meta != json.loads(metadata.read_text(encoding='utf-8')):
        replace(metadata, lambda tmp: tmp.write_text(json.dumps(meta, indent=2)+'\n', encoding='utf-8'))
    print(f'Export: {MODEL} ({len(doc["animations"])} clips; appended {len(binary)-start} animation bytes)')


if __name__ == '__main__':
    main()
