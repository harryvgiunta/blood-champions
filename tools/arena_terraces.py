"""Sunken court, two genuinely raised rings, opposing staggered broad ramps."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, Surface, octagon


N = 16


def ring(radius, height):
    return [(x, y, height) for x, y in octagon(radius, subdivisions=N)]


def strip(surface, inner, outer):
    for i in range(len(inner)):
        j = (i + 1) % len(inner)
        surface.quad(inner[i], outer[i], outer[j], inner[j])


def transition(floor, cliff, inner_r, outer_r, low, high, ramp_sides):
    """Vertical risers except on two full octagon faces, each a six-meter ramp.
    Ramp cheek triangles close the deliberately split radial profiles at its sides.
    """
    middle = (inner_r + outer_r) * 0.5
    low_inner, high_outer = ring(inner_r, low), ring(outer_r, high)
    mid_low, mid_high = ring(middle, low), ring(middle, high)
    mid_ramp = ring(middle, (low + high) * 0.5)
    count = len(low_inner)
    for i in range(count):
        j = (i + 1) % count
        if i // N in ramp_sides:
            floor.quad(low_inner[i], mid_ramp[i], mid_ramp[j], low_inner[j])
            floor.quad(mid_ramp[i], high_outer[i], high_outer[j], mid_ramp[j])
            continue
        floor.quad(low_inner[i], mid_low[i], mid_low[j], low_inner[j])
        floor.quad(mid_high[i], high_outer[i], high_outer[j], mid_high[j])

        # Split each end of the riser where it meets the ramp halfway up.
        # Both rendering and collision are one-sided: the lower wedge faces
        # the flat, but the upper wedge faces the ramp. Mirror at the far end.
        if ((i - 1) % count) // N in ramp_sides:
            cliff.quad(mid_high[j], mid_low[i], mid_ramp[i], mid_high[i])
            cliff.triangle(low_inner[i], mid_ramp[i], mid_low[i])
            cliff.triangle(mid_ramp[i], high_outer[i], mid_high[i])
        else:
            cliff.triangle(mid_low[i], mid_high[i], mid_high[j])
        if j // N in ramp_sides:
            cliff.quad(mid_low[i], mid_high[j], mid_ramp[j], mid_low[j])
            cliff.triangle(low_inner[j], mid_low[j], mid_ramp[j])
            cliff.triangle(mid_ramp[j], mid_high[j], high_outer[j])
        else:
            cliff.triangle(mid_low[i], mid_high[j], mid_low[j])


def build():
    arena = Arena("terraces", 71004)
    floor, cliff = Surface(), Surface()
    pit = ring(10, -2)
    for i in range(len(pit)):
        floor.triangle((0, 0, -2), pit[i], pit[(i + 1) % len(pit)])
    transition(floor, cliff, 10, 16, -2, 0, {0, 4})
    strip(floor, ring(16, 0), ring(23, 0))
    transition(floor, cliff, 23, 29, 0, 2, {2, 6})
    strip(floor, ring(29, 2), ring(35, 2))
    arena.mesh("FloorPitRingsAndRamps", floor, floor=True)
    arena.mesh("CoverTerraceRockRisers", cliff)
    arena.wall(ring(35, 2))
    # Diagonal middle-tier pockets avoid both sets of cardinal ramps and
    # leave the sunken reward court and outer entry/gate shelf untouched.
    pockets = [(-16, -14, 1.7, 3.3), (16, -14, 1.8, 3.9),
               (-16, 14, 1.8, 3.6), (16, 14, 1.6, 3.1)]
    for i, (x, y, radius, height) in enumerate(pockets):
        arena.rock(f"CoverMiddleTierOutcrop{i}", (x, y, -0.18), radius, height)
    for name, point in {"Entry": (0, -31, 2), "Reward": (0, 0, -2),
                        "Gate0": (-7, 31, 2), "Gate1": (0, 31, 2),
                        "Gate2": (7, 31, 2), "Safe": (0, -19, 0)}.items():
        arena.marker(name, point)
    arena.nav = [(0, 0, -2), (8, 0, -2), (13, 0, -1), (19, 0, 0),
                 (-13, 0, -1), (-19, 0, 0), (0, 19, 0), (0, 26, 1),
                 (0, -19, 0), (0, -26, 1), (0, -31, 2),
                 (-31, 0, 2), (31, 0, 2), (0, 31, 2)]
    arena.roof(38, crown=24, edge=16)
    arena.finish({"footprint": "octagonal three-tier court", "floor_span_m": [70, 70],
                  "tier_heights_m": [-2, 0, 2], "tier_apothems_m": [[0, 10], [16, 23], [29, 35]],
                  "ramp_run_m": 6, "inner_ramp_min_width_m": 8.284271,
                  "outer_ramp_min_width_m": 19.053824,
                  "inner_ramps": "east and west", "outer_ramps": "north and south",
                  "reward_clear_radius_m": 8, "entry_clear_line_m": 14,
                  "cover_layout": "diagonal middle-tier outcrops clear of the cardinal ramps"})


if __name__ == "__main__":
    build()
