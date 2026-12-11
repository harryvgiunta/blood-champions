"""Four-wing crossroads with chamfered natural cliffs and asymmetric cover."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, planar_union, boundary_loops, inside


def build():
    arena = Arena("crossroads", 71005)
    # Concave plus outline; beveled wing corners retain a generous 22m lane.
    outline = [(-9.5, -34), (9.5, -34), (11, -32.5), (11, -12.5),
               (12.5, -11), (32.5, -11), (34, -9.5), (34, 9.5),
               (32.5, 11), (12.5, 11), (11, 12.5), (11, 32.5),
               (9.5, 34), (-9.5, 34), (-11, 32.5), (-11, 12.5),
               (-12.5, 11), (-32.5, 11), (-34, 9.5), (-34, -9.5),
               (-32.5, -11), (-12.5, -11), (-11, -12.5), (-11, -32.5)]
    floor = planar_union([outline], lambda p: inside(p, outline))
    arena.mesh("FloorFourWings", floor, floor=True)
    arena.wall(boundary_loops(floor)[0])
    clusters = [(-19, 7.5, 2.0, 2.7), (-21.5, 7.1, 1.4, 1.8),
                (20, -7.3, 1.9, 3.1), (23.1, -7.9, 1.2, 2.0),
                (-7.8, 16, 1.5, 2.4), (7.6, -16, 1.5, 2.7),
                (-23, -4.0, 1.7, 3.6), (22, 4.5, 1.8, 3.8)]
    for i, (x, y, radius, height) in enumerate(clusters):
        arena.rock(f"CoverWingCluster{i}", (x, y, -0.18), radius, height)
    for name, point in {"Entry": (0, -25, 0), "Reward": (0, 0, 0),
                        "Gate0": (-6, 26, 0), "Gate1": (0, 26, 0),
                        "Gate2": (6, 26, 0), "Safe": (0, -10, 0)}.items():
        arena.marker(name, point)
    arena.nav = [(-25, 0, 0), (-15, 0, 0), (0, 0, 0), (15, 0, 0),
                 (26, 0, 0), (0, -15, 0), (0, -26, 0), (0, 15, 0), (0, 25, 0)]
    arena.roof(37)
    arena.finish({"footprint": "chamfered plus", "floor_span_m": [68, 68],
                  "wing_width_m": 22, "cover_clusters": 6,
                  "reward_clear_radius_m": 8, "entry_clear_line_m": 14,
                  "cover_layout": "staggered wing pockets with an open central junction"})


if __name__ == "__main__":
    build()
