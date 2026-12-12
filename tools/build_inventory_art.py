"""Rebuild equipment portraits and basalt. Use icon_forge.py for upgrades and abilities."""
import argparse
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from build_reward_cards import blender_path


LUMA = np.array([0.2126, 0.7152, 0.0722], np.float32)


def prepare_basalt(textures, work):
    pigment = np.asarray(Image.open(textures / 'cave_basalt_albedo.png').convert('RGB'), np.float32)
    lum = pigment @ LUMA
    lo, hi = np.percentile(lum, [3, 97])
    signal = np.clip((lum - lo) / (hi - lo), 0, 1)
    signal = np.clip(signal - float(np.median(signal)) + 0.5, 0, 1)
    dark = np.array([48, 54, 55], np.float32)
    light = np.array([116, 121, 118], np.float32)
    hue = pigment - lum[..., None]
    hue -= np.median(hue.reshape(-1, 3), axis=0)
    tint = dark + (light - dark) * signal[..., None] + hue * 0.60 * 0.48
    Image.fromarray(np.clip(tint, 0, 255).astype(np.uint8)).save(work / 'pigment.png')
    Image.open(textures / 'cave_basalt_normal.png').convert('RGB').save(work / 'normal.png')


def finish_basalt(work, output):
    lit = np.asarray(Image.open(work / 'lit.png').convert('RGB'), np.float32)
    h, w = lit.shape[:2]
    y, x = np.ogrid[-1:1:complex(h), -1:1:complex(w)]
    radius = np.minimum(1., (x + .09)**2 * .59 + (y - .12)**2 * .41)
    falloff = (1.025 - .19 * radius - .032 * x + .008 * y).astype(np.float32)
    exposed = np.clip(lit * (73 / float(np.median(lit @ LUMA))) * falloff[..., None], 0, 255)
    lum = exposed @ LUMA
    rolloff = (lum - np.maximum(lum - 103, 0) * .47) / np.maximum(lum, 1)
    # The approved plate has two distinct 8-bit passes: exposure, then local contrast.
    graded = (exposed * rolloff[..., None]).astype(np.uint8).astype(np.float32)
    mid = np.median(graded[::12, ::12].reshape(-1, 3), axis=0)
    t = np.clip((np.abs(x) - .40) / .56, 0, 1)
    contrast = .67 + (.91 - .67) * (t * t * (3. - 2. * t))
    light = 1.01 - .125 * (.72 * (x + .09)**2 + .28 * (y - .1)**2)
    base = mid * light[..., None]
    pixels = np.clip(base + (graded - base) * contrast[..., None], 0, 255).astype(np.uint8)
    Image.fromarray(pixels).save(output, compress_level=3)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--field-only', action='store_true', help='leave equipment portraits untouched')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    out = root / 'assets/ui/inventory'
    with TemporaryDirectory(prefix='inventory-basalt-') as scratch:
        work = Path(scratch)
        prepare_basalt(root / 'assets/world/cave/textures', work)
        command = [str(blender_path()), '--background', '--factory-startup', '--python-exit-code', '1',
                   '--python', str(root / 'tools/prepare_inventory_art.py'), '--', str(out), str(work)]
        if args.field_only:
            command.append('--field-only')
        subprocess.run(command, cwd=root, check=True)
        finish_basalt(work, out / 'field.png')
