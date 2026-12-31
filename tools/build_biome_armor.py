"""Build all 5 unique biome armor sets into skinned Ranger GLBs.

Usage:
    python tools/build_biome_armor.py
    python tools/build_biome_armor.py --paint-only
    python tools/build_biome_armor.py --sets briarwood,sanctuary

Generates 1024x1024 seamless PBR textures (albedo, tangent +Y normal, linear ORM)
for each biome's 4 bespoke materials, then invokes Blender 5.1 once to cut, skin,
validate, and export each set as `assets/characters/armor/ironwood_<set>.glb`
aligned to the exact 65-bone Ranger armature.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import importlib
import json
import math
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS = Path(__file__).resolve().parent
WORK = ROOT / ".runtime" / "biome-armor"
OUT_DIR = ROOT / "assets" / "characters" / "armor"
RANGER = ROOT / "assets" / "characters" / "ironwood_ranger.glb"

ALL_SETS = ("briarwood", "hollow", "sanctuary", "causeway", "gorge")
SLOTS = ("head", "chest", "hands", "legs", "feet")


def _in_blender() -> bool:
    try:
        import bpy  # noqa: F401
        return True
    except ImportError:
        return False


def _load_module(set_id: str):
    if str(TOOLS) not in sys.path:
        sys.path.insert(0, str(TOOLS))
    if _in_blender():
        import types
        for mod_name in ("PIL", "PIL.Image", "PIL.ImageDraw", "PIL.ImageFilter",
                         "scipy", "scipy.ndimage", "scipy.spatial"):
            if mod_name not in sys.modules:
                try:
                    importlib.import_module(mod_name)
                except ImportError:
                    stub = types.ModuleType(mod_name)
                    stub.__getattr__ = lambda _name: None
                    sys.modules[mod_name] = stub
    return importlib.import_module(f"biome_armor_{set_id}")


def _paint_set(set_id: str) -> tuple[str, list[str]]:
    mod = _load_module(set_id)
    out = WORK / set_id
    out.mkdir(parents=True, exist_ok=True)
    maps = mod.paint_textures(out)
    return set_id, list(maps.keys())


def paint_all(sets: tuple[str, ...]) -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=len(sets)) as pool:
        for set_id, keys in pool.map(_paint_set, sets):
            print(f"BIOME_PAINT_OK {set_id}: {', '.join(keys)}", flush=True)


def _validate_piece(piece, rig) -> list[str]:
    problems: list[str] = []
    bones = {b.name for b in rig.data.bones}
    groups = {g.index: g.name for g in piece.vertex_groups}
    used = {name: 0 for name in groups.values()}
    if len(piece.data.vertices) == 0 or len(piece.data.polygons) == 0:
        return [f"{piece.name}: empty mesh"]
    unweighted = 0
    for v in piece.data.vertices:
        total = 0.0
        for entry in v.groups:
            name = groups.get(entry.group)
            if name is None:
                continue
            if name not in bones:
                problems.append(f"{piece.name}: unknown bone {name!r}")
            total += entry.weight
            used[name] += 1
        if len(v.groups) > 4:
            problems.append(f"{piece.name}: vertex {v.index} has >4 weights")
            break
        if total <= 1e-5:
            unweighted += 1
        elif abs(total - 1.0) > 1e-3:
            problems.append(f"{piece.name}: vertex {v.index} weights sum to {total:.4f}")
            break
    if unweighted:
        problems.append(f"{piece.name}: {unweighted} unweighted vertices")
    return problems


def _head_shell(obj, rig) -> dict[str, float]:
    from mathutils import Vector
    frame = rig.data.bones["Head"].matrix_local.inverted()
    origin = Vector((0.0, 0.09, 0.01))
    pts = [frame @ v.co - origin for v in obj.data.vertices]
    radial = max(math.hypot(p.x, p.z) for p in pts)
    below = -min(p.y for p in pts)
    above = max(p.y for p in pts)
    sphere = max(p.length for p in pts)
    return {
        "radial": round(radial, 4),
        "below": round(below, 4),
        "above": round(above, 4),
        "sphere": round(sphere, 4),
    }


def _check_edges(objs: dict, set_id: str) -> list[str]:
    problems: list[str] = []
    # In Blender bind space: X = side, Y = -forward, Z = up (metres).
    chest_xs = [abs(v.co.x) for v in objs["chest"].data.vertices]
    if max(chest_xs) < 0.36:
        problems.append(f"{set_id}: chest outer sleeve |x|={max(chest_xs):.3f} < 0.36")
    legs_zs = [v.co.z for v in objs["legs"].data.vertices]
    if min(legs_zs) > 0.55:
        problems.append(f"{set_id}: legs lowest y={min(legs_zs):.3f} > 0.55")
    feet_zs = [v.co.z for v in objs["feet"].data.vertices]
    if max(feet_zs) < 0.14:
        problems.append(f"{set_id}: feet top y={max(feet_zs):.3f} < 0.14")
    hands_xs = [abs(v.co.x) for v in objs["hands"].data.vertices if abs(v.co.x) > 0.30]
    if not hands_xs:
        problems.append(f"{set_id}: hands missing vertices beyond |x| > 0.30")
    return problems


def _build_in_blender(sets: tuple[str, ...]) -> None:
    import bpy
    from mathutils import Matrix, Vector

    if str(TOOLS) not in sys.path:
        sys.path.insert(0, str(TOOLS))

    from armor_cut import Cut, SIDES, arm, between, hood, leg, lerp, profile, roundel, smooth, spine
    from armor_coats import TORSO, samples
    from armor_limbs import HOSE, glove_pattern, hose
    from prepare_cave_kit import final_material

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.ops.import_scene.gltf(filepath=str(RANGER))
    rig, = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    rig.animation_data_clear()
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    for obj in list(bpy.data.objects):
        if obj != rig:
            bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.view_layer.update()

    glove_pat = glove_pattern()
    helpers = {
        "SIDES": SIDES,
        "arm": arm,
        "between": between,
        "hood": hood,
        "leg": leg,
        "lerp": lerp,
        "profile": profile,
        "roundel": roundel,
        "smooth": smooth,
        "spine": spine,
        "TORSO": TORSO,
        "HOSE": HOSE,
        "hose": hose,
        "samples": samples,
        "Vector": Vector,
    }

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    shells_summary: dict[str, dict[str, float]] = {}

    for set_id in sets:
        mod = _load_module(set_id)
        set_meta = mod.SET_META
        tex_dir = WORK / set_id
        materials = {}
        mat_names = []
        for mat_spec in set_meta["materials"]:
            key = mat_spec["key"]
            mat_name = mat_spec["name"]
            maps = {ch: tex_dir / f"{key}_{ch}.png" for ch in ("albedo", "normal", "orm")}
            if not all(p.exists() for p in maps.values()):
                raise FileNotFoundError(f"Missing PBR maps for {set_id}/{key} in {tex_dir}")
            materials[key] = final_material(mat_name, maps)
            mat_names.append(mat_name)

        cuts = mod.build_pieces(Cut, materials, glove_pat, helpers)
        objs = {}
        piece_meta = {}
        total_tris = 0
        problems: list[str] = []

        for slot in SLOTS:
            if slot not in cuts:
                raise KeyError(f"{set_id}: missing slot {slot!r}")
            node_name = f"Armor_{set_id.capitalize()}_{slot.capitalize()}"
            obj = cuts[slot].finish(node_name, rig, materials)
            objs[slot] = obj
            problems.extend(_validate_piece(obj, rig))
            tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
            total_tris += tris
            piece_meta[node_name] = {
                "slot": slot,
                "triangles": tris,
                "vertices": len(obj.data.vertices),
                "materials": [m.name for m in obj.data.materials],
            }

        problems.extend(_check_edges(objs, set_id))
        if problems:
            raise SystemExit(f"Validation failed for {set_id}:\n  " + "\n  ".join(problems))

        shell = _head_shell(objs["head"], rig)
        shells_summary[set_id] = shell
        print(
            f"BIOME_HEAD_SHELL {set_id} Vector4({shell['radial']}, {shell['below']}, "
            f"{shell['above']}, {shell['sphere']})",
            flush=True,
        )

        for o in bpy.context.selected_objects:
            o.select_set(False)
        rig.select_set(True)
        for obj in objs.values():
            obj.select_set(True)
        bpy.context.view_layer.objects.active = rig

        out_glb = OUT_DIR / f"ironwood_{set_id}.glb"
        bpy.ops.export_scene.gltf(
            filepath=str(out_glb),
            export_format="GLB",
            export_yup=True,
            export_skins=True,
            export_animations=False,
            export_materials="EXPORT",
            export_image_format="AUTO",
            export_tangents=True,
            use_selection=True,
        )

        meta_out = {
            "asset": out_glb.name,
            "set_id": set_id,
            "biome": set_meta["biome"],
            "name": set_meta["name"],
            "materials": mat_names,
            "head_shell": shell,
            "total_triangles": total_tris,
            "pieces": piece_meta,
        }
        out_glb.with_suffix(".json").write_text(json.dumps(meta_out, indent=2) + "\n", encoding="utf-8")
        print(f"BIOME_GLB_OK {set_id} tris={total_tris} -> {out_glb.name}", flush=True)

        # Clean up this set's meshes and materials before the next biome set.
        for obj in objs.values():
            bpy.data.objects.remove(obj, do_unlink=True)
        for mat in materials.values():
            bpy.data.materials.remove(mat, do_unlink=True)
        bpy.data.orphans_purge(do_recursive=True)
        bpy.context.view_layer.update()

    (WORK / "shells.json").write_text(json.dumps(shells_summary, indent=2) + "\n", encoding="utf-8")
    print("BIOME_ARMOR_ALL_DONE", flush=True)


def _parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--paint-only", action="store_true")
    parser.add_argument("--sets", default=",".join(ALL_SETS))
    return parser.parse_args(argv)


def main() -> None:
    args = _parse_args()
    sets = tuple(s.strip() for s in args.sets.split(",") if s.strip())
    if _in_blender():
        _build_in_blender(sets)
        return
    paint_all(sets)
    if args.paint_only:
        return
    if str(TOOLS) not in sys.path:
        sys.path.insert(0, str(TOOLS))
    from build_makeshift_armor import blender_path
    cmd = [
        str(blender_path()),
        "--background",
        "--factory-startup",
        "--python-exit-code", "1",
        "--python", str(Path(__file__).resolve()),
        "--",
        "--sets", ",".join(sets),
    ]
    print("BIOME_BLENDER_START", flush=True)
    subprocess.run(cmd, cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
