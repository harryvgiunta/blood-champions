"""Physical checks on the shipped GLBs, not on the beard builder's own samples.

After generating the groom: python tests/warband_facial_groom_fit.py
"""
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from prepare_warband_looks import FACES_GLB, HAIR_GLB, Head, accessor_data, read_glb


def surfaces(path):
    doc, blob = read_glb(path)
    result = {}
    for node in doc['nodes']:
        if 'mesh' not in node:
            continue
        prim = doc['meshes'][node['mesh']]['primitives'][0]
        pos = accessor_data(doc, blob, prim['attributes']['POSITION']).astype(np.float64)
        tri = accessor_data(doc, blob, prim['indices']).reshape(-1, 3)
        result[node['name']] = pos[tri]
    return result


def front_sample(tris, xy):
    """Orthographic +Z visible depth, with triangle identity to track a landmark."""
    a = tris[:, 0]
    b, c = tris[:, 1] - a, tris[:, 2] - a
    det = b[:, 0] * c[:, 1] - b[:, 1] * c[:, 0]
    det = np.where(abs(det) > 1e-14, det, np.nan)
    x, y = (xy - a[:, :2]).T
    u = (x * c[:, 1] - y * c[:, 0]) / det
    v = (b[:, 0] * y - b[:, 1] * x) / det
    z = np.where((u >= -1e-7) & (v >= -1e-7) & (u + v <= 1 + 1e-7),
                 a[:, 2] + u * b[:, 2] + v * c[:, 2], -np.inf)
    i = int(z.argmax())
    return z[i], i, np.array([1 - u[i] - v[i], u[i], v[i]])


class FacialGroomFit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        part = Head().part['head']
        cls.neutral = part['position'][part['indices'].reshape(-1, 3)]
        cls.faces = surfaces(FACES_GLB)
        cls.hair = surfaces(HAIR_GLB)

    def landmark(self, face, x, y):
        depth, i, w = front_sample(self.neutral, [x, y])
        self.assertTrue(np.isfinite(depth), 'Reference point must hit the Ranger')
        return w @ face[i]

    def test_bare_features_and_seated_stubble_on_all_eight_faces(self):
        for n in range(1, 9):
            face = self.faces[f'Face{n}_Skin']
            for name in ('Moustache', 'Stubble', 'Chinstrap', 'Full'):
                with self.subTest(face=n, style=name):
                    beard = self.hair[f'Beard_{name}_Face{n}']
                    # Nose tip, forehead, upper/lower lip lobes and commissures.
                    for x, y in [(0, 1.650), (.009, 1.710), (-.005, 1.627),
                                 (.009, 1.6145), (-.021, 1.621), (.021, 1.621)]:
                        p = self.landmark(face, x, y)
                        z, _, _ = front_sample(beard, p[:2])
                        self.assertLess(z, p[2], f'hair occludes bare feature at {p}')
                    if name == 'Stubble':
                        # Compare the short-cut surface against the *warped* chin,
                        # where using the neutral head can leave a face-sized gap.
                        gaps = []
                        for x in [-.013, -.006, .007, .014]:
                            for y in [1.595, 1.599, 1.602]:
                                p = self.landmark(face, x, y)
                                z, _, _ = front_sample(beard, p[:2])
                                gaps.append(z - p[2])
                        self.assertGreater(min(gaps), -.0008, 'stubble lost inside chin')
                        self.assertLess(max(gaps), .004, 'stubble floating off chin')
                    if name == 'Moustache':
                        # Solid positive contacts either side of the philtrum.
                        for x in [-.009, .009]:
                            p = self.landmark(face, x, 1.634)
                            z, _, _ = front_sample(beard, p[:2])
                            self.assertGreater(z, p[2])
                            self.assertLess(z - p[2], .008)

    def test_full_grows_below_chin_silhouette_not_onto_throat(self):
        for n in range(1, 9):
            lows = {}
            for name in ('Full', 'Stubble'):
                pts = self.hair[f'Beard_{name}_Face{n}'].reshape(-1, 3)
                chin = pts[(abs(pts[:, 0]) < .018) & (pts[:, 2] > .036)]
                lows[name] = chin[:, 1].min()
                neck = pts[(pts[:, 2] < .025) & (pts[:, 1] < 1.579)]
                self.assertEqual(len(neck), 0, f'{name} reaches throat on face {n}')
            self.assertGreater(lows['Stubble'] - lows['Full'], .006,
                               f'Full has no independent chin silhouette on face {n}')


if __name__ == '__main__':
    unittest.main()
