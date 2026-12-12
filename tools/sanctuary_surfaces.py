"""python tools/sanctuary_surfaces.py — linear mask maps, not lit colour.

Inlay RGB: gilding, molten core and obsidian recess. The floor reads one
112 m square impression in the same XZ frame as the altar and its bridges.
Magma RGB: cooled rafts, flow and fine scoria. All three channels tile.
"""
from math import cos, pi, sin, tau
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from world_textures import fbm, stretch, to_image

OUT = Path(__file__).resolve().parents[1] / 'assets/world/sanctuary'
GOLD = (255, 0, 0)
FIRE = (255, 255, 0)
DARK = (0, 0, 255)


def pavement():
    # Rasterise at double resolution; even fine wires keep their coverage in
    # the lower mips seen from the shoulder camera.
    n = 4096
    k = n / 112
    plate = Image.new('RGB', (n, n))
    ink = ImageDraw.Draw(plate)

    def point(x, z):
        return round(n/2 + k*x), round(n/2 + k*z)

    def stroke(points, width, color=GOLD):
        ink.line([point(*p) for p in points], color, round(width*k), joint='curve')

    def band(x, z, r, width, color=GOLD):
        ink.ellipse([point(x-r, z-r), point(x+r, z+r)], outline=color, width=round(width*k))

    def lozenge(x, z, a, r, color):
        ink.polygon([point(x + r*sin(a+t)*s, z - r*cos(a+t)*s)
                     for t,s in [(0,1), (pi/2,.61), (pi,1), (1.5*pi,.61)]], color)

    def seal(x, z, radius, rays):
        for scale, width, color in [(1,1,DARK), (1,.055,GOLD), (.9,.022,GOLD), (.64,.06,GOLD),
                                    (.55,.04,FIRE), (.32,.035,GOLD)]:
            band(x, z, radius*scale, radius*width, color)
        for i in range(rays):
            a = tau*i/rays
            lozenge(x + sin(a)*radius*.76, z - cos(a)*radius*.76, a, radius*.115,
                    FIRE if i % 3 == 0 else GOLD)
        for i in range(4):
            a = i*pi/2
            lozenge(x+sin(a)*radius*.2, z-cos(a)*radius*.2, a, radius*.29, GOLD)
        lozenge(x, z, 0, radius*.18, FIRE)

    # Narrow processional bands are inset, not screen-space decals.
    for x, z, dx, dz, length in [(0, 12, 0, 1, 43), (0, -15, 0, -1, 34),
                                  (-18, -7.6, -1, 0, 31), (18, -7.6, 1, 0, 32)]:
        def along(u, v):
            return x + u*dx - v*dz, z + u*dz + v*dx
        for sign in (-1, 1):
            for off, w, c in [(2.69,.94,DARK), (2.34,.055,GOLD), (2.43,.09,GOLD),
                              (2.86,.055,FIRE), (3,.1,GOLD)]:
                stroke([along(0, sign*off), along(length, sign*off)], w, c)
            for j in range(0, length*2):
                lozenge(*along(j/2, sign*2.66), 0, .15, GOLD)
            for j in range(0, length, 4):
                stroke([along(j+1, sign*1.96), along(j, sign*2.64), along(j+1, sign*3.31)], .105)
                lozenge(*along(j, sign*2.64), 0, .37, DARK)
                lozenge(*along(j, sign*2.64), 0, .21, FIRE)
    for x,z,r in [(-39,-7.6,6), (39,-7.6,5), (0,-40,7), (0,48,4.9), (0,24,1.9), (0,36,2.35)]:
        seal(x, z, r, 36)
    # Gold within gold: the five strokes cross through a circular inscription.
    for r, w, c in [(11.3,11.3,DARK), (11.2,.19,GOLD), (10.83,.08,FIRE), (10.62,.07,GOLD),
                    (9.27,.08,GOLD), (9.05,.12,GOLD), (8.57,.06,GOLD), (6.45,.14,GOLD)]:
        band(0, 0, r, w, c)
    for i in range(60):
        a = i*tau/60
        def radial(t, d):
            return sin(a+t)*d, -cos(a+t)*d
        stroke([radial(0,9.46), radial(0,10.39)], .092)
        for s in (-1,1):
            h = 9.62+.48*((i+s)%3)/2
            stroke([radial(s*.03,h+.23), radial(0,h), radial(-s*.022,h-.12)], .085)
    tips = [(20.2*sin(i*tau/5), -20.2*cos(i*tau/5)) for i in range(5)]
    for i, tip in enumerate(tips):
        for w,c in [(1.44,DARK), (1.12,GOLD), (.87,DARK), (.51,GOLD), (.26,FIRE)]:
            stroke([tip, tips[(i+2)%5]], w, c)
    for x,z in tips:
        seal(x,z,1.42,15)
    seal(0,0,5.7,45)
    band(0,0,3.29,3.29,DARK)
    # Mirrored horned reliquary mask in the central boss station.
    for side in (-1,1):
        for coords,c in [([(0,-.6),(.98,-1.22),(1.41,-.9),(2,-1.3),(1.79,-2.22),
                            (2.56,-1.27),(2.13,-.21),(1.21,.32),(1.38,.96),(.51,1.41),
                            (.34,2.2),(0,2.52)],GOLD),
                         ([(.14,.68),(.5,-.18),(1.52,-.43),(.98,.61)],DARK),
                         ([(.41,.42),(.63,.07),(1.19,-.13),(.8,.39)],FIRE),
                         ([(0,1.19),(.15,1.68),(0,2.56)],DARK)]:
            ink.polygon([point(side*x,z) for x,z in coords], c)
    lozenge(0,-1.48,0,1.11,FIRE)
    plate.resize((2048,2048), Image.Resampling.LANCZOS).save(OUT / 'inlay.png')


def magma():
    # Distort a periodic Voronoi field before opening up the seams between
    # neighbouring rafts. A second travelling sample breaks the repeating tile.
    n = 512
    def noise(cells, seed):
        return fbm(n,n,cells,cells,seed, octaves=6, persistence=.59)
    y,x = np.mgrid[:n,:n].astype(np.float32) * (9/n)
    x += (noise(6,751)-.5)*1.8
    y += (noise(6,843)-.5)*1.8
    sites = np.random.default_rng(551).uniform(.12,.88,(9,9,2)).astype(np.float32)
    d1 = np.full_like(x, 4)
    d2 = d1.copy()
    for i in range(-1,2):
        for j in range(-1,2):
            u,v = np.floor(x)+i, np.floor(y)+j
            jitter = sites[u.astype(int)%9, v.astype(int)%9]
            d = np.hypot(u+jitter[:,:,0]-x, v+jitter[:,:,1]-y)
            d2 = np.minimum(d2, np.maximum(d1,d))
            d1 = np.minimum(d1,d)
    seams = np.exp(-4.7*(d2-d1))
    to_image(np.dstack((seams, stretch(noise(4,177)), stretch(noise(23,991))))).save(OUT / 'magma.png')


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    pavement()
    magma()
