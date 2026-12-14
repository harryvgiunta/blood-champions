"""Two elongated octagonal islands, three broad causeways and guarded chasms."""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, planar_union, boundary_loops, octagon, inside


def build():
    arena = Arena("twin_islands", 71003)
    islands = [octagon(16, (x, 0), y_scale=26 / 16) for x in (-20, 20)]
    bridge_centers = (-17, 0, 17)
    bridges = [[(-20, y - 4), (20, y - 4), (20, y + 4), (-20, y + 4)]
               for y in bridge_centers]
    polygons = islands + bridges
    floor = planar_union(polygons, lambda p: any(inside(p, poly) for poly in polygons))
    arena.mesh("FloorIslandsAndThreeCauseways", floor, floor=True)
    for i, loop in enumerate(boundary_loops(floor)):
        # Only the outer shore encloses the middle of the central causeway.
        arena.wall(loop, f"BoundaryIslandCliff{i}", width=0.8,
                   radial_inset=not inside((0, 0), loop))
    for i, (x, y) in enumerate(((-30, 13), (31, -13), (-30, -16))):
        arena.rock(f"CoverIslandOutcrop{i}", (x, y, -0.15), 1.5, 3.4 + i * 0.4)
    # Keep the three causeways and their mouths open; these pockets occupy
    # island ground between crossings, outside the right-island reward disc.
    pockets = [(-22, 8, 1.8, 3.7), (-12, -8, 1.5, 3.1),
               (31, 7, 1.4, 3.4)]
    for i, (x, y, radius, height) in enumerate(pockets):
        arena.rock(f"CoverIslandPocket{i}", (x, y, -0.18), radius, height)
    for name, point in {"Entry": (-20, -14, 0), "Reward": (20, 0, 0),
                        "Gate0": (13, 17, 0), "Gate1": (20, 17, 0),
                        "Gate2": (27, 17, 0), "Safe": (-20, 0, 0)}.items():
        arena.marker(name, point)
    arena.nav = [(-20, -8, 0), (-20, -19, 0), (0, -17, 0), (20, -19, 0),
                 (-20, 0, 0), (0, 0, 0), (20, 0, 0), (-20, 19, 0),
                 (0, 17, 0), (20, 19, 0), (20, -8, 0)]
    vault_radius, vault_y_scale = 46, 0.9
    vault_outline = octagon(vault_radius, y_scale=vault_y_scale)
    # The enclosing octagon must contain the elongated islands, including their
    # diagonal outer corners, not merely the footprint's X/Y extrema.
    enclosure_margin = min(
        ((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]))
        / math.hypot(b[0] - a[0], b[1] - a[1])
        for a, b in zip(vault_outline, vault_outline[1:] + vault_outline[:1])
        for p in floor.vertices
    )
    if enclosure_margin < 2.0:
        raise ValueError(f"Cave enclosure intrudes on island floor: {enclosure_margin}m")
    arena.roof(vault_radius, y_scale=vault_y_scale)
    arena.finish({"footprint": "two elongated octagons with three causeways",
                  "floor_span_m": [72, 52], "island_centers": [[-20, 0, 0], [20, 0, 0]],
                  "bridge_width_m": 8, "bridge_centers_godot_z": [17, 0, -17],
                  "guarded_gap_count": 2, "reward_clear_radius_m": 8,
                  "vault_radius_m": vault_radius, "vault_y_scale": vault_y_scale,
                  "enclosure_floor_min_clearance_m": enclosure_margin,
                  "enclosure_floor_vertices_checked": len(floor.vertices),
                  "entry_clear_line_m": 14,
                  "cover_layout": "island outcrops and inter-causeway pockets; crossings remain open"})


if __name__ == "__main__":
    build()
