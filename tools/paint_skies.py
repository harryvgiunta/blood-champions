"""Paint the three outdoor skies: python tools/paint_skies.py (NumPy + Pillow).

Angles are degrees: azimuth 0 faces Godot -Z, increasing towards +X. Each
PNG embeds the world-space vector *toward* its luminary (unrotated sky).
Original artwork; code license: PolyForm Noncommercial 1.0.0 (LICENSE.md §2).
"""
from pathlib import Path

import numpy as np
from PIL import Image, PngImagePlugin

OUT = Path(__file__).resolve().parents[1] / "assets/world/skies"
W, H = 2048, 1024
AZ = ((np.arange(W, dtype='f') + .5) * 360 / W)[None, :]
EL = (90 - (np.arange(H, dtype='f') + .5) * 180 / H)[:, None]

# Zenith, lower vault, horizon, aureole, cloud shadow, light, lining,
# then three receding land pigments and the nadir. All are display colours.
PLATES = {
    'hearthstead': (1749, -123, 43, 1.32,
        '1254ad 36b3ed ccf5ef ffe6a2 95bddf fffaf0 fffff3 78abc4 51879d 366e79 294759',
        # A clear window over the southern pass. Towers of cloud over the
        # trading halls, their wind-sheared bases below the afternoon sun.
        [(-46,20,26,5,.07),(-49,28,13,11,-.09),(-25,19,10,5,.16),
         (17,25,24,6,.08),(36,32,16,13,.17),(59,24,24,7,-.19),
         (86,14,13,5,-.08),(101,19,18,12,.16),(111,32,11,9,.18),
         (147,15,22,6,.09),(159,23,9,10,-.02),(193,28,18,7,-.1),
         (203,36,15,12,.02),(228,23,19,6,-.19),(273,14,16,6,.11),
         (287,24,12,11,-.14),(324,52,20,4,.23)]),
    'briarwood': (6037, 22, 19, 3.0,
        '183b56 527c8a c3bd95 e9ce92 455766 94a9aa e1d8a4 848e89 536f73 34575b 263e44',
        [(-41,38,27,11,-.32),(-22,28,26,7,-.24),(-6,22,12,4,-.27),(50,14,24,3,.12),
         (78,22,17,8,.21),(90,28,19,9,.3),(154,42,41,5,-.24),(193,16,25,5,-.13),
         (223,21,19,6,.29),(264,31,31,7,-.18),(276,26,20,6,.19)]),
    'blood_pit': (9213, -13, 15, 3.25,
        '352d48 986075 e9a171 ff9455 543d51 c58176 ffb372 ae7876 814f60 593b50 392f40',
        [(-54,22,26,10,-.16),(-38,19,16,6,-.14),(19,27,36,5,.21),(40,36,24,10,.22),
         (84,43,38,4,.12),(138,17,31,6,-.09),(148,23,19,9,.14),(201,35,43,5,.26),
         (233,16,30,6,.17),(255,23,21,9,.25),(301,41,21,4,-.29)])}


def sat(x):
    return np.clip(x, 0, 1)


def smooth(x):
    x = sat(x)
    return x*x*(3-2*x)


def mix(a, b, t):
    return a + (b-a)*np.asarray(t)[..., None]


def delta(x):
    return (x+180) % 360 - 180


def grain(seed, cells, height, x=AZ, y=EL):
    """Smooth lattice wash, periodic in azimuth, independent of evaluation order."""
    rng = np.random.Generator(np.random.PCG64(seed))
    tile = rng.uniform(-1, 1, (97, cells)).astype('f')
    u, v = x*(cells/360), y/height
    i, j = np.floor(u).astype('i'), np.floor(v).astype('i')
    s, t = smooth(u-i), smooth(v-j)
    i, j = i % cells, j % 97
    k, m = (i+1) % cells, (j+1) % 97
    return ((1-t)*((1-s)*tile[j,i]+s*tile[j,k]) + t*((1-s)*tile[m,i]+s*tile[m,k])).astype('f')


def cloud_paint(image, seed, az, alt, knots, pigments):
    """Paint past the contour into the mass: a broken lit lip, large billows,
    and long thin brush marks on the flattened underside. No tiled cloud stamps.
    """
    shadow, light, rim = pigments
    wind = grain(seed, 14, 12)
    x = AZ + 4*wind + 1.7*grain(seed+1, 31, 5)
    y = EL + 2.4*grain(seed+2, 19, 7) + .9*grain(seed+3, 53, 3.5)
    rolls = grain(seed+4, 37, 5, x, y)
    chips = grain(seed+5, 108, 2.1, x, y)
    bristle = grain(seed+6, 221, .85, x, y)
    # Separate high, translucent mares' tails, swept round the thick cloud heads.
    veil = grain(seed+7, 8, 5, x, y + 8*wind + .6*rolls)
    threads = grain(seed+8, 14, 1.2, x, y + 8*wind + .7*rolls)
    image = mix(image, rim, .22*smooth((veil+.05)*1.5)*(.65+.35*threads)*
                smooth((EL-8)/17)*smooth((78-EL)/26))
    mass = np.full((H,W), -2, dtype='f')
    for bearing, level, w, h, tilt in knots:
        dx = delta(x-bearing)
        dy = (y-level-tilt*dx)/h
        # Bulging crowns, shallower rain bases; blend overlaps into cauliflower heads.
        d = 1 - (dx/w)**2 - (dy*np.where(dy<0,1.45,.94))**2
        overlap = sat(1-np.abs(mass-d)/.6)
        mass = np.maximum(mass,d) + .15*overlap**2
    body = mass + .43*rolls + .21*chips + .075*bristle
    alpha = smooth((body+.08)/.24)
    # Sidelight relief measured on the larger pigment shapes (not a uniform outline).
    dx = np.roll(body,-5,axis=1)-np.roll(body,5,axis=1)
    dy = np.roll(body,3,axis=0)-np.roll(body,-3,axis=0)
    direction = np.sin(np.radians(az-AZ))
    relief = -direction*dx - .8*dy*np.tanh((alt-EL)/8)
    pool = sat(.45 + .63*relief + .31*rolls + .13*chips + .16*wind)
    paint = mix(shadow, light, smooth(pool))
    lip = np.exp(-3.6*np.maximum(body,0))*sat(.33+1.5*relief+.22*chips)
    paint = mix(paint,rim,lip)
    return mix(image,paint,alpha*(.9+.1*smooth(body)))


def high_pass(image, seed, hues):
    """Rifts of blue ice over three ridgelines. Use angular coordinates so
    there isn't a horizon seam when the player turns across the north road."""
    bearings = [0, 12, 22, 35, 53, 65, 81, 107, 129, 148, 162, 172, 180, 189, 201, 220, 248, 261, 283, 301, 316, 334, 349]
    skyline = [14, 25, 18, 23, 7, 14, 9, 20, 11, 22, 14, 21, 11, 12, 20, 9, 17, 9, 24, 15, 27, 11, 18]
    contour = np.interp(AZ, bearings, skyline, period=360).astype('f')
    rock = grain(seed, 68, 1, AZ, 0) + .56 * grain(seed+1, 152, 1, AZ, 0)
    top = contour + 1.38 * rock + .41 * grain(seed+2, 385, 1, AZ, 0)
    depth = np.maximum(top-EL, 0)
    # Triangular planes run downhill from each shoulder. Snow gathers on
    # shallow shelves rather than tracing the edge of the mountain.
    spur = AZ + .78 * depth + .68 * grain(seed+4, 83, 5)
    facet = grain(seed+5, 43, 14, spur, EL) + .39 * grain(seed+6, 160, 4, spur, EL)
    windward = smooth(2.8 * (facet + .18))
    stone = mix(hues[1], np.array([164,210,222], dtype='f'), windward)
    snow = smooth((EL - 14.6 - .31 * depth + 2.1 * facet + 1.12 * rock) / 2.7)
    snow *= smooth(1.6 + 1.7 * facet - .095 * depth)
    drift = mix(np.array([181,222,247], dtype='f'), np.array([255,248,222], dtype='f'), windward)
    face = mix(stone, drift, snow)
    face = mix(face, np.array([185,233,245], dtype='f'), .25 + .70 * smooth(depth/14))
    image = mix(image, face, smooth((top-EL)*W/360+.5))
    for layer in range(2):
        h = 6.8 - layer*3.1 + 3.8 * grain(seed+22+layer, 24, 1, AZ, 0) + rock*.68
        h += .70 * grain(seed+41+layer, 402, 1, AZ, 0)
        forest = mix(hues[1+layer], hues[0], smooth((h-EL)/7))
        image = mix(image, forest, smooth((h-EL)*W/360+.5))
    return mix(image, hues[3], smooth((-EL-1)/28))


def landscape(image, name, seed, hues, az):
    # A distant backbone with a named pass in the forward sector; foothills
    # and close wooded folds have independent watersheds and lower skylines.
    pit, wood = name=='blood_pit', name=='briarwood'
    bearing = [-54,-42,-30,-19,-12,-4,4,12,19,29,36,44,57,74,97,122,143,162,182,207,229,250,274,293]
    heights = ([5,9,9,4,4,7,7,5,10,10,4,6,7,3,8,4,7,10,3,5,8,4,9,5] if pit else
               [4,7,5,3,4,5,8,11,7,8,5,4,6,9,4,7,10,4,6,8,3,7,4,9])
    for i, pigment in enumerate(hues[:3]):
        key = seed+100+12*i
        rough = grain(key, 44+i*13, 1, AZ, 0) + .44*grain(key+1, 113, 1, AZ, 0)
        if i==0:
            warp = 1.5*grain(key+2,31,1,AZ,0)
            top = np.interp(AZ+warp+(12 if wood else 0),bearing,heights,period=360)+rough*(.55 if pit else .94)
        else:
            top = (5.0 if i==1 else 1.8) + (2.4 if i==1 else 1.8)*grain(key+2,16,1,AZ,0) + .75*rough
        if pit:
            # Cut benches and exposed cap-rock, with unevenly eroded shoulders.
            top += .48*np.tanh(4*np.sin(top*2.4)) + .22*grain(key+3,192,1,AZ,0)
        elif i and (wood or i==2):
            crown = grain(key+3, 289, 1, AZ, 0)
            top += (.27+.16*rough)*(1-np.abs(crown))
        depth = np.maximum(top-EL,0)
        # Carry spurs diagonally down the flank; dry-brush individual inclined
        # faces rather than drawing a second, uniformly offset contour line.
        flank = AZ + depth*(.64+.45*rough)
        fold = grain(key+4,49,13,flank,EL)+.43*grain(key+5,126,4,flank,EL)
        faces = smooth((fold+.12)*1.6)*np.exp(-depth/(4+i))
        bloom = np.exp(-(delta(AZ-az)/45)**2)*np.exp(-depth/7)
        paint = pigment + faces[...,None]*np.array([14,12,8]) + bloom[...,None]*np.array([14,9,4])
        if pit:
            paint += (4*np.sin(EL*3.2 + .75*fold)*np.exp(-depth/4))[...,None]
        image = mix(image, paint, smooth((top-EL)*W/360+.5))
    return mix(image,hues[3],smooth((-EL-1)/26))


def paint(name):
    seed, az, alt, r, colors, knots = PLATES[name]
    c = np.array([list(bytes.fromhex(s)) for s in colors.split()],dtype='f')
    lat, lon, h = np.radians(EL), np.radians(AZ-az), np.radians(alt)
    distance = np.degrees(np.arccos(np.clip(np.sin(lat)*np.sin(h)+np.cos(lat)*np.cos(h)*np.cos(lon),-1,1)))
    sky = mix(c[2],c[1],1-np.exp(-np.maximum(EL,0)/13))
    sky = mix(sky,c[0],smooth((EL-6)/72))
    sky = mix(sky,c[3],.64*np.exp(-(distance/32)**2)+.19*np.exp(-(distance/6)**2))
    disc = smooth((r-distance)*W/360+.5)
    if name=='briarwood':
        # A sliver of earthshine leaves the night side only barely visible.
        shade = np.hypot(delta(AZ-az)*np.cos(h)+1.7,EL-alt-.62)
        sky = mix(sky,c[0],.19*disc)
        disc *= smooth((shade-r)*W/360+.5)
    elif name=='blood_pit':
        eclipse = np.hypot(delta(AZ-az)*np.cos(h)-.38,EL-alt-.22)
        sky = mix(sky,c[3],.39*np.exp(-abs(distance-r)/1.1))
        sky = mix(sky,c[4],.9*disc)
        disc *= smooth((eclipse-r*.8)*W/360+.5)
    sky = mix(sky,c[6],disc)
    sky = cloud_paint(sky,seed,az,alt,knots,c[4:7])
    if name == 'hearthstead':
        sky = high_pass(sky, seed+100, c[7:])
    else:
        sky = landscape(sky,name,seed,c[7:],az)
    # Sub-LSB stochastic rounding keeps broad washes from banding at full scale.
    rng = np.random.Generator(np.random.PCG64(seed+999))
    rgb = np.clip(sky + rng.random((H,W,1),dtype='f'),0,255).astype('uint8')
    a = np.radians(az)
    direction = ', '.join(f'{n:.6f}' for n in (np.sin(a)*np.cos(h),np.sin(h),-np.cos(a)*np.cos(h)))
    meta = PngImagePlugin.PngInfo()
    meta.add_text('Godot world direction toward luminary',direction)
    Image.fromarray(rgb).save(OUT/f'{name}.png',pnginfo=meta)
    print(f'{name}: toward luminary Vector3({direction})')


if __name__ == '__main__':
    OUT.mkdir(parents=True,exist_ok=True)
    for plate in PLATES:
        paint(plate)
