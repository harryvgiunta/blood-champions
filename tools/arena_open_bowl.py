"""Open octagonal clearing, shallow raised rim and sparse perimeter monoliths."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, Surface, octagon


def build():
    arena = Arena("open_bowl", 71001)
    floor = Surface()
    rings = [[(x, y, z) for x, y in octagon(r, subdivisions=16)]
             for r, z in ((12, 0), (28, 0), (34, 0.8))]
    for i in range(len(rings[0])):
        j = (i + 1) % len(rings[0])
        floor.triangle((0, 0, 0), rings[0][i], rings[0][j])
    for inner, outer in zip(rings, rings[1:]):
        for i in range(len(inner)):
            j = (i + 1) % len(inner)
            floor.quad(inner[i], outer[i], outer[j], inner[j])
    arena.mesh("FloorOpenClearing", floor, floor=True)
    arena.wall(rings[-1])
    for i, (x, y) in enumerate(((-29, -14), (29, -12), (-28, 16), (29, 14))):
        arena.rock(f"CoverOuterMonolith{i}", (x, y, 0.12), 1.4, 6.2 + i * 0.6)
    for name, point in {"Entry": (0, -23, 0), "Reward": (0, 3, 0),
                        "Gate0": (-8, 25, 0), "Gate1": (0, 25, 0),
                        "Gate2": (8, 25, 0), "Safe": (0, -12, 0)}.items():
        arena.marker(name, point)
    arena.nav = [(0, -23, 0), (-22, -12, 0), (22, -12, 0), (-21, 16, 0),
                 (21, 16, 0), (0, 3, 0), (0, 25, 0), (0, 31, 0.4)]
    arena.roof(37)
    arena.finish({"footprint": "octagonal clearing", "floor_span_m": [68, 68],
                  "raised_rim_height_m": 0.8, "reward_clear_radius_m": 8,
                  "entry_clear_line_m": 14, "outer_columns": 4})


if __name__ == "__main__":
    build()
