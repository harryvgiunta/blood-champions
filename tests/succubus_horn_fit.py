"""Check both shipped heads, not the construction guides. Run with NumPy:
python tests/succubus_horn_fit.py
"""
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from glb_animation_merge import read_glb
from prepare_warband_looks import accessor_data


def height_at(triangles, x, z):
    """Highest skin triangle at a root vertex, independent of hair and UVs."""
    a = triangles[:, 0]
    u, v = triangles[:, 1] - a, triangles[:, 2] - a
    det = u[:, 0] * v[:, 2] - u[:, 2] * v[:, 0]
    det[abs(det) < 1.e-12] = np.nan
    dx, dz = x - a[:, 0], z - a[:, 2]
    s = (dx * v[:, 2] - dz * v[:, 0]) / det
    t = (dz * u[:, 0] - dx * u[:, 2]) / det
    inside = (s >= -1.e-6) & (t >= -1.e-6) & (s + t <= 1.000001)
    return (a[:, 1] + u[:, 1] * s + v[:, 1] * t)[inside].max(initial=-np.inf)


class HornFit(unittest.TestCase):
    def test_both_roots_are_seated_and_follow_the_skull(self):
        devils = ROOT / 'assets/characters/devils'
        for path in (devils / 'ironwood_succubus.glb', devils / 'fitted/ironwood_devil_succubus.glb'):
            doc, raw = read_glb(path)
            parts = {doc['materials'][p['material']]['name']: p for p in doc['meshes'][0]['primitives']}
            head = [doc['nodes'][j]['name'] for j in doc['skins'][0]['joints']].index('Head')

            def attr(surface, key):
                return accessor_data(doc, raw, parts[surface + '_Succubus']['attributes'][key])

            skin = attr('Skin', 'POSITION').astype(float)
            top = skin[:, 1].max()
            face = accessor_data(doc, raw, parts['Skin_Succubus']['indices']).reshape(-1, 3)
            crown = skin[face[skin[face, 1].min(1) > top - .085]]
            horn = attr('Horn', 'POSITION')
            on_head = horn[:, 1] > top - .07
            for part, mask in [('Skin', skin[:, 1] > top - .07), ('Horn', on_head),
                               ('Groom', attr('Groom', 'POSITION')[:, 1] > top - .07)]:
                influence = (attr(part, 'WEIGHTS_0') * (attr(part, 'JOINTS_0') == head)).sum(1)
                self.assertTrue(np.all(influence[mask] > .999), f'{path.name}: {part} can drift off the head')
            for sign in (-1, 1):
                with self.subTest(asset=path.name, side=sign):
                    mask = on_head & (sign * horn[:, 0] > 0)
                    side = horn[mask]
                    self.assertGreater(side[:, 1].max(), top + .10, 'horn missing or buried')
                    # Inspect the complete first ring (not just its centre). A
                    # broad flat disc can hover on one side yet touch on the other.
                    v = attr('Horn', 'TEXCOORD_0')[mask, 1]
                    rings = [side[v == t] for t in np.unique(v)]
                    root = min((r for r in rings if np.ptp(r, axis=0).max() > .01),
                               key=lambda r: r[:, 1].mean())
                    depths = [height_at(crown, x, z) - y for x, y, z in root]
                    self.assertGreater(min(depths), .003, 'exposed base outside the actual skull')
                    self.assertLess(max(depths), .06, 'root buried too far into face')
                    self.assertGreater((sign * side[:, 0]).min(), .009, 'horn crosses the part')
                    print(path.name, sign, 'minimum cap cover: %.2f mm' % (min(depths) * 1000))


if __name__ == '__main__':
    unittest.main()
