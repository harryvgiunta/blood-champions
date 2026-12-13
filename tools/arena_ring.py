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
    # The upright causeway profile has no ledge to trap running capsules.
    # Choose it by span, not the order in which the CDT returned the loops.
    rim, base = sorted(boundary_loops(floor), key=lambda loop: max(p[0] for p in loop), reverse=True)
    arena.wall(rim, "BoundaryAnnulus0")
    arena.wall(base, "BoundaryAnnulus1", width=0.8)
    # Keep the spire's shoulder behind the wall, not poking through the
    # contact face. The fractured crown still rises above the bank.
    arena.rock("CoverCentralSpire", (0, 0, -0.4), 9.7, 16.5, sides=24, footing=True)
    pockets = [(-23, -9, 2.0, 3.5), (-17, 12, 1.7, 3.0),
               (15, -17, 1.8, 3.6), (26, 14, 1.6, 3.2)]
    for i, (x, y, radius, height) in enumerate(pockets):
        arena.rock(f"CoverAnnularOutcrop{i}", (x, y, -0.18), radius, height, footing=True)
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
                  "entry_clear_line_m": 14,
                  "cover_layout": "central spire with separated outcrops along the broad track"})


if __name__ == "__main__":
    build()
