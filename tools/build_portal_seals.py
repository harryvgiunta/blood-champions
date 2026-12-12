"""Forge all the portal seals with Blender 5.1. Run python tools/build_portal_seals.py.
Requires NumPy & Pillow; IRONWOOD_BLENDER overrides the managed Blender path.
All art is original. No external sources or prior bakes are required.
"""
import json
import math
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from build_gate_assets import blender_path
from prepare_vfx_noise import fractal

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / '.runtime' / 'portal-forge'
OUT = ROOT / 'assets' / 'props' / 'gates'
SEED = 437110


def field(n):
    return np.meshgrid(*[(np.arange(n, dtype=float) + .5) / n] * 2)


def byte(data):
    return (np.clip(data, 0, 1) * 255 + .5).astype(np.uint8)


def paint(work):
    # Die stock in four finishes. All cut faces on an emblem share a projection
    # through this stock, so veins run across neighbouring facets, not per triangle.
    n = 512
    x, y = field(n)
    rng = np.random.default_rng(SEED)
    tarnish = fractal(x, y, SEED, 6, 6)
    hammer = fractal(x, y, SEED + 1, 22, 4, True)
    grain = rng.normal(size=x.shape)
    scratch = Image.new('L', (n, n))
    pen = ImageDraw.Draw(scratch)
    for _ in range(2400):
        a, b = rng.random(2) * n
        angle = rng.normal(-.65, .35) if rng.random() < .75 else rng.normal(.85, .3)
        r = rng.exponential(11)
        pen.line((a, b, a + r*math.cos(angle), b + r*math.sin(angle)), fill=int(rng.uniform(25, 230)))
    cuts = np.asarray(scratch.filter(ImageFilter.GaussianBlur(.52))) / 255
    # Double-line engine turning cut into the silver and gilt. Crystal has
    # fracture planes instead; both affect relief and roughness as well as pigment.
    wave = np.cos(85*x + 2.3*np.sin(41*y)) + np.cos(91*y - 2*np.sin(32*x))
    chase = np.exp(-150*(np.abs(wave) - .35)**2)
    vein = np.exp(-3700*(tarnish - .53)**2)
    tiles = {key: Image.new('RGB', (2*n, 2*n)) for key in ('albedo','normal','orm')}
    for i, (colour, roughness, metal) in enumerate([
            ((231, 232, 224), .29, .72), ((248, 178, 75), .25, .88),
            ((61, 73, 97), .41, .77), ((145, 220, 254), .19, .04)]):
        crystal = i == 3
        engraving = vein if crystal else chase
        pits = np.maximum(0, hammer - .56) * 2.2
        wear = .55*cuts + .28*pits + .37*engraving
        shade = (.93 + .56*(tarnish - .5) - .5*wear + .026*grain) if not crystal else .42 + .78*hammer + .29*vein
        paint_rgb = shade[..., None] * np.array(colour) / 255
        # Image rows go down, UV V goes up: -dh/du, +dh/drow, +Z.
        height = (.31*hammer + .13*tarnish - wear + .018*grain) * (.35 if crystal else .72)
        dy, dx = np.gradient(height)
        normal = np.stack((-dx, dy, np.ones_like(x)), axis=2)
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        orm = np.stack((1 - .28*wear, roughness + .34*wear + .16*(tarnish-.5),
                        metal * (1 - .17*wear)), axis=2)
        for name, data in zip(tiles, (paint_rgb, normal*.5 + .5, orm)):
            tiles[name].paste(Image.fromarray(byte(data)), (n*(i%2), n*(1-i//2)))
    for name, image in tiles.items():
        image.save(work / f'seal_{name}.png')


def discharge(n, rng):
    # Branched filament field, supersampled. The portal reveals only a moving
    # sector at a time; keep both the narrow channel and its diffuse ion glow.
    side = n * 3
    mask = Image.new('L', (side, side))
    pen = ImageDraw.Draw(mask)

    def arc(a, b, width, power):
        path = [a, b]
        for _ in range(6):
            more = [path[0]]
            for u, v in zip(path, path[1:]):
                jitter = (v-u)[::-1] * (-1,1) * rng.normal(0, .21)
                more.extend([.5*(u+v) + jitter, v])
            path = more
        if width > 1:
            for i in rng.integers(6, 52, 6):
                arc(path[i], path[i] + (b-a)*.17 + rng.normal(0, side*.047, 2), 1, int(power*.64))
        pen.line([tuple(p) for p in path], fill=power, width=width)

    for i in range(7):
        a = i * math.tau / 7
        b = a + rng.uniform(-.48, .48)
        start = .5 + np.array([math.cos(a), math.sin(a)]) * rng.uniform(.17, .27)
        end = .5 + np.array([math.cos(b), math.sin(b)]) * .46
        arc(start*side, end*side, 4, 240)
    mask = mask.resize((n,n), Image.Resampling.LANCZOS)
    return sum(w * np.asarray(mask.filter(ImageFilter.GaussianBlur(r))) / 255
               for w, r in [(1, 0), (1.35, 2), (2.2, 10)])


def storm():
    n = 768
    rng = np.random.default_rng(SEED + 2)
    x, y = field(n)
    u = x + .14*fractal(x, y, SEED+3, 3, 5)
    v = y + .16*fractal(x, y, SEED+4, 4, 5)
    billow = fractal(u, v, SEED+5, 5, 7)
    flecks = fractal(u, v, SEED+6, 9, 6, True)
    density = .55 + 1.86*(billow-.5) + .65*(flecks-.55)
    # Multi-scale forward differences approximate how much of the leading
    # edge of each billow is exposed; the actual lighting moves in the shader.
    lip = .5 + sum((density - np.roll(density, (i, i//2), (0,1))) * w
                    for i, w in [(2, .88), (6, .62), (15, .42), (34, .29)])
    stars = Image.new('L', (n,n))
    pen = ImageDraw.Draw(stars)
    for _ in range(750):
        a,b = rng.integers(4, n-4, 2)
        r = int(rng.choice([0,0,0,1,2]))
        pen.rectangle((a-r,b-r,a+r,b+r), int(rng.integers(115,255)))
    dust = np.asarray(stars.filter(ImageFilter.GaussianBlur(.74))) / 255
    Image.fromarray(byte(np.stack((density, lip, dust, discharge(n,rng)), axis=2))).save(OUT/'portal_tempest.png')


if __name__ == '__main__':
    WORK.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    paint(WORK)
    storm()
    subprocess.run([str(blender_path()), '--background', '--factory-startup', '--python-exit-code', '1',
                    '--python', str(ROOT/'tools'/'prepare_portal_seals.py'), '--', str(OUT), str(WORK), str(SEED)],
                   check=True, cwd=ROOT)
    report = json.loads((OUT/'portal_seals.json').read_text(encoding='utf-8'))
    print('Portal seals:', len(report['seals']), 'meshes,', report['triangles'], 'triangles,', report['bytes'], 'bytes')
