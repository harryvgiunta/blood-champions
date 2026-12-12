"""Bake the waygate and departure board: python tools/briar_vision.py

Needs an imported Godot project, a display, NumPy and OpenCV. No live arena,
creature nodes, or additional cameras are needed to show the vision in town.
"""
import math
import os
from pathlib import Path
import subprocess
import tempfile

import cv2
import numpy as np

from run_tests import ROOT, engine_path


def plates():
    engine = Path(engine_path()).resolve()
    if engine.name.endswith('_console.exe'):
        binary = engine.with_name(engine.name.removesuffix('_console.exe') + '.exe')
        if binary.is_file():
            engine = binary
    with tempfile.TemporaryDirectory(prefix='briar-film-') as sandbox:
        env = {**os.environ, **dict.fromkeys(('APPDATA', 'LOCALAPPDATA', 'HOME', 'XDG_DATA_HOME',
                                              'XDG_CONFIG_HOME', 'XDG_CACHE_HOME'), sandbox),
               'BRIAR_PROFILE': sandbox, 'BRIAR_OUT': sandbox, 'IRONWOOD_MOUSE_CAPTURE': '0'}
        command = [str(engine), '--path', str(ROOT), '--windowed', '--resolution', '640x360',
                   '--disable-vsync', '--audio-driver', 'Dummy', '--fixed-fps', '60',
                   '--script', 'res://tools/briar_vision.gd', '--', '--no-mouse-capture']
        run = subprocess.run(command, cwd=sandbox, env=env, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, timeout=90)
        log = run.stdout.decode('utf-8', errors='replace')
        if run.returncode or 'ERROR:' in log or 'BRIAR_PLATES complete' not in log:
            raise SystemExit(log)
        return {name: cv2.cvtColor(cv2.imread(str(Path(sandbox) / (name + '.png')), -1),
                                   cv2.COLOR_BGRA2RGBA).astype(np.float32) / 255
                for name in ('wood', 'Warden', 'ScreechBat', 'Ocular')}


def smooth(a, b, x):
    u = np.clip((x - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def tint(mask, rgb):
    return mask[..., None] * np.array(rgb, dtype=np.float32)


def blur(x, sigma):
    return cv2.GaussianBlur(x, (0, 0), sigma)


def wood(plate, x, y):
    # Hold the trail still at the eye. Curve whole crowns, not individual
    # pixels, into a faster current outside it. Compress the outer overscan.
    r = np.hypot(x, y)
    theta = np.arctan2(y, x) - 1.46 * smooth(.055, .50, r)
    distance = .49 * np.tanh(2.8 * r)
    u, v = distance * np.cos(theta), distance * np.sin(theta)
    rgb = cv2.remap(plate[:, :, :3], 1152 + 1536 * u, 768 + 1536 * v, cv2.INTER_LINEAR)
    red, green, blue = cv2.split(rgb)
    value = red * .28 + green * .61 + blue * .11
    light = smooth(.21, .84, value + .53 * (value - blur(value, 5)))
    copper = smooth(-.11, .06, red - green) * smooth(.04, .27, red - blue)
    # Cool shadow, viridian canopy, copper rowan and a backlit gap in the fog.
    ink = tint(1 - light, (.069, .052, .16)) + tint(light, (.07, .69, .65))
    ink += tint(light**3, (.39, .21, .16)) + tint(copper * (.36 + light), (.46, .09, -.23))
    ink += .48 * (rgb - value[..., None])
    ink *= (1.08 - .51 * smooth(.23, .51, r))[..., None]
    shafts = (.5 + .5 * np.sin(theta * 22 + np.sin(9 * theta) * 3))**5
    ink += tint((.35 + .65 * light) * (.24 + shafts * .18) * np.exp(-21 * r*r), (.86, .98, .62))
    ink += tint(np.exp(-103 * r*r), (.54, .28, .055))
    return ink, r, theta


# Pixel anchors in the transparent plates: eyes, not the middle of the bounds.
# Vertical span for the warden; wing/leg span for the two wide silhouettes.
FEATURES = {'Warden': (632, 564, 1132), 'ScreechBat': (649, 615, 1042), 'Ocular': (664, 625, 1102)}


def apparition(ink, plate, name, cx, cy, span, roll, bend):
    height, width = ink.shape[:2]
    px, py, native = FEATURES[name]
    # Inverse-warp about the face. The hem and antlers stream in the current,
    # while wings and legs get pulled by their tips instead of bending the eyes.
    size = height * span
    left, top = max(0, int(cx * width - size)), max(0, int(cy * height - size))
    patch = ink[top:int(cy * height + size), left:int(cx * width + size)]
    y, x = np.indices(patch.shape[:2], dtype=np.float32)
    x, y = (x + left - width * cx) / size, (y + top - height * cy) / size
    cs, sn = math.cos(roll), math.sin(roll)
    u, v = cs*x + sn*y, cs*y - sn*x
    if name == 'Warden':
        u -= bend * v*v
    else:
        v -= bend * u*u
    # Godot's transparent film has premultiplied MSAA coverage.
    sample = cv2.remap(plate, px + native*u, py + native*v, cv2.INTER_LINEAR)
    alpha = sample[:, :, 3]
    if name == 'Warden':
        fade = 1 - smooth(.32, .55, v)
        sample *= fade[..., None]
    colour = sample[:, :, :3] * (1.52 if name != 'Ocular' else 1.18)
    colour += tint(alpha, (.025, .023, .072))
    if name == 'Warden':
        for eye in (-.015, .015):
            d2 = (u-eye)**2 + (.515*v)**2
            colour += tint(np.exp(-d2/.00018), (.63, .085, .004))
            colour += tint(np.exp(-((u-eye)**2 + (1.45*v)**2)/.00006), (1.5, 1.08, .36))
    # A cold reflected rim and the light scattering beyond the silhouette.
    edge = blur(alpha, max(1., size * .006))
    patch += tint(blur(edge, size * .031), (.14, .62, .66))
    patch *= (1 - alpha)[..., None]
    patch += colour + tint(np.maximum(0, alpha - edge), (.20, .88, 1.1))


def wind(ink, r, theta):
    # Broken, tapered light ribbons follow the warped branches. Keep a clear
    # circle around the trail and break the arcs before a full revolution.
    rng = np.random.default_rng(13691)
    for i in range(7):
        phase = theta + i * 2.4
        band = .196 + .038*i + .043*np.sin(phase) + .011*np.cos(3*phase)
        taper = np.maximum(0, np.cos(phase - 1.15))**2
        d = (r - band) / (.001 + .0026 * taper)
        filament = np.exp(-d*d) + .28*np.exp(-.035*d*d)
        ink += tint(filament * taper, (.24, .70, .78) if i % 3 else (.93, .53, .14))
    flecks = np.zeros_like(ink)
    height, width = r.shape
    for j in range(230):
        x, y = rng.integers([0, 0], [width, height])
        if not .14 < r[y, x] < .47:
            continue
        angle = math.degrees(theta[y, x]) + 90 + 280 * r[y, x]
        length = int(rng.uniform(.001, .008) * min(ink.shape[0], 1024))
        hue = (1., .63, .17) if j % 3 else (.29, .94, 1.)
        cv2.ellipse(flecks, (x, y), (max(1, length), 1), angle, 0, 360, hue, -1)
    ink += flecks + 1.8 * blur(flecks, 3)


def paint(source, banner):
    # Re-compose the cast for the ledger rather than slicing through a square.
    width, height = (1472, 224) if banner else (1024, 1024)
    y, x = np.indices((height, width), dtype=np.float32)
    x, y = (x + .5) / width, (y + .5) / height
    if banner:
        ink, r, theta = wood(source['wood'], (x - .638)*1.94, (y - .52)*.49)
        cast = [('Warden', .476, .64, 1.29, .29, .51),
                ('ScreechBat', .745, .41, 1.02, -.45, -.48),
                ('Ocular', .891, .46, 1.18, .36, -.41)]
    else:
        ink, r, theta = wood(source['wood'], x - .5, y - .5)
        cast = [('Warden', .285, .51, .684, .14, .57),
                ('ScreechBat', .665, .354, .343, .56, -.43),
                ('Ocular', .666, .66, .359, -.69, -.32)]
    for name, *layout in cast:
        apparition(ink, source[name], name, *layout)
    wind(ink, r, theta)
    ink += .24 * blur(np.maximum(0, ink - .77), 6)
    if banner:
        shade = (1 - smooth(.30, .455, x)) * .84
        ink = ink * (1 - shade[..., None]) + tint(shade, (.05, .078, .135))
        cv2.rectangle(ink, (3, 3), (width-4, height-4), (.76, .61, .36), 2)
        for x0 in (13, width-14):
            for y0 in (13, height-14):
                cv2.line(ink, (x0, y0), (x0 + (32 if x0 == 13 else -32), y0), (1., .81, .51), 2)
                cv2.line(ink, (x0, y0), (x0, y0 + (14 if y0 == 13 else -14)), (1., .81, .51), 2)
    return np.clip(ink * 255 + .5, 0, 255).astype(np.uint8)


if __name__ == '__main__':
    film = plates()
    for card, file in [(False, 'world/briar_vision.png'), (True, 'ui/briar_route.png')]:
        target = ROOT / 'assets' / file
        if not cv2.imwrite(str(target), cv2.cvtColor(paint(film, card), cv2.COLOR_RGB2BGR)):
            raise SystemExit(f'Could not write {target}')
        print(target.relative_to(ROOT))
