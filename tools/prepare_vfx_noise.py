"""Generate the original periodic scalar VFX texture; no downloaded inputs.

Run: python tools/prepare_vfx_noise.py
Requires numpy and Pillow. Code: PolyForm Noncommercial 1.0.0 (LICENSE.md §2).
Generated PNG and metadata: CC BY-NC-SA 4.0 (LICENSE.md §3).
"""

import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
SIZE = 128
SEED = 907215
TOOL_VERSION = 1
CHANNEL_SEEDS = (SEED, SEED + 1009, SEED + 2027, SEED + 3041)


def value_noise(x, y, cells, rng):
    """Quintic-interpolated periodic lattice, period one in both coordinates."""
    lattice = rng.uniform(-1.0, 1.0, (cells, cells))
    px, py = np.asarray(x) * cells, np.asarray(y) * cells
    ix, iy = np.floor(px).astype(np.int64), np.floor(py).astype(np.int64)
    fx, fy = px - ix, py - iy
    sx, sy = fx ** 3 * (fx * (fx * 6 - 15) + 10), fy ** 3 * (fy * (fy * 6 - 15) + 10)
    a = lattice[iy % cells, ix % cells]
    b = lattice[iy % cells, (ix + 1) % cells]
    c = lattice[(iy + 1) % cells, ix % cells]
    d = lattice[(iy + 1) % cells, (ix + 1) % cells]
    return (a + sx * (b - a)) * (1 - sy) + (c + sx * (d - c)) * sy


def fractal(x, y, seed, base, octaves, ridged=False):
    rng = np.random.default_rng(seed)
    result = np.zeros(np.broadcast_shapes(np.shape(x), np.shape(y)))
    amplitude, weight = 1.0, 0.0
    for octave in range(octaves):
        noise = value_noise(x, y, base * 2 ** octave, rng)
        if ridged:
            noise = (1 - np.abs(noise)) ** 2
        else:
            noise = noise * 0.5 + 0.5
        result += amplitude * noise
        weight += amplitude
        amplitude *= 0.5
    return result / weight


def cellular(x, y, seed, cells=8):
    """Toroidal Worley F1, one independently jittered feature per lattice cell."""
    rng = np.random.default_rng(seed)
    features = rng.uniform(0.15, 0.85, (cells, cells, 2))
    px, py = np.asarray(x) * cells, np.asarray(y) * cells
    ix, iy = np.floor(px).astype(np.int64), np.floor(py).astype(np.int64)
    nearest = np.full(np.broadcast_shapes(np.shape(x), np.shape(y)), np.inf)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            feature = features[(iy + dy) % cells, (ix + dx) % cells]
            distance = (ix + dx + feature[..., 0] - px) ** 2 + (iy + dy + feature[..., 1] - py) ** 2
            np.minimum(nearest, distance, out=nearest)
    return np.sqrt(nearest)


def fields(x, y):
    return np.stack((fractal(x, y, CHANNEL_SEEDS[0], 4, 5),
                     fractal(x, y, CHANNEL_SEEDS[1], 4, 5, ridged=True),
                     cellular(x, y, CHANNEL_SEEDS[2]),
                     fractal(x, y, CHANNEL_SEEDS[3], 8, 4)), axis=-1)


def main():
    # Texel centers sample a periodic field. Do not duplicate border pixels: the
    # last-to-first step must cover the same distance as every interior step.
    coordinate = (np.arange(SIZE, dtype=np.float64) + 0.5) / SIZE
    x, y = np.meshgrid(coordinate, coordinate)
    source = fields(x, y)
    low, high = source.min(axis=(0, 1)), source.max(axis=(0, 1))
    pixels = np.rint((source - low) / (high - low) * 255).astype(np.uint8)
    probe = np.linspace(0, 1, 257)
    errors = []
    for edge in (0.0, 0.5 / SIZE, -0.5 / SIZE):
        errors.append(float(np.max(np.abs(fields(probe, np.full_like(probe, edge)) -
                                          fields(probe, np.full_like(probe, edge + 1))))))
        errors.append(float(np.max(np.abs(fields(np.full_like(probe, edge), probe) -
                                          fields(np.full_like(probe, edge + 1), probe)))))
    if max(errors) > 1e-10 or not np.isfinite(source).all():
        raise ValueError("Periodic field continuity or finiteness failed")
    channels = []
    for index, name in enumerate(("fbm", "ridged_fbm", "cellular_f1", "fine_fbm")):
        channel = pixels[..., index].astype(np.float64)
        seam_x = np.abs(channel[:, -1] - channel[:, 0])
        seam_y = np.abs(channel[-1, :] - channel[0, :])
        interior_x = np.abs(np.diff(channel, axis=1))
        interior_y = np.abs(np.diff(channel, axis=0))
        # A tile boundary must not introduce an outlier jump. Exact periodicity
        # is checked above; this independently checks the quantized PNG seam.
        if (channel.std() < 12 or np.ptp(channel) < 64 or
                seam_x.max() > interior_x.max() * 1.5 + 1 or
                seam_y.max() > interior_y.max() * 1.5 + 1):
            raise ValueError(f"Nonconstant/wrap continuity check failed for {name}")
        channels.append({"channel": "RGBA"[index], "field": name,
                         "seed": CHANNEL_SEEDS[index], "source_min": float(low[index]),
                         "source_max": float(high[index]), "byte_min": int(channel.min()),
                         "byte_max": int(channel.max()), "byte_stddev": float(channel.std()),
                         "wrap_max_delta_xy": [float(seam_x.max()), float(seam_y.max())],
                         "interior_max_delta_xy": [float(interior_x.max()), float(interior_y.max())]})
    correlations = np.corrcoef(pixels.reshape(-1, 4).astype(np.float64), rowvar=False)
    max_correlation = float(np.max(np.abs(correlations - np.eye(4))))
    if max_correlation > 0.85:
        raise ValueError("Independent channel streams produced excessive correlation")
    output = ROOT / "assets/vfx"
    output.mkdir(parents=True, exist_ok=True)
    path = output / "seamless_noise.png"
    Image.fromarray(pixels).save(path, optimize=False, compress_level=9)
    with Image.open(path) as decoded:
        if decoded.mode != "RGBA" or decoded.size != (SIZE, SIZE) or not np.array_equal(np.asarray(decoded), pixels):
            raise ValueError("PNG round-trip differs from validated scalar data")
    metadata = {
        "schema_version": 1, "generator": "tools/prepare_vfx_noise.py",
        "tool_version": TOOL_VERSION, "seed": SEED,
        "numpy_version": np.__version__, "pillow_version": Image.__version__,
        "file": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "size": [SIZE, SIZE], "format": "RGBA8", "color_space": "linear scalar data; not sRGB",
        "sampling": "Repeat enabled, linear filtering; alpha is independent noise, not opacity",
        "coordinates": "Pixel centers (i+0.5)/128; analytic period 1 in X and Y; no duplicated border texels",
        "normalization": "Each channel independently remapped using recorded source min/max, then rounded to uint8",
        "fractal_parameters": {"R": {"base_cells": 4, "octaves": 5},
                               "G": {"base_cells": 4, "octaves": 5, "ridge": "(1-abs(value_noise))^2"},
                               "B": {"cells": 8, "jitter": [0.15, 0.85], "metric": "Euclidean nearest feature"},
                               "A": {"base_cells": 8, "octaves": 4},
                               "lacunarity": 2, "gain": 0.5, "interpolation": "quintic"},
        "channels": channels,
        "validation": {"finite": True, "nonconstant_channels": 4, "png_round_trip_exact": True,
                       "analytic_periodic_max_error": max(errors),
                       "quantized_wrap_check": "Each seam max delta <= 1.5 * matching interior max delta + 1 byte",
                       "max_absolute_channel_correlation": max_correlation},
        "provenance": "Original seeded procedural fields; independent RNG streams; no third-party inputs",
        "license": "CC-BY-NC-SA-4.0", "license_file": "LICENSE.md section 3",
        "license_url": "https://creativecommons.org/licenses/by-nc-sa/4.0/",
        "credit": 'Copyright (c) 2026 Harry Giunta - "Ghost of the Warband" (IRONWOOD).',
        "source": "https://github.com/harryvgiunta/ghost-of-the-warband",
        "generator_license": "PolyForm Noncommercial 1.0.0; LICENSE.md section 2",
    }
    (output / "vfx_noise.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
    print(f"VFX_NOISE_READY: {SIZE}x{SIZE} RGBA; 4 validated independent tileable channels; "
          f"periodic error {max(errors):.3g}; max correlation {max_correlation:.3f}")


if __name__ == "__main__":
    main()
