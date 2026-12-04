#!/usr/bin/env python3
"""Bake Blood Spawn's in-place motion. Run: python tools/prepare_blood_spawn.py

Authoring: Python 3, numpy and Pillow; no Blender, downloads or engine process.
Rest and posed points below are right-handed, in metres, +Y up, -Z forward.
"""
from dataclasses import dataclass
from hashlib import sha256
import json
from math import cos, pi, sin, sqrt, tau
from numbers import Integral
from pathlib import Path
import re
import struct
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from blood_spawn_paint import paint
from blood_spawn_sculpt import sculpt


TOOLS = Path(__file__).resolve().parent
OUTPUT = TOOLS.parent / 'assets' / 'characters' / 'blood_spawn'
WIDTH = 256
STRIDE = .64                 # Travel per complete cycle, not per step.
DUTY = .5                    # Exactly eight of sixteen sample intervals.
IMPACT = .60
CLIPS = {'idle': (0, 8), 'chase': (8, 16), 'bite': (24, 12),
         'fuse': (36, 12), 'hit': (48, 8), 'death': (56, 8), 'stroke': (64, 16)}
FRAMES = 80
BYTES_PER_M = 127
FORM_NAMES = ('Gullet', 'Hook', 'Strider', 'Crown')
STROKES = ('coiled buck', 'sickle', 'lateral rake', 'hammer-hook')
# Indices within the final 16 slices: planted maximum load, contact, recoil.
BEATS = ((5, 8, 11), (5, 9, 12), (3, 7, 10), (6, 10, 13))
ACTIVE_ARM = (None, 0, 1, 2)
STROKE_SECONDS = (.80, .92, .72, 1.05)  # Normal, pace 1.0; gameplay owns the clock.


def require(ok, message):
    if not ok:
        raise ValueError(message)


def table(data, key, columns):
    a = np.asarray(data[key])
    require(a.ndim == 2 and a.shape[1] == columns and len(a) > 0,
            f'{key} must be a nonempty N x {columns} array')
    require(a.dtype.kind in 'fiu' and np.isfinite(a).all(), f'invalid {key}')
    return a


@dataclass
class Skin:
    xyz: np.ndarray
    normals: np.ndarray
    uv: np.ndarray
    colors: np.ndarray
    faces: np.ndarray
    names: list
    parents: list
    pivot: np.ndarray
    influences: list        # (vertex indices, column of weights) per bone
    chains: dict            # prefix -> indices (upper, lower, distal)

    @classmethod
    def load(cls, data, form):
        xyz = table(data, 'positions', 3).astype('<f4')
        n = len(xyz)
        uv = table(data, 'uv', 2)
        colors = table(data, 'colors', 4)
        faces = table(data, 'triangles', 3)
        require(n == len(uv) == len(colors) == len(data['weights']),
                'UV, colour and weight counts must match POSITION')
        require(((uv >= 0) & (uv <= 1)).all(), 'UV outside atlas')
        require(((colors >= 0) & (colors <= 1)).all(), 'invalid pigment')
        require(colors[:, 3].min() == 0 and colors[:, 3].max() == 1,
                'missing sac/opaque alpha mask')
        require(faces.dtype.kind in 'iu' and faces.min() >= 0 and faces.max() < n,
                'invalid triangle indices')
        require(len(np.unique(faces)) == n, 'unreferenced vertices')
        a, b, c = xyz[faces].astype(float).transpose(1, 0, 2)
        area = np.cross(b-a, c-a)
        require((np.linalg.norm(area, axis=1) > 1e-13).all(), 'degenerate triangle')
        if 'normals' in data:
            normals = table(data, 'normals', 3).astype(float)
            require(len(normals) == n, 'normal count mismatch')
            require(np.max(np.abs(np.linalg.norm(normals, axis=1)-1)) < .01,
                    'authored normal is not unit length')
        else:
            # Weld nothing: a split edge in the sculpt is a shading boundary.
            normals = np.zeros((n, 3))
            for corner in faces.T:
                np.add.at(normals, corner, area)
        lengths = np.linalg.norm(normals, axis=1)
        require((lengths > 1e-13).all(), 'undefined vertex normal')
        normals /= lengths[:, None]
        require(np.mean((area * normals[faces].sum(axis=1)).sum(axis=1) > 0) > .98,
                'triangle winding disagrees with outward shading normals')
        names, parents, pivots = [], [], []
        for j, (name, parent, pivot) in enumerate(data['joints']):
            require(isinstance(name, str) and name not in names, 'invalid joint name')
            require(isinstance(parent, Integral) and
                    ((j == 0 and parent == -1) or 0 <= parent < j),
                    f'invalid parent for {name}')
            names.append(name)
            parents.append(int(parent))
            pivots.append(pivot)
        pivot = np.asarray(pivots, dtype=float)
        require(pivot.shape == (len(names), 3) and np.isfinite(pivot).all(),
                'invalid rest pivots')
        require(names and names[0] == 'root' and np.array_equal(pivot[0], np.zeros(3))
                and {'mantle', 'crown', 'jaw'} <= set(names), 'invalid axial rig')
        by_joint = [[] for _ in names]
        for v, weights in enumerate(data['weights']):
            require(1 <= len(weights) <= 4, f'bad influence count on vertex {v}')
            total, used = 0., set()
            for j, w in weights:
                require(isinstance(j, Integral) and 0 <= j < len(names) and j not in used
                        and np.isfinite(w) and 0 < w <= 1.000001, f'bad weight on vertex {v}')
                used.add(j)
                by_joint[j].append((v, w))
                total += w
            require(abs(total-1.) < 1e-5, f'weights on vertex {v} sum to {total}')
        influences = [(np.array([v for v, _ in pairs], dtype=int),
                       np.array([w for _, w in pairs])[:, None]) for pairs in by_joint]
        chains = {}
        for name in names:
            m = re.fullmatch(r'((arm|leg)_\d+)_upper', name)
            if m:
                prefix = m[1]
                ids = tuple(names.index(prefix+'_'+s) for s in
                            ('upper', 'lower', 'hand' if m[2] == 'arm' else 'foot'))
                u, l, d = ids
                require(parents[l] == u and parents[d] == l, f'broken chain {prefix}')
                require(min(np.linalg.norm(pivot[u]-pivot[l]), np.linalg.norm(pivot[l]-pivot[d]))
                        > .005, f'zero-length chain {prefix}')
                chains[prefix] = ids
        require(sum(k.startswith('arm_') for k in chains) == form, 'form/arm mismatch')
        return cls(xyz, normals, uv, colors, faces, names, parents, pivot, influences, chains)

    def deform(self, matrices):
        # Rest-world pivots with identity rest orientations: each matrix already
        # includes the inverse bind. Accumulate offsets, not absolute positions.
        out = self.xyz.astype(float)
        for j, (ids, w) in enumerate(self.influences):
            m = matrices[j]
            out[ids] += w * (self.xyz[ids] @ (m[:3, :3]-np.eye(3)).T + m[:3, 3])
        return out


def rotation(pitch=0., yaw=0., roll=0.):
    x, y, z = np.radians([pitch, yaw, roll])
    cx, cy, cz, sx, sy, sz = cos(x), cos(y), cos(z), sin(x), sin(y), sin(z)
    return np.array([[cy*cz+sy*sx*sz, -cy*sz+sy*sx*cz, sy*cx],
                     [cx*sz, cx*cz, -sx],
                     [-sy*cz+cy*sx*sz, sy*sz+cy*sx*cz, cy*cx]])


def bone(p, linear, at):
    m = np.eye(4)
    m[:3, :3], m[:3, 3] = linear, at-linear@p
    return m


def transform(m, p):
    return m[:3, :3]@p + m[:3, 3]


def ease(x):
    return x*x*(3.-2.*x)


def keys(t, rows):
    """Clamped cubic ease between deliberately placed silhouette keys."""
    for a, b in zip(rows, rows[1:]):
        if t <= b[0]:
            return np.array(a[1:]) + ease((t-a[0])/(b[0]-a[0]))*(np.subtract(b[1:], a[1:]))
    return np.array(rows[-1][1:])


# Load (vertical compression), heave (m), fore/aft (m), mantle pitch,
# yaw, lateral list, lower hinge pitch, upper hinge pitch, sac inflation.
# At the bite, the head travels beyond the belt; the belt never travels with
# the actor root. The last tooth-row exposure is retained through pose 30.
REST = (0., 0., 0., 0., 0., 0., 0., 0., 0.)
BITE = ((0., *REST), (.25, .16, -.045, .085, -8, -4, 5, 6, -4, .01),
        (.43, .10, -.015, .04, 2, -3, 3, -12, 11, .04),
        (6*IMPACT/7, -.06, .055, -.115, 5, 1, 0, -18, 16, .05),
        (IMPACT, .045, .025, -.18, -5, 2, -4, 34, -22, .015),
        (.70, .073, -.010, -.155, -6, 3, -4, 31, -19, .009),
        (.84, .018, .012, .035, 2, -1, 2, 1, -1, 0.), (1., *REST))
HIT = ((0., *REST), (1/7, .13, -.024, .045, 8, -16, 17, -13, 8, .025),
       (3/7, -.04, .018, .074, 2, -9, 10, -7, 4, 0.),
       (5/7, .04, -.014, -.026, -4, 5, -6, 4, -3, 0.), (1., *REST))
DEATH = ((0., *REST), (1/7, -.075, .014, .012, 3.4, -3.3, -2.8, -1, 6, .015),
         (3/7, .15, -.055, .035, -2.6, 3.9, 6.4, 3.5, -2, -.03),
         (5/7, .30, -.116, -.012, -4.7, 7.2, 10.8, 9, -11, -.06),
         (1., .345, -.127, -.015, -4, 7.8, 10, 12.2, -12, -.08))


# Torsion of the entire mantle about its planted sole(s). The whorls of the
# closed hood arrive first on the buck; the other three let a nail lead.
# Jaw/crown/sac will sample this score with successively greater drag.
STROKE_BODY = (
    ((.28,-.04,.12,-13,-8,6,12,-7,.16), (-.07,.045,-.255,7,3,-2,15,-8,.05),
     (.08,-.02,.045,-6,4,3,-5,3,-.05)),
    ((.12,-.03,.06,2,-14,6,-8,4,.07), (.07,-.025,-.10,-3,15,-8,7,-3,.10),
     (-.03,.025,.03,5,-5,4,-6,3,-.04)),
    ((.12,-.025,.04,-3,12,-6,5,-3,.04), (.05,-.02,-.075,3,-15,7,-6,5,.11),
     (.09,-.03,.04,-5,6,-4,8,-4,-.05)),
    ((.03,.025,.055,9,5,3,-10,7,.16), (.18,-.055,-.11,-7,-5,-3,13,-6,-.04),
     (-.035,.025,.04,5,4,2,-5,4,.09)),
)


def stroke_body(form, t):
    load, contact, recoil = BEATS[form]
    score = list(zip((0, load, contact, recoil, 15),
                     (REST, *STROKE_BODY[form], REST)))
    rows = [(beat, *values) for beat, values in score]
    beat = 15*t
    values = keys(beat, rows)
    # Preserve neutral endpoints, including the trailing tissue.
    lag = sin(pi*t)**2
    values[6] = keys(beat-.7*lag, rows)[6]   # hanging mandible
    values[7] = keys(beat-.3*lag, rows)[7]   # stiffer upper hood
    values[8] = keys(beat-1.6*lag, rows)[8]  # fluid in the bonnet sac
    return values


def axial(clip, t, form):
    if clip == 'stroke':
        return stroke_body(form, t)
    if clip == 'bite':
        # Different lengths of the rearward draw; the calibrated open/contact
        # pair and release remain on exactly the same clock for every form.
        load_at = (.29, .34, .18, .31)[form]
        time = np.interp(t, [0., load_at, .43, 1.], [0., .25, .43, 1.])
        return keys(time, BITE)
    if clip in ('hit', 'death'):
        return keys(t, {'hit': HIT, 'death': DEATH}[clip])
    a = tau*t
    if clip == 'idle':
        breath = .5-.5*cos(a)
        return (.042*sin(a), .015*breath, -.014*breath, 2*sin(a),
                6*sin(a), 2*cos(a), -5*breath, 4*breath, .06*breath)
    if clip == 'chase':
        # Ventral concertina, dragging hitch, two-beat diagonal trot, then
        # high forequarter over alternating hind pads. Warp only the body
        # score: the soles always cancel precisely .64m/cycle during stance.
        wave = (a-.68*sin(a), a+.74*sin(a+.4), 2*a-.54*sin(2*a), 2*a+.78*sin(a))[form]
        load = (.5+.5*sin(wave))**(1, 2, 1, 2)[form]
        return ((.19,.15,.13,.16)[form]*load-.035, (.022,.031,.042,.033)[form]*(1-load),
                (.064,.047,.028,.034)[form]*cos(wave), -3-(5,4,3,6)[form]*sin(wave),
                (3,8,5,4)[form]*sin(a), (3,8,6,8)[form]*cos(a), -4-7*load,
                4+4*load, .045*(.5+.5*sin(wave-.9)))
    require(clip == 'fuse', f'unknown clip {clip}')
    pressure = ease(t)
    spasm = sin(tau*(t + 1.5*t*t)) * sin(pi*t)
    return (-.07*pressure+.045*spasm, .045*pressure, -.035*pressure,
            8*pressure+5*spasm, 5*spasm, -8*spasm, -19*pressure,
            14*pressure, .60*pressure)


def tread(q):
    """Sole heave and fore/aft travel. Positive Z cancels forward root travel.

    Cubic return matches both end velocities to the linear stance segment;
    the squared-sine lift is tangent to the ground at landing and release.
    """
    q = np.asarray(q) % 1.
    u = np.maximum(q-DUTY, 0.)/(1-DUTY)
    z = STRIDE*(q-DUTY/2-ease(u))
    return .10*np.sin(pi*u)**2, z


def frame(direction, pole):
    axis = direction/np.linalg.norm(direction)
    perp = pole-axis*np.dot(axis, pole)
    require(np.linalg.norm(perp) > 1e-6, 'ambiguous knee bend plane')
    perp /= np.linalg.norm(perp)
    return np.column_stack((axis, perp, np.cross(axis, perp)))


def solve_chain(points, hip, ankle, distal, *, planted):
    """Two fixed-length links. Slide a loaded soft hip if the sole requires
    it; a reaching shoulder stays attached and limits the wrist instead."""
    h, k, f = points
    a, b = np.linalg.norm(k-h), np.linalg.norm(f-k)
    pole = k-h
    rest = frame(f-h, pole)
    facing = frame(ankle-hip, rest[:, 1])
    axis, bend = facing[:, 0], facing[:, 1]
    reach = np.linalg.norm(ankle-hip)
    # Translate the fleshy hip socket by the gait's excess demand, rather than
    # stretching the shin or clamping/moving the planted target. Limit sliding.
    extension = max(0., reach-.985*(a+b))
    if planted:
        require(extension < .22, f'unreachable planted foot (socket travel {extension:.3f}m)')
        hip = hip + extension*axis
    else:
        ankle = ankle - extension*axis
    reach -= extension
    require(abs(a-b) < reach, 'distal joint has folded through socket')
    along = (a*a-b*b+reach*reach)/(2*reach)
    knee = hip + axis*along + bend*sqrt(a*a-along*along)
    n0, n1 = rest[:, 2], facing[:, 2]
    u = frame(knee-hip, n1) @ frame(k-h, n0).T
    l = frame(ankle-knee, n1) @ frame(f-k, n0).T
    return bone(h, u, hip), bone(k, l, knee), bone(f, distal, ankle)


def mantle_linear(load, swell, pitch, yaw, roll):
    height = 1.-load
    width = (1.+.22*swell)/sqrt(height)
    return rotation(pitch, yaw, roll) @ np.diag([width, height, width])


class Choreography:
    def __init__(self, skin, form):
        self.skin = skin
        self.form = form
        self.markers = {}         # sole vertex, touchdown phase, chain indices
        self.arm_joints = {}
        for prefix, chain in skin.chains.items():
            u, _, d = chain
            side = 1 if skin.pivot[u, 0] >= 0 else -1
            if prefix.startswith('leg_'):
                ids, w = skin.influences[d]
                solid = ids[w[:, 0] >= .99]
                require(len(solid), f'{prefix} has no firm contact pad')
                sole = solid[np.argmin(skin.xyz[solid, 1])]
                # Opposite corners share the same load on a four-legged form.
                rear = skin.pivot[u, 2] > skin.pivot[skin.names.index('mantle'), 2]
                offset = .5 if (side < 0) != (rear and form == 2) else 0.
                self.markers[prefix] = (sole, offset, chain)
            else:
                for segment, j in enumerate(chain):
                    self.arm_joints[j] = (side, int(prefix.split('_')[1]), segment)
        self.rest_height = float(np.ptp(skin.xyz[:, 1]))
        require(self.rest_height > .1, 'invalid bind height')
        self.contacts = {k: (v, off) for k, (v, off, _) in self.markers.items()}
        if not self.contacts:
            for side in (-1, 1):
                pad = np.flatnonzero((skin.xyz[:, 0]*side >= .15) & (skin.xyz[:, 2] >= -.14))
                require(len(pad), 'ventral pad missing')
                sole = pad[np.argmin(skin.xyz[pad, 1])]
                self.contacts[f'pad_{side}'] = (sole, .5 if side > 0 else 0.)
        # Front central tooth tips (not lip extrema, claws or tongue). Fit
        # the final short hinge glide to the actual staggered tooth arcades.
        self.incisors = []
        tips = (skin.uv[:, 0] > .7) & (skin.uv[:, 0] < .875) & (skin.uv[:, 1] > .975)
        hinge_tips = []
        load, _, _, pitch, yaw, roll, jaw, crown, swell = axial('bite', IMPACT, form)
        mantle = mantle_linear(load, swell, pitch, yaw, roll)
        for name, rot in [('jaw', rotation(jaw)), ('crown', rotation(crown, -.25*yaw, -.2*roll))]:
            j = skin.names.index(name)
            ids, w = skin.influences[j]
            teeth = ids[tips[ids] & (w[:, 0] > .99)]
            require(len(teeth), f'missing {name} incisor')
            points = skin.xyz[teeth]
            v = teeth[np.argmin(points[:, 2]+.7*np.abs(points[:, 0]))]
            self.incisors.append(int(v))
            hinge_tips.append(skin.pivot[j] + rot@(skin.xyz[v]-skin.pivot[j]))
        # Incisors interdigitate laterally, but a signed Y gap of zero is
        # not occlusion if the bonnet still overhangs the mandible by 11 cm.
        # Solve a short sagittal glide in the loaded mantle's own frame.
        gap = mantle @ (hinge_tips[1]-hinge_tips[0])
        self.closure_glide = np.linalg.solve(mantle[1:, 1:], gap[1:]-[-.006, -.016])
        require(np.linalg.norm(self.closure_glide) < .30, 'incisor gap beyond jaw travel')
        if form == 0:
            # Outermost central ridge of the hood, not the snapping teeth.
            ids, w = skin.influences[skin.names.index('crown')]
            hood = ids[(w[:, 0] > .85) & (skin.uv[ids, 0] < .69) &
                       (np.abs(skin.xyz[ids, 0]) < .13)]
            require(len(hood), 'missing forehead for body check')
            self.edge = int(hood[np.argmin(skin.xyz[hood, 2]+.4*np.abs(skin.xyz[hood, 0]))])
            self.active_chain = None
        else:
            self.active_chain = skin.chains[f'arm_{ACTIVE_ARM[form]}']
            ids, w = skin.influences[self.active_chain[-1]]
            nails = ids[tips[ids] & (w[:, 0] > .99)]
            require(len(nails), 'active hand has no bound nail tips')
            self.edge = int(nails[np.argmin(skin.xyz[nails, 2])])

    def stroke_arm(self, t, mantle):
        # Nail-led IK: draw the actual front nail through the target, NOT a
        # wrist pivot. Palm orientation is independently keyed: on the sickle
        # it curls across the face, on the rake it slices flat, on the hammer
        # it turns down as the elbow crests. All three digits bind to *_hand.
        start = self.skin.xyz[self.edge]
        x, y, z = start
        rest = (*start, 0, 0, 0)
        if self.form == 1:
            # Wind wide with the point back; bring it around from the outside.
            score = ((0,*rest), (5,x+.04,y+.30,z+.23,28,-26,-16),
                     (7,.83,.65,-.84,18,9,-9), (9,max(.23,x-.95),.46,-.98,-5,22,8),
                     (10,max(.23,x-.95),.44,-.965,2,26,12),
                     (12,x-.25,y+.20,z+.06,15,8,-5), (15,*rest))
        elif self.form == 2:
            # Left arm skims the horizontal plane before hooking back. Keep
            # the other hand trailing; no second damage window in the return.
            score = ((0,*rest), (3,x-.06,y+.07,z+.16,-6,20,16),
                     (5,-.68,.39,-.94,3,5,25), (7,min(-.10,x+.79),.41,-.98,6,-21,32),
                     (8,min(-.10,x+.79),.44,-.93,12,-24,31),
                     (10,x+.29,y+.19,z+.09,10,-2,5), (15,*rest))
        else:
            # The dorsal arm spools up behind the brow, crests out in front,
            # then drops steeply while the side claws spread to take the load.
            score = ((0,*rest), (6,-.33,y+.27,z+.14,36,-14,-18),
                     (8,-.24,1.18,-.78,22,-4,-8), (10,-.09,.49,-.92,-32,8,2),
                     (11,-.10,.47,-.85,-36,10,4),
                     (13,x+.11,y+.08,z-.035,9,-5,-6), (15,*rest))
        values = keys(15*t, score)
        points = self.skin.pivot[list(self.active_chain)]
        h, _, f = points
        palm = rotation(*values[3:])
        wrist = values[:3]-palm@(start-f)
        return solve_chain(points, transform(mantle, h), wrist, palm, planted=False)

    def arm(self, clip, t, side, index, segment):
        # Offset large reaches by half a cycle across the body. The third
        # hook follows late, like a grapnel dragged by the heavier two.
        a = tau*(t + (.5 if side < 0 else 0.) + (.1875 if index == 2 else 0.))
        if clip == 'idle':
            return (3*cos(a)-1, side*2*sin(a), side*(2+2*cos(a-segment*.4)))
        if clip == 'chase':
            a += (.0, .66*sin(a+.4), -.54*sin(2*a), .7*sin(a-.3))[self.form]
            reach = cos(a-.48*segment)
            return ((13, -16, 24)[segment]*sin(a-.5*segment),
                    side*(24, -33, 23)[segment]*reach,
                    side*((7, -11, 17)[segment]*sin(a)-3))
        if clip == 'stroke':
            # Only non-striking arms go through this path. Strider counter-
            # draws its near claw; Crown's two flank arms flare for the slam.
            load, hit, recoil = BEATS[self.form]
            s, = keys(15*t, ((0,0), (load,-.45), (hit,1), (recoil,-.22), (15,0)))
            return ((10,-7,16)[segment]*s, side*(-12,6,-4)[segment]*s,
                    side*(14,-6,5)[segment]*s)
        if clip == 'bite':
            s, = keys(t, [(0, 0), (.25, -1), (.43, -.72), (IMPACT, 1),
                           (.72, .64), (.85, -.20), (1, 0)])
        elif clip == 'fuse':
            s = -.8*t + .25*sin(3*tau*t)*sin(pi*t)
        elif clip == 'hit':
            s = .75*sin(tau*t)*sin(pi*t)**.5
        else:
            s = ease(t)
            # Fold the low-side hook back beside the haunch, rather than
            # levering the falling animal back into the air on its nails.
            if index == 2:    # the trailing dorsal hook flops over the bonnet
                angles = (-8, 4, 38) if segment == 0 else (3, -4, 9)
                return tuple(s*angle for angle in angles)
            return ((-2, 12, 18)[segment]*s, side*(-25, 42, -13)[segment]*s,
                    ((-33, 6, 0) if side > 0 else (1, -12, 0))[segment]*s)
        return ((7, -16, 16)[segment]*s, side*(30, 20, -35)[segment]*s,
                side*(8, 4, -20)[segment]*s)

    def pose(self, clip, t):
        s = self.skin
        load, y, z, pitch, yaw, roll, jaw, crown, swell = axial(clip, t, self.form)
        bite_load = 0.
        if clip == 'bite':
            bite_load, = keys(t, [(0, 0), (6*IMPACT/7, 0), (IMPACT, 1), (.70, .88), (.84, 0), (1, 0)])
        matrices = []
        solved = {}
        for j, name in enumerate(s.names):
            p = s.pivot[j]
            if j == 0:
                matrices.append(np.eye(4))       # gameplay owns the root
                continue
            parent = matrices[s.parents[j]]
            if name.startswith('leg_') and name.endswith('_upper'):
                v, off, chain = self.markers[name[:-6]]
                points = s.pivot[list(chain)]
                lift, sweep = tread(t-off) if clip == 'chase' else (0., 0.)
                toe = -12*lift/.10
                target = s.xyz[v] + [0., lift-s.xyz[v, 1], sweep]
                if clip == 'death':
                    # The stifle gives way and the pad slides out from under
                    # the belly. A leg isn't welded to the rolling mantle.
                    side = np.sign(p[0])
                    target += np.array([.16*side, 0., .12])*ease(t)
                ankle = target - rotation(toe)@(s.xyz[v]-points[2])
                hip = transform(parent, p) + [0., 0., .28*sweep]
                solved.update(zip(chain, solve_chain(points, hip, ankle, rotation(toe), planted=True)))
            if clip == 'stroke' and self.active_chain and j == self.active_chain[0]:
                solved.update(zip(self.active_chain, self.stroke_arm(t, parent)))
            if j in solved:
                matrices.append(solved[j])
                continue
            linear, at = np.eye(3), p.copy()
            if name == 'mantle':
                # Shorten the vertical axis but redistribute its volume into
                # both flanks. Move the belt, not the sole or physics origin.
                linear = mantle_linear(load, swell, pitch, yaw, roll)
                at += [0., y, z]
            elif name == 'jaw':
                linear = rotation(jaw)
                at[1:] += .56*self.closure_glide*bite_load
            elif name == 'crown':
                linear = rotation(crown, -.25*yaw, -.20*roll)
                at[1:] -= .44*self.closure_glide*bite_load
            elif name == 'tongue':
                linear = rotation(-.25*jaw, .36*yaw, -.45*roll)
                at[2] -= max(0., -jaw)*.002
            elif name.startswith('sac_'):
                linear = np.diag([1.+swell, 1.+.8*swell, 1.+swell])
                at[1] += .035*swell
            elif j in self.arm_joints:
                linear = rotation(*self.arm(clip, t, *self.arm_joints[j]))
            matrices.append(parent @ bone(p, linear, at))
        posed = s.deform(matrices)
        if clip == 'death':
            # A loose carcass transfers its weight from toes to cheek/flank.
            # Seat the new contact on the floor; do not animate a sinking root.
            posed[:, 1] -= posed[:, 1].min()
        elif not self.markers:
            # Legless forms crawl on two broad, offset ventral muscle bands.
            # The low skin is pulled back beneath the advancing belt before
            # lifting and gathering. This is a metachronal sole, not a bob.
            w = 1.-ease(np.clip((s.xyz[:, 1]-.04)/(.36*self.rest_height), 0., 1.))
            # The leading jaw is hinged, not sewn to the creeping foot.
            w *= ease(np.clip((s.xyz[:, 2]+.33)/.19, 0., 1.))
            pad = s.xyz.astype(float)
            if clip == 'chase':
                off = .5*ease(np.clip((s.xyz[:, 0]+.15)/.30, 0., 1.))
                lift, sweep = tread(t-off)
                pad[:, 1] += .67*lift
                pad[:, 2] += sweep
            # Rock the forebody up when a landmark (chin/hook) takes weight;
            # the anchored rear pads remain on the floor. This is a jointed
            # support adjustment, not clipping individual vertices to Y=0.
            free = (1.-w) > .05
            rise = max(0., -np.min(posed[free, 1]+pad[free, 1]*w[free]/(1.-w[free])))
            require(rise < .23, f'forebody support correction too large: {rise:.3f}m')
            posed[:, 1] += rise
            posed += w[:, None]*(pad-posed)
        require(np.isfinite(posed).all() and np.array_equal(matrices[0], np.eye(4)),
                'non-finite pose or root drift')
        return posed


def phase_at(clip, i, count):
    if clip in ('idle', 'chase'):
        return i/count
    if clip == 'bite':
        return IMPACT*i/7 if i <= 7 else IMPACT+(1.-IMPACT)*(i-7)/4
    return i/(count-1)


def bounds(xyz):
    return {'min': xyz.min(axis=0).tolist(), 'max': xyz.max(axis=0).tolist()}


def stroke_record(motion, trajectory, phases, start):
    form = motion.form
    load, hit, recoil = BEATS[form]
    path = np.array(trajectory)
    before, contact, after = path[[load, hit, recoil]]
    edge = path[hit-2:hit+1]
    # Narrow-phase proof against the front lane, measured from decoded
    # surface vertices, NOT requested IK positions or proxy joint centres.
    # A stationary torso 1m ahead of the planted actor is within a .42m
    # radius at the committed sample. For the buck allow physics' .18m slide.
    offset = np.array([0., 1.-(.18 if form == 0 else 0.)])
    distance = float(np.linalg.norm(contact[[0, 2]] + offset))
    label = FORM_NAMES[form]
    require(distance < .42 and .12 < contact[1] < 1.2,
            f'{label} stroke misses frontal torso: {contact}, distance {distance:.3f}m')
    require(np.linalg.norm(contact-before) > .25 and np.linalg.norm(after-contact) > .17,
            f'{label} stroke lacks load or recoil: {before}, {contact}, {after}')
    sweep = edge[-1]-edge[0]
    if form == 0:
        require(sweep[2] < -.10, f'buck lacks forward uncoil: {sweep}')
    elif form == 1:
        require(sweep[0] < -.22 and sweep[1] < -.10, f'sickle misses inward arc: {sweep}')
    elif form == 2:
        require(sweep[0] > .23 and abs(sweep[1]) < .12, f'rake misses lateral cut: {sweep}')
    else:
        require(sweep[1] < -.32, f'hammer misses descending arc: {sweep}')
    seconds = STROKE_SECONDS[form]
    return dict(name=STROKES[form], duration_s=seconds, load_frame=start+load,
                load_phase=phases[load], impact_phase=phases[hit], impact_frame=start+hit,
                impact_s=seconds*phases[hit], recoil_phase=phases[recoil], recoil_frame=start+recoil,
                active_joint='crown' if form == 0 else motion.skin.names[motion.active_chain[-1]],
                contact_vertex=motion.edge, contact_start_frame=start+hit-2,
                contact_path_m=edge.tolist(), front_target_error_xz_m=distance)


def bake(s, form):
    motion = Choreography(s, form)
    n = len(s.xyz)
    rows = (n+WIDTH-1)//WIDTH
    require([i for start, count in CLIPS.values() for i in range(start, start+count)] ==
            list(range(FRAMES)), 'VAT clips must fill consecutive slices exactly once')
    pixels = np.full((FRAMES, rows*WIDTH, 3), 128, dtype=np.uint8)
    clips = {}
    for clip, (start, count) in CLIPS.items():
        loop = clip in ('idle', 'chase')
        if loop:
            gap = np.max(np.abs(motion.pose(clip, 0.)-motion.pose(clip, 1.)))
            require(gap < 1e-6, f'{clip} cycle has {gap:.4f}m of drift')
        frame_bounds, phases, gape = [], [], []
        trajectory = []
        clearance = {k: 0. for k in motion.contacts}
        peak, slip = 0., 0.
        for i in range(count):
            t = phase_at(clip, i, count)
            posed = motion.pose(clip, t)
            delta = posed-s.xyz
            peak = max(peak, float(np.max(np.abs(delta))))
            require(peak <= 1., f'{FORM_NAMES[form]} {clip} frame {i}: VAT needs >1m: {peak}')
            texels = np.rint(delta*BYTES_PER_M) + 128.
            require(texels.min() >= 1 and texels.max() <= 255, 'VAT byte overflow')
            pixels[start+i, :n] = texels.astype(np.uint8)
            # Reconstruct from the stored bytes, not the pre-cast float array.
            decoded = s.xyz + (pixels[start+i, :n].astype(float)-128.)/BYTES_PER_M
            require(decoded[:, 1].min() >= -.0041,
                    f'{FORM_NAMES[form]} {clip} frame {i}: skin pierces the supporting plane')
            if clip == 'chase':
                for k, (sole, off) in motion.contacts.items():
                    q = (t-off) % 1.
                    if q <= DUTY:
                        target = s.xyz[sole] + [0., -s.xyz[sole, 1], STRIDE*(q-DUTY/2)]
                        slip = max(slip, float(np.linalg.norm(decoded[sole]-target)))
                    else:
                        clearance[k] = max(clearance[k], float(decoded[sole, 1]))
            if clip == 'stroke':
                trajectory.append(decoded[motion.edge])
                for sole, _ in motion.contacts.values():
                    target = s.xyz[sole].copy()
                    target[1] = 0.
                    slip = max(slip, float(np.linalg.norm(decoded[sole]-target)))
            if clip == 'bite':
                lower, upper = motion.incisors
                gape.append(float(decoded[upper, 1]-decoded[lower, 1]))
                trajectory.append(decoded[[lower, upper]])
            frame_bounds.append(bounds(decoded))
            phases.append(t)
        require(slip <= .015, f'{FORM_NAMES[form]} {clip} misses planted path by {slip:.4f}m')
        used = pixels[start:start+count, :n]
        info = {'start': start, 'count': count, 'loop': loop, 'phases': phases,
                'frame_bounds_m': frame_bounds, 'peak_offset_m': peak,
                'byte_min_xyz': used.min(axis=(0,1)).tolist(), 'byte_max_xyz': used.max(axis=(0,1)).tolist()}
        if clip == 'chase':
            require(min(clearance.values()) > .045, f'swing never leaves stance: {clearance}')
            info['swing_clearance_m'] = clearance
            info.update(stride_m=STRIDE, stance_fraction=DUTY, max_sole_error_m=slip,
                        foot_contacts={k: {'vertex': int(v), 'touchdown': off} for
                                       k, (v, off) in motion.contacts.items()})
        elif clip == 'bite':
            require(gape[6] > gape[3]+.12 and abs(gape[7]) < .035 and gape[9] > gape[7]+.10,
                    f'bite failed to open, close and recoil: {gape}')
            gap = trajectory[7][1]-trajectory[7][0]
            recoil = float(np.linalg.norm(trajectory[9].mean(axis=0)-trajectory[7].mean(axis=0)))
            require(np.linalg.norm(gap[1:]) < .030 and recoil > .085,
                    f'{FORM_NAMES[form]} bite misses sagittal occlusion or recoil: {gap}, {recoil}')
            info.update(impact_phase=phases[7], impact_frame=start+7, last_open_frame=start+6,
                        incisors=motion.incisors, signed_tooth_gap_y_m=gape,
                        contact_teeth_m=np.array(trajectory[6:8]).tolist(), recoil_travel_m=recoil)
        elif clip == 'stroke':
            info.update(stroke_record(motion, trajectory, phases, start), max_sole_error_m=slip)
            # A complete action, not half of an idle cycle or a held gore.
            neutral = pixels[CLIPS['bite'][0], :n].astype(int)
            require(np.max(np.abs(used[[0,-1]].astype(int)-neutral)) <= 1,
                    'stroke must leave and rejoin the ordinary grounded ready pose')
        elif clip == 'death':
            end = frame_bounds[-1]
            require(end['max'][1]-end['min'][1] < .90*motion.rest_height,
                    'carcass does not slump below its standing height')
        clips[clip] = info
    return pixels.reshape(FRAMES*rows, WIDTH, 3), clips


def glb(s, rows, form):
    """glTF 2.0 GLB, one identity node, one indexed CCW triangle primitive."""
    payload, views, accessors = bytearray(), [], []

    def add(array, dtype, component, shape, *, indices=False, normalized=False, extrema=False):
        array = np.ascontiguousarray(array, dtype=dtype)
        payload.extend(b'\0'*(-len(payload) % 4))
        view = len(views)
        views.append({'buffer': 0, 'byteOffset': len(payload), 'byteLength': array.nbytes,
                      'target': 34963 if indices else 34962})
        payload.extend(array.tobytes())
        acc = {'bufferView': view, 'componentType': component, 'count': len(array), 'type': shape}
        if extrema:
            acc.update(bounds(array))
        if normalized:
            acc['normalized'] = True
        accessors.append(acc)
        return len(accessors)-1

    vertex = np.arange(len(s.xyz))
    uv2 = np.column_stack(((vertex % WIDTH+.5)/WIDTH, (vertex//WIDTH+.5)/rows))
    # The swarm material owns sRGB pigment decoding; Godot imports raw vertex
    # channel values. Do not decode COLOR twice, or gamma-correct the sac mask.
    attributes = {'POSITION': add(s.xyz, '<f4', 5126, 'VEC3', extrema=True),
                  'NORMAL': add(s.normals, '<f4', 5126, 'VEC3'),
                  'TEXCOORD_0': add(s.uv, '<f4', 5126, 'VEC2'),
                  'TEXCOORD_1': add(uv2, '<f4', 5126, 'VEC2'),
                  'COLOR_0': add(np.rint(s.colors*255), 'u1', 5121, 'VEC4', normalized=True)}
    short = len(vertex) <= 65535   # reserve max component value (primitive restart)
    idx = add(s.faces.ravel(), '<u2' if short else '<u4', 5123 if short else 5125,
              'SCALAR', indices=True)
    name = 'BloodSpawn_'+FORM_NAMES[form]
    doc = {'asset': {'version': '2.0', 'generator': 'prepare_blood_spawn.py'},
           'scene': 0, 'scenes': [{'nodes': [0]}], 'nodes': [{'name': name, 'mesh': 0}],
           'meshes': [{'name': name, 'primitives': [{'mode': 4, 'attributes': attributes,
                                                     'indices': idx, 'material': 0}]}],
           'materials': [{'name': 'BloodHide', 'alphaMode': 'OPAQUE', 'doubleSided': False,
                          'pbrMetallicRoughness': {'metallicFactor': 0., 'roughnessFactor': .72}}],
           'accessors': accessors, 'bufferViews': views, 'buffers': [{'byteLength': len(payload)}]}
    text = json.dumps(doc, separators=(',', ':'), allow_nan=False).encode('utf8')
    text += b' '*(-len(text) % 4)
    payload.extend(b'\0'*(-len(payload) % 4))
    return (struct.pack('<4sII', b'glTF', 2, 28+len(text)+len(payload)) +
            struct.pack('<I4s', len(text), b'JSON') + text +
            struct.pack('<I4s', len(payload), b'BIN\0') + payload)


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def build(out):
    paint(out)
    with Image.open(out/'hide.png') as image:
        require(image.mode in ('RGB', 'RGBA') and image.size in ((1024, 512), (1024, 1024)),
                'unexpected hide atlas')
        if image.mode == 'RGBA':
            require(image.getchannel('A').getextrema() == (255, 255), 'translucent hide atlas')
        paint_size = list(image.size)
    manifest = {'version': 2, 'unit': 'metre', 'up': '+Y', 'forward': '-Z',
                'paint': {'file': 'hide.png', 'size': paint_size},
                'vat': {'width': WIDTH, 'frames': FRAMES, 'zero_byte': 128, 'bytes_per_m': BYTES_PER_M,
                        'row_origin': 'top', 'components': 'xyz', 'color_space': 'linear'},
                'stride_m': STRIDE, 'bite_impact_phase': IMPACT, 'forms': []}
    for form, name in enumerate(FORM_NAMES):
        s = Skin.load(sculpt(form), form)
        pixels, clips = bake(s, form)
        rows = len(pixels)//FRAMES
        mesh, poses = f'form_{form}.glb', f'poses_{form}.png'
        (out/mesh).write_bytes(glb(s, rows, form))
        # Pillow RGB PNG rows are top-first; no gAMA/sRGB/ICC transforms.
        Image.fromarray(pixels).save(out/poses)
        extremes = [corner for info in clips.values() for fb in info['frame_bounds_m']
                    for corner in (fb['min'], fb['max'])]
        record = {'id': form, 'name': name, 'mesh': mesh, 'poses': poses, 'rows_per_pose': rows,
                  'vertices': len(s.xyz), 'triangles': len(s.faces), 'joints': s.names,
                  'rest_bounds_m': bounds(s.xyz), 'animated_bounds_m': bounds(np.array(extremes)),
                  'clips': clips}
        manifest['forms'].append(record)
    manifest['source_sha256'] = {f: digest(TOOLS/f) for f in
                                 ('prepare_blood_spawn.py', 'blood_spawn_sculpt.py', 'blood_spawn_paint.py')}
    manifest['asset_sha256'] = {p.name: digest(p) for p in sorted(out.iterdir())}
    (out/'blood_spawn.json').write_text(json.dumps(manifest, indent=2, allow_nan=False)+'\n', encoding='utf8')


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    # Stage under an ignored directory: a failed pose bake must not overwrite
    # good runtime assets or start an editor import of a half-written GLB.
    with TemporaryDirectory(dir=TOOLS) as temp:
        staged = Path(temp)     # tools/.gdignore
        build(staged)
        for path in sorted(staged.iterdir(), key=lambda p: p.suffix == '.json'):
            path.replace(OUTPUT/path.name)
    print(f'Prepared {len(FORM_NAMES)} Blood Spawn forms and {FRAMES} poses per form in {OUTPUT}')


if __name__ == '__main__':
    main()
