"""Broad annular hunting ground surrounding an impassable fractured rock spire."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, planar_union, boundary_loops, octagon, inside


def build():
    arena = Arena("ring", 71002)
    outer, inner = octagon(34), octagon(10)
    floor = planar_union([outer, inner], lambda p: inside(p, outer) and not inside(p, inner))
    arena.mesh("FloorAnnularTrack", floor, floor=True)
    for i, loop in enumerate(boundary_loops(floor)):
        arena.wall(loop, f"BoundaryAnnulus{i}")
    # A tall fractured crown fills the guarded inner hole. Its bottom footprint
    # stays inside the rim so no hidden floor or disconnected walkable cap exists.
    arena.rock("CoverCentralSpire", (0, 0, -0.4), 9.7, 16.5, sides=24)
    for name, point in {"Entry": (0, -23, 0), "Reward": (22, 0, 0),
                        "Gate0": (-8, 25, 0), "Gate1": (0, 25, 0),
                        "Gate2": (8, 25, 0), "Safe": (0, -21, 0)}.items():
        arena.marker(name, point)
    arena.nav = [(-22, 0, 0), (-22, -18, 0), (0, -23, 0), (22, -18, 0),
                 (-22, 18, 0), (0, 24, 0), (22, 18, 0), (22, 0, 0)]
    arena.roof(37, crown=25)
    arena.finish({"footprint": "octagonal annulus", "outer_apothem_m": 34,
                  "central_impassable_apothem_m": 10, "track_width_m": 24,
                  "spire_height_m": 16.5, "reward_clear_radius_m": 8,
                  "entry_clear_line_m": 14})


if __name__ == "__main__":
    build()
