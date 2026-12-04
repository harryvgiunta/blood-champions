"""The sixteen pigment/metal fields of the field relics. No sampled images.

Painted in tile space, not world lighting. A second bake differentiates the
same tooling heights for OpenGL tangent normals; ORM green/blue distinguish
waxed timber, hot glass, wet stone, burnished relief and oxidised metal.
"""
from io import BytesIO
from math import tau

import numpy as np
from PIL import Image

# low pigment, high pigment, roughness, metallic, family
FIELDS = {
    'stave':   ('49261c', 'b67244', .73, 0, 'grain'),
    'soot':    ('221e23', '55433c', .95, 0, 'char'),
    'iron':    ('383943', '958372', .48, .69, 'metal'),
    'brass':   ('69472f', 'e0ae62', .43, .70, 'metal'),
    'coin':    ('aa692b', 'ffda79', .33, .76, 'metal'),
    'ivory':   ('947764', 'f1d7a8', .72, 0, 'stone'),
    'rose':    ('60323b', 'bb796e', .69, 0, 'stone'),
    'jade':    ('2f5958', '91b8a1', .60, 0, 'stone'),
    'basalt':  ('30283b', '77687e', .85, 0, 'stone'),
    'silver':  ('55505f', 'ccc2b7', .39, .66, 'metal'),
    'ichor':   ('7a0e2e', 'e33748', .19, .04, 'water'),
    'spring':  ('11878c', '7be3d9', .18, .03, 'water'),
    'violet':  ('593584', 'c58df4', .28, .10, 'quartz'),
    'ember':   ('d63c21', 'ffc373', .48, 0, 'quartz'),
    'leather': ('382623', '926549', .83, 0, 'hide'),
    'void':    ('100d25', '483365', .26, .05, 'quartz'),
}
SIZE = 1024
TILE = SIZE // 4
GUTTER = 8


def _rgb(h):
    return np.array(tuple(bytes.fromhex(h)), dtype=float)


def atlas():
    rng = np.random.default_rng(754310)
    n = TILE - GUTTER * 2
    y, x = (np.indices((n, n)) + .5) / n
    result = [np.empty((SIZE, SIZE, 3), np.uint8) for _ in range(3)]
    for i, (low, high, rough, metal, family) in enumerate(FIELDS.values()):
        def grain(k):
            grid = Image.fromarray(rng.random((k, k)).astype('float32'))
            return np.asarray(grid.resize((n, n), Image.Resampling.BICUBIC)) - .5

        cloud, mottle, pits = grain(6), grain(22), grain(85)
        dust = rng.random((n, n)) - .5
        patina = np.zeros_like(x)
        if family in ('grain', 'char'):
            # Annual rings split around a knot; latewood and pores follow it.
            knot = np.exp(-((x-.63)**2*90+(y-.36)**2*28))
            flow = x + .075*knot + .023*np.sin(tau*y*1.4) + .008*cloud
            late = (.5 + .5*np.cos(tau*(flow*15 + .28*np.sin(tau*flow*4))))**5
            pores = np.maximum(0, np.sin(tau*flow*84))**8 * (mottle > .04)
            val = .74 - .42*late - .18*pores + .21*cloud + .16*mottle
            height = .55*val - .22*late + .08*dust
            if family == 'char':
                val *= .59
        elif family == 'metal':
            # Broad hammer scallops, thin intersecting file passes and verdigris.
            val = .69 + .21*cloud + .19*mottle + .12*pits
            patina = np.clip((-cloud-mottle-.12)*1.7, 0, .67)
            tooling = np.zeros_like(x)
            for _ in range(48):
                cx, cy = rng.random(2)
                length = rng.uniform(.025, .22)
                line = abs(y-cy-rng.uniform(-.65, .65)*(x-cx))
                tooling += np.maximum(0, 1-line/.004) * np.maximum(0, 1-abs(x-cx)/length)
            val -= tooling*.36 + patina*.50
            height = .27*mottle + .12*pits - tooling*.45
        elif family == 'stone':
            # Mineral beds and branching pale inclusions, darker chisel pinholes.
            beds = y*2.6+x*.72 + cloud*.21 + .095*np.sin(x*13 + y*4)
            vein = np.exp(-abs(np.sin(tau*beds))*15)
            twin = np.exp(-abs(np.sin(tau*(beds*1.81 + .20*mottle)))*19)
            val = .52 + cloud*.29 + mottle*.28 + pits*.20 + .29*vein + .16*twin
            val -= np.maximum(0, -pits*2.9-.75)*.36
            height = .32*pits + .16*mottle + .09*dust + vein*.12
        elif family == 'water':
            r = np.sqrt(((x-.46)*1.12)**2 + (y-.53)**2)
            flow = r*9 + .19*np.sin(8*y+4*x) + .12*cloud
            crest = (.5 + .5*np.cos(flow*tau))**8
            val = .37 + .37*crest + .18*cloud + .12*np.sin(flow*2.1)
            height = .29*np.sin(flow*tau)+.13*cloud
        elif family == 'quartz':
            seams = np.exp(-abs(np.sin(tau*(x*3.1-y*1.7+cloud*.23)))*14)
            val = .29 + .38*(.5+cloud) + .30*seams + .16*mottle
            height = .20*cloud + .13*seams
        else:
            creases = np.abs(np.sin(tau*(x*12 + .6*np.sin(y*7) + .45*mottle)))**.3
            val = .28 + .30*creases + .22*cloud + .19*pits
            height = .36*creases + .23*pits
        val = np.clip(val + dust*.035, 0, 1)[..., None]
        color = _rgb(low) + val*(_rgb(high)-_rgb(low))
        if i in (3, 4):
            color = color * (1-patina[..., None]*.37) + _rgb('57796b')*patina[..., None]*.37
        dy, dx = np.gradient(height)
        # Top-left image origin; tangent +V (glTF) follows the image's +y.
        xyz = np.stack((-dx*2.3, -dy*2.3, np.ones_like(x)), axis=-1)
        xyz /= np.linalg.norm(xyz, axis=2, keepdims=True)
        orm = 255*np.stack((np.ones_like(x), np.clip(rough + .13*pits + .17*patina, .07, 1),
                            metal*(1-.62*patina)), axis=-1)
        tx, ty = (i%4)*TILE, (i//4)*TILE
        for dest, layer in zip(result, (color, orm, (xyz*.5+.5)*255)):
            dest[ty:ty+TILE, tx:tx+TILE] = np.pad(np.clip(layer, 0, 255).astype('uint8'),
                ((GUTTER, GUTTER), (GUTTER, GUTTER), (0, 0)), mode='edge')
    blobs = []
    for image in result:
        buf = BytesIO()
        Image.fromarray(image).save(buf, format='PNG', compress_level=9)
        blobs.append(buf.getvalue())
    return blobs
