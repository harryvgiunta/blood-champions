"""Cut-piece UVs and painted PBR cards for the ranger's salvaged forest kit.

The grain and the daubs live in the *cut* space of the piece, before it is bent
around the wearer. Bark shares the hide dye; bone and tine keep their own roles.
"""
from __future__ import annotations

import math

import numpy as np

import forest_styles as styles
import forest_surface as forest


# Square cards have a 12-pixel bleed. Re-use across paired pieces is deliberate:
# the straight grain must turn with every slat, cuff, root and tine.
CARDS = {
    'leather': ('hide', 'trouser', 'glove', 'sole',
                'bark', 'split', 'root', 'redwood',
                'welt', 'binding', 'sinew', 'girdle',
                'pelt', 'banner', 'sigil', 'yoke'),
    'bone': ('ivory', 'inlay', 'fang', 'carved'),
    'antler': ('horn',),
}
ROLE = {card: key for key, cards in CARDS.items() for card in cards}
SIZE = {'leather': 2048, 'bone': 1024, 'antler': 512}
BLEED = 12


def bounds(card):
    role = ROLE[card]
    cards = CARDS[role]
    grid = math.isqrt(len(cards))
    y, x = divmod(cards.index(card), grid)
    margin = BLEED / SIZE[role]
    return (x / grid + margin, (x + 1) / grid - margin,
            y / grid + margin, (y + 1) / grid - margin)


def smooth(x):
    t = np.clip(x, 0., 1.)
    return t * t * (3. - 2. * t)


def paint_card(card, edge, seed):
    role = ROLE[card]
    axis = (np.arange(edge, dtype=np.float32) + .5 - BLEED) / (edge - 2 * BLEED)
    u, v = np.meshgrid(axis, axis)
    u = u.ravel()
    v = v.ravel()
    x = u * 2 - 1
    # Slight bends and a ragged brush edge in panel space, not random speckle.
    rng = np.random.default_rng(seed)
    dust = rng.random(u.shape, dtype=np.float32) - .5
    wav = np.sin(33 * v + 4 * u) + .46 * np.sin(65 * v - 37 * u)
    drag = np.sin(74 * u + 2 * wav) + .45 * np.sin(273 * u + 3 * wav)
    xx = abs(x + .012 * wav + .013 * dust)
    y = v + .005 * drag + .009 * dust
    wood = card in ('bark', 'split', 'root', 'redwood', 'sigil', 'yoke')
    substrate = 'bark' if wood else role
    palettes = {
        'bark': dict(core='361e1b', plate='794431', ridge='a66b40', growth='e0ad6b', lichen='c1b679'),
        'leather': dict(hide='432a25', crease='24191b', worn='754f3d', sheen='9c7859', stitch='3c241f'),
    }
    palette = palettes[substrate] if substrate in palettes else styles.palette('ossuary_stalker', role)
    p = np.column_stack((u * .36 + seed % 7, .012 * wav, v * .43))
    if wood:
        p[:, 1] *= .35
    sampled = forest.sample(substrate, p, palette, seed, (2, 0., .43))
    color, h, r = (sampled[key] for key in ('albedo', 'height', 'roughness'))
    h[:] = .5 + (h - .5) * (.48 if wood else .58) + dust * .018
    if wood:
        # Long clefts fork round small knots. Rubbed cut edges reveal sapwood.
        phase = (u + .015 * wav + .012 * np.sin(10 * v + 7 * u)) * 14
        cleft = smooth((np.cos(phase * math.tau) - .77) * 5) * smooth(.5 + np.sin(v * 8 + u * 31))
        color[:] = (.67 * color + np.array([.164, .092, .062])) * (1 - .46 * cleft[:, None])
        h -= .17 * cleft
    elif role == 'leather':
        color *= {'sole': .47, 'trouser': .68, 'glove': .76}.get(card, .91)
        r[:] = .56 + .34 * (1 - h)
    # The same split sprig is incised on ivory and brushed onto wood and hide.
    chalk = np.array((.95, .865, .693), np.float32)
    ochre = np.array((.908, .566, .190), np.float32)
    red = np.array((.594, .116, .073), np.float32)
    ink = np.array((.184, .098, .089), np.float32)
    wear = np.clip(.92 + .08 * drag + .33 * dust + (h - .5) * .58, .34, 1.)

    def pigment(distance, tint, height=.054, rough=.69):
        mask = smooth(.5 - distance * 170) * wear
        color[:] += (tint - color) * mask[:, None]
        h[:] += height * mask
        r[:] += (rough - r) * mask

    def stripe(pos, radius, tint):
        pigment(abs(y - pos) - radius, tint)

    if card == 'horn':
        t = smooth((v - .02) / .81)
        color[:] = color * .27 + (ink + (chalk - ink) * t[:, None]) * .74
        h += .05 * np.sin(76 * u + 2 * wav) + .05 * np.cos(187 * v + 2 * drag) * (1 - t)
        stripe(.235, .030, red)
        stripe(.297, .009, ochre)
    elif role == 'bone':
        color[:] = .54 * color + .44 * chalk
        if card == 'fang':
            pigment(.29 - v, ink, -.045)
        if card in ('carved', 'inlay'):
            pigment(abs(y - .25 - .24 * xx) - .046, red, -.07)
            pigment(abs(y - .14 - .24 * xx) - .013, ink, -.105)
            pigment(abs(xx - .78) - .021, ochre)
    elif card == 'sinew':
        twine = (.5 + .5 * np.cos(26 * u + 86 * v + .2 * wav)) ** 2
        color[:] = (ochre * .6 + chalk * .4) * (.69 + .27 * twine + .12 * dust)[:, None]
        h += .12 * twine
    elif card in ('welt', 'binding', 'girdle', 'pelt', 'banner'):
        if card in ('binding', 'banner'):
            color[:] = color * .38 + red * (.62 + .12 * wav[:, None])
        if card == 'pelt':
            color *= 1.30
        border = np.minimum(v, 1 - v)
        if card in ('pelt', 'banner'):
            border = np.minimum(border, .5 * (1 - abs(x)))
        pigment(abs(border - .061) - .022, ink, -.14)
        pigment(abs(border - .027) - .014, ochre)
        across = np.where(border < np.minimum(v, 1 - v), v * 23, u * 32)
        punch = abs((across + border * 1.6) % 1 - .5)
        pigment(np.maximum(abs(border - .121) - .028, punch - .38), ink, -.13)
        pigment(np.maximum(abs(border - .121) - .016, punch - .29), chalk, .21)
        if card == 'girdle':
            diamond = abs((u * 17) % 1 - .5) + abs(v - .5) * 1.5
            pigment(abs(diamond - .4) - .047, ochre, -.07)
            pigment(diamond - .12, red)
    if card in ('split', 'redwood', 'yoke'):
        cut = y - xx * (.21 if card == 'yoke' else .105)
        pigment(cut - (.72 if card == 'redwood' else .30), red)
        pigment(abs(cut - .285) - .046, chalk if card != 'split' else ochre)
        pigment(abs(cut - .185) - .013, ochre)
        if card == 'yoke':
            pigment(abs(cut - .50) - .049, ochre)
    if card in ('sigil', 'banner', 'carved'):
        # Negative-space lozenge, split stem and paired upward antlers.
        if card == 'sigil':
            pigment(xx - .75, red)
        mark = abs(xx + abs(y - .49) * 3.2 - .42) - .063
        mark = np.minimum(mark, np.maximum(xx - .062, abs(y - .286) - .099))
        for base, width in ((.56, .58), (.68, .43), (.22, .38)):
            arm = np.maximum(abs(y - base - xx * .31) - .029, xx - width)
            mark = np.minimum(mark, arm)
        pigment(mark - .019, ink, -.115)
        pigment(mark, red if card == 'carved' else chalk, .154)
        pigment(xx + abs(y - .49) * 3.2 - .178, ochre)
    if wood or card in ('pelt', 'banner'):
        edge_wear = np.minimum((1 - xx) * .5, np.minimum(y, 1 - y))
        pigment(edge_wear - .027, ochre, -.048)
        pigment(edge_wear - .009, chalk, -.058)
    return tuple(a.reshape(edge, edge, -1) for a in (color, h, r))


def atlas(role):
    cards = CARDS[role]
    grid = math.isqrt(len(cards))
    size = SIZE[role]
    n = size // grid
    rgb = np.empty((size, size, 3), np.float32)
    height = np.empty((size, size), np.float32)
    rough = np.empty_like(height)
    for i, card in enumerate(cards):
        row, col = divmod(i, grid)
        region = np.s_[row*n:(row+1)*n, col*n:(col+1)*n]
        color, h, r = paint_card(card, n, styles.SEED + i)
        rgb[region], height[region], rough[region] = color, h[..., 0], r[..., 0]
    normal = forest.normal_map(height, 1.65 if role == 'leather' else 1.40)
    return np.clip(rgb, 0., 1.), normal, np.clip(rough, .30, .93)
