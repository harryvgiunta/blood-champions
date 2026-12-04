"""Author the warband's individual faces, hair and tintable colour surfaces.

The warband fields up to eight bodies on one skeleton, so until now the only thing
that told two mercenaries apart was the gear in their hands.  This tool makes the
band a band:

    assets/characters/warband/ironwood_faces.glb      8 faces (head, brows, eyes)
    assets/characters/warband/ironwood_hair.glb       7 cuts + 4 beards fitted to 8 faces
    assets/characters/warband/warband_skin_basecolor.png
    assets/characters/warband/warband_shirt_basecolor.png
    assets/characters/warband/warband_shorts_basecolor.png
    assets/characters/warband/warband_hair_basecolor.png
    assets/characters/warband/warband_beard_<style>.png   (RGBA: the beard's own mask)
    assets/characters/warband/warband_eye_<n>_basecolor.png
    assets/characters/warband/ironwood_warband_looks.json

No downloads or Blender. The Quaternius base is CC0. See assets/characters/LICENSE.txt
for provenance; the shipped derivatives are CC BY-NC-SA 4.0.

Faces
-----
The Ranger's head, brows and eyes are read straight out of
``ironwood_ranger.glb`` in bind space.  A face variant is an analytic warp of
that surface -- jaw width, chin length and width, cheekbones, nose projection and
width, brow ridge, eye spacing, mouth width and lip volume -- windowed to the
*front* of the face, so the braincase, and therefore every helmet and hood the
armour sets draw, stays exactly where the artist put it.  Brows follow the same
field so they keep hugging the brow, and each eyeball is translated rigidly
rather than squashed.  Variants keep the authored UVs, joint indices and skin
weights, so any of them binds to the live rig by repointing its skin.

Hair and beards
---------------
The worn grooms are made by scalp_groom.py and warband_facial_groom.py from
the actual exported Face<N>_Skin positions. Each haircut follows its wearer's
part, crown and ear line; each beard has eight fittings sharing one PBR set.
No geometry for bare/none. The single effective influence is the Head joint.

Surfaces
--------
The worn field layers are painted in bind-space onto the shipped Naked set's UV
charts by ``warband_field_outfit.py``. The established skin, brow, iris and
cloth maps are independent of the embedded groom PBR sets.

Usage:
    python tools/prepare_warband_looks.py
    python tools/prepare_warband_looks.py --field-outfit   # only the four runtime maps
    python tools/prepare_warband_looks.py --groom-only     # no changes to faces/outfit/eyes
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from glb_animation_merge import read_glb, write_glb  # noqa: E402
from warband_field_outfit import cut_hair, field_maps  # noqa: E402
from scalp_groom import HAIR_STYLES, build_hair, hair_maps  # noqa: E402

ROOT = TOOLS.parent
RANGER = ROOT / "assets" / "characters" / "ironwood_ranger.glb"
ARMOUR = ROOT / "assets" / "characters" / "armor"
OUT = ROOT / "assets" / "characters" / "warband"
FACES_GLB = OUT / "ironwood_faces.glb"
HAIR_GLB = OUT / "ironwood_hair.glb"
META = OUT / "ironwood_warband_looks.json"

SKIN_ATLAS = ARMOUR / "ironwood_naked_T_Superhero_Male_Dark.png"
SHIRT_ATLAS = ARMOUR / "ironwood_naked_Naked_Shirt_albedo.png"
SHORTS_ATLAS = ARMOUR / "ironwood_naked_Naked_Shorts_albedo.png"

LUMA = np.array([0.2126, 0.7152, 0.0722])


# --- small maths ------------------------------------------------------------


def smoothstep(edge0: float, edge1: float, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def window(x, low: float, high: float, soft: float = 0.06):
    """One inside ``low..high`` and easing to zero over ``soft`` on both sides."""
    return smoothstep(low - soft, low + soft, x) * (1.0 - smoothstep(high - soft, high + soft, x))


def png_bytes(pixels: np.ndarray) -> bytes:
    buffer = io.BytesIO()
    Image.fromarray(np.clip(np.round(pixels * 255.0), 0, 255).astype(np.uint8),
                    "RGBA" if pixels.shape[2] == 4 else "RGB").save(buffer, format="PNG")
    return buffer.getvalue()


def srgb_to_linear(a: np.ndarray) -> np.ndarray:
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(a: np.ndarray) -> np.ndarray:
    a = np.clip(a, 0.0, 1.0)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1.0 / 2.4) - 0.055)


def hex_of(linear_rgb: np.ndarray) -> str:
    srgb = np.clip(linear_to_srgb(np.asarray(linear_rgb, dtype=np.float64)), 0.0, 1.0)
    return "#" + "".join("%02x" % int(round(value * 255.0)) for value in srgb)


def save_png(path: Path, pixels: np.ndarray) -> None:
    """Write an RGB or RGBA array, whichever the caller built."""
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.clip(np.round(pixels * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(data, "RGBA" if pixels.shape[2] == 4 else "RGB").save(path)


# --- glTF io ----------------------------------------------------------------


COMPONENT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16,
             5125: np.uint32, 5126: np.float32}
COMPONENT_GLTF = {np.dtype(np.int8): 5120, np.dtype(np.uint8): 5121, np.dtype(np.int16): 5122,
                  np.dtype(np.uint16): 5123, np.dtype(np.uint32): 5125,
                  np.dtype(np.float32): 5126}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def read_accessor(doc: dict, blob: bytearray, index: int) -> np.ndarray:
    accessor = doc["accessors"][index]
    view = doc["bufferViews"][accessor["bufferView"]]
    dtype = np.dtype(COMPONENT[accessor["componentType"]])
    count = accessor["count"]
    width = WIDTH[accessor["type"]]
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    stride = view.get("byteStride")
    span = width * dtype.itemsize
    if stride and stride != span:
        raw = np.frombuffer(bytes(blob), dtype=np.uint8, count=(count - 1) * stride + span,
                            offset=start)
        raw = raw.reshape(count, stride)[:, :span]
        data = np.ascontiguousarray(raw).view(dtype).reshape(count, width)
    else:
        data = np.frombuffer(bytes(blob), dtype=dtype, count=count * width,
                             offset=start).reshape(count, width)
    if accessor.get("normalized") and dtype != np.float32:
        data = data.astype(np.float64) / np.iinfo(dtype).max
    return np.ascontiguousarray(data)


def accessor_data(doc: dict, blob: bytearray, index: int) -> np.ndarray:
    data = read_accessor(doc, blob, index)
    return data.reshape(-1) if data.shape[1] == 1 else data


class Blob:
    """A fresh binary chunk that new accessors and images are appended to."""

    def __init__(self) -> None:
        self.data = bytearray()
        self.views: list[dict] = []
        self.accessors: list[dict] = []

    def _pad(self, align: int = 4) -> None:
        while len(self.data) % align:
            self.data.append(0)

    def add_view(self, payload: bytes, target: int | None = None) -> int:
        self._pad()
        view = {"buffer": 0, "byteOffset": len(self.data), "byteLength": len(payload)}
        if target is not None:
            view["target"] = target
        self.data.extend(payload)
        self.views.append(view)
        return len(self.views) - 1

    def add(self, array: np.ndarray, kind: str, component: int | None = None,
            target: int | None = 34962, bounds: bool = False) -> int:
        array = np.ascontiguousarray(array)
        dtype = np.dtype(COMPONENT[component]) if component is not None else np.dtype(array.dtype)
        if dtype == np.dtype(np.float64):
            dtype = np.dtype(np.float32)
        view = self.add_view(array.astype(dtype, copy=False).tobytes(), target)
        accessor = {"bufferView": view, "componentType": COMPONENT_GLTF[dtype],
                    "count": int(array.shape[0]), "type": kind}
        if bounds:
            accessor["min"] = np.min(array, axis=0).astype(np.float64).tolist()
            accessor["max"] = np.max(array, axis=0).astype(np.float64).tolist()
        self.accessors.append(accessor)
        return len(self.accessors) - 1


# --- the Ranger's head ------------------------------------------------------


class Head:
    """The authoring source: the shipped head, brows and eyes in bind space."""

    PARTS = (("head", "Ranger_Head_SuperHero_Male"),
             ("brows", "Ranger_Head_Eyebrows"),
             ("eyes", "Ranger_Head_Eyes"))

    def __init__(self) -> None:
        doc, blob = read_glb(RANGER)
        self.doc = doc
        self.blob = blob
        by_name = {node.get("name"): index for index, node in enumerate(doc["nodes"])}
        self.part = {}
        for key, node_name in self.PARTS:
            primitive = doc["meshes"][doc["nodes"][by_name[node_name]]["mesh"]]["primitives"][0]
            attributes = primitive["attributes"]
            self.part[key] = {
                "position": accessor_data(doc, blob, attributes["POSITION"]).astype(np.float64),
                "normal": accessor_data(doc, blob, attributes["NORMAL"]).astype(np.float64),
                "uv": accessor_data(doc, blob, attributes["TEXCOORD_0"]).astype(np.float64),
                "joints": accessor_data(doc, blob, attributes["JOINTS_0"]).astype(np.uint16),
                "weights": accessor_data(doc, blob, attributes["WEIGHTS_0"]).astype(np.float64),
                "indices": accessor_data(doc, blob, primitive["indices"]).astype(np.int64),
            }
        self.skin = doc["skins"][0]
        self.ibm = read_accessor(doc, blob, self.skin["inverseBindMatrices"]).reshape(-1, 16)
        head = self.part["head"]["position"]
        eyes = self.part["eyes"]["position"]
        self.top = float(head[:, 1].max())
        self.neck = float(head[:, 1].min())
        self.half_width = float(np.abs(head[:, 0]).max())
        self.nose = head[int(np.argmax(head[:, 2]))]
        front = head[head[:, 2] > 0.06]
        self.chin = front[int(np.argmin(front[:, 1]))]
        self.eye_centre = (eyes.min(axis=0) + eyes.max(axis=0)) * 0.5
        self.back = float(head[:, 2].min())
        self.chin_y = float(self.chin[1])
        self.face_height = self.top - self.chin_y
        self.mouth = np.array([0.0,
                               self.chin_y + 0.30 * (float(self.eye_centre[1]) - self.chin_y),
                               float(self.nose[2]) - 0.012])
        self.head_joint = self.joint_of("Head")

    def joint_of(self, bone: str) -> int:
        node = [index for index, item in enumerate(self.doc["nodes"])
                if item.get("name") == bone][0]
        return int(self.skin["joints"].index(node))

    def image_bytes(self, name: str) -> bytes:
        for image in self.doc["images"]:
            if image.get("name") == name:
                view = self.doc["bufferViews"][image["bufferView"]]
                start = view.get("byteOffset", 0)
                return bytes(self.blob[start:start + view["byteLength"]])
        raise KeyError(name)


# --- face variants ----------------------------------------------------------


FACE_VARIANTS = [
    # jaw, chin, chin_w, cheek, nose_proj, nose_w, brow, eye_gap, mouth, lip
    {"name": "Sharp", "jaw": -0.055, "chin": 0.011, "chin_w": -0.030, "cheek": 0.0035,
     "nose_proj": 0.006, "nose_w": -0.10, "brow": 0.0015, "eye_gap": 0.0000,
     "mouth": -0.05, "lip": 0.0000},
    {"name": "Broad", "jaw": 0.075, "chin": 0.000, "chin_w": 0.055, "cheek": 0.0055,
     "nose_proj": -0.002, "nose_w": 0.16, "brow": 0.0045, "eye_gap": 0.0010,
     "mouth": 0.06, "lip": 0.0012},
    {"name": "Long", "jaw": -0.020, "chin": 0.016, "chin_w": -0.010, "cheek": -0.0030,
     "nose_proj": 0.003, "nose_w": -0.02, "brow": 0.0005, "eye_gap": -0.0012,
     "mouth": -0.02, "lip": 0.0000},
    {"name": "Round", "jaw": 0.040, "chin": -0.008, "chin_w": 0.060, "cheek": 0.0080,
     "nose_proj": -0.004, "nose_w": 0.08, "brow": -0.0020, "eye_gap": 0.0008,
     "mouth": 0.000, "lip": 0.0018},
    {"name": "Heavy", "jaw": 0.025, "chin": 0.004, "chin_w": 0.015, "cheek": 0.0020,
     "nose_proj": 0.008, "nose_w": 0.02, "brow": 0.0070, "eye_gap": 0.0020,
     "mouth": 0.02, "lip": 0.0020},
    {"name": "Wide", "jaw": 0.020, "chin": -0.004, "chin_w": 0.010, "cheek": 0.0110,
     "nose_proj": -0.001, "nose_w": 0.04, "brow": 0.0010, "eye_gap": 0.0015,
     "mouth": 0.03, "lip": 0.0005},
    {"name": "Fine", "jaw": -0.030, "chin": 0.006, "chin_w": -0.020, "cheek": 0.0010,
     "nose_proj": -0.006, "nose_w": -0.12, "brow": -0.0030, "eye_gap": -0.0018,
     "mouth": -0.06, "lip": -0.0015},
    {"name": "Hooked", "jaw": -0.035, "chin": 0.008, "chin_w": -0.010, "cheek": 0.0040,
     "nose_proj": 0.011, "nose_w": -0.06, "brow": 0.0030, "eye_gap": 0.0005,
     "mouth": -0.01, "lip": 0.0025},
]


def face_warp(points: np.ndarray, head: Head, prm: dict) -> np.ndarray:
    """Displace face vertices by one variant, confined to the front of the face."""
    x = points[:, 0].copy()
    y = points[:, 1].copy()
    z = points[:, 2].copy()
    u = x / head.half_width
    t = (y - head.chin_y) / head.face_height
    front = smoothstep(-0.020, 0.020, z) * window(t, -0.05, 0.92, 0.08)

    jaw = window(t, 0.02, 0.32, 0.09) * front
    x = x * (1.0 + prm["jaw"] * jaw * (0.30 + 0.85 * np.abs(u)))

    chin = window(t, -0.02, 0.15, 0.055) * smoothstep(-0.030, 0.020, z)
    y = y - prm["chin"] * chin
    x = x * (1.0 + prm["chin_w"] * chin)

    cheek = window(t, 0.34, 0.52, 0.07) * window(np.abs(u), 0.22, 0.88, 0.10) * front
    x = x + np.sign(x) * prm["cheek"] * cheek

    nose = np.exp(-(u / 0.19) ** 2) * window(t, 0.26, 0.47, 0.05) * smoothstep(0.0, 0.03, z)
    z = z + prm["nose_proj"] * nose
    x = x * (1.0 + prm["nose_w"] * nose)

    brow = window(t, 0.54, 0.70, 0.055) * front \
        * (0.35 + 0.65 * window(np.abs(u), 0.0, 0.75, 0.10))
    y = y + prm["brow"] * brow
    z = z + 0.55 * prm["brow"] * brow

    eye = np.exp(-((t - 0.615) / 0.075) ** 2) * front * window(np.abs(u), 0.0, 0.80, 0.10)
    x = x + np.sign(x) * prm["eye_gap"] * eye

    mouth = window(t, 0.13, 0.24, 0.045) * np.exp(-(u / 0.35) ** 2) * smoothstep(0.0, 0.03, z)
    x = x * (1.0 + prm["mouth"] * mouth)
    z = z + prm["lip"] * mouth

    return np.stack([x, y, z], axis=1)


def rigid_eye_offset(points: np.ndarray, head: Head, prm: dict) -> np.ndarray:
    """Translate each eyeball by the warped position of its own centre."""
    out = points.copy()
    for side in (-1.0, 1.0):
        mask = np.sign(points[:, 0]) == side
        if not np.any(mask):
            continue
        centre = points[mask].mean(axis=0)
        out[mask] += face_warp(centre[None, :], head, prm)[0] - centre
    return out


# --- growing meshes ---------------------------------------------------------


class Builder:
    """Positions, normals, uvs and triangles; every face is fan-triangulated."""

    def __init__(self) -> None:
        self.pos: list[np.ndarray] = []
        self.nrm: list[np.ndarray] = []
        self.uv: list[np.ndarray] = []
        self.tri: list[np.ndarray] = []
        self.count = 0

    def add(self, pos: np.ndarray, nrm: np.ndarray, uv: np.ndarray) -> int:
        base = self.count
        self.pos.append(np.asarray(pos, dtype=np.float64))
        self.nrm.append(np.asarray(nrm, dtype=np.float64))
        self.uv.append(np.asarray(uv, dtype=np.float64))
        self.count += len(pos)
        return base

    def face(self, indices) -> None:
        indices = np.asarray(indices, dtype=np.int64)
        for corner in range(1, len(indices) - 1):
            self.tri.append(np.array([indices[0], indices[corner], indices[corner + 1]]))

    def arrays(self):
        return (np.concatenate(self.pos), np.concatenate(self.nrm),
                np.concatenate(self.uv), np.concatenate(self.tri))

    def triangles(self) -> int:
        return int(sum(len(tri) for tri in self.tri))


# --- styles -----------------------------------------------------------------


BEARD_STYLES = [{"name": name} for name in ("None", "Moustache", "Stubble", "Chinstrap", "Full")]

## Eight entries per palette: the warband deploys at most eight bodies, and the
## rig walks each palette by id, so a full deployment fields eight different skins,
## eight shirts and eight pairs of shorts instead of eight men in one colour.
##
## Index 0 of the three cloth/skin palettes is the *measured base* of the shipped
## texture, written by the tool below, so an untinted mercenary looks exactly as he
## shipped; the other seven are the variation.
TONES = {
    "skin": ["#eec3a2", "#f2d8c6", "#e2bb9c", "#d9ab84", "#c6956c", "#a97446",
             "#8a5c38", "#69452b"],
    "shirt": ["#c7bfae", "#a4552f", "#3f4e6b", "#5c6440", "#b98a3c", "#4a4643",
              "#8c3a34", "#6d8494"],
    "shorts": ["#5e5a55", "#6b543c", "#4f5a3f", "#33394b", "#2c2a28", "#6a3b30",
               "#8a7350", "#423d38"],
    "hair": ["#1b1715", "#3a2617", "#55402a", "#6e3a22", "#a98a58", "#8c4423",
             "#8f8b86", "#cfc3ad"],
}
EYE_TONES = ["#6b4a2a", "#7a6a33", "#4d6b45", "#557084", "#2f2a26"]


def veiled(rgb_u8: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Divide authored detail by the colour that carries it.

    The result keeps the artist's structure - pores, folds, weave, grime, lips -
    and loses the hue, so one texture serves every tone through ``albedo_color``.
    The base colour is the mean of the brightest fifth: the flat lit surface.
    """
    linear = srgb_to_linear(rgb_u8.astype(np.float64) / 255.0)
    luma = linear @ LUMA
    bright = luma >= np.percentile(luma, 80.0)
    base = np.maximum(linear[bright].mean(axis=0), 1e-4)
    detail = np.clip(linear / base, 0.0, 1.0)
    # The paint's own blush and lip red are kept only partly: a deep-skinned
    # mercenary with the pale character's pink cheeks reads as sunburn, while the
    # structure that makes the face a face - lips, nose, knuckles, nails - is in
    # the luminance and survives untouched.
    return linear_to_srgb(detail * 0.45 + (detail @ LUMA)[:, :, None] * 0.55), base


def hair_albedo(size: int = 256) -> np.ndarray:
    """A painterly map for hair: broad, soft locks and nothing drawn on it.

    An earlier pass baked fine strands (and a normal map of them). At the distance
    this game is played from those read as scratches etched over the skull - a
    spiderweb of thin bright lines - so the map is now a handful of large, soft
    lobes, the way a hair mass is blocked in by hand, and the fine detail lives in
    the geometry's own clumps.
    """
    rng = np.random.default_rng(20240611)
    u = np.arange(size) / size
    texture = np.zeros((size, size))
    for _ in range(26):
        # Locks run down the sheet (v), so each lobe is a soft, elongated ellipse.
        cx, cy = rng.random(), rng.random()
        rx = 0.05 + rng.random() * 0.10
        ry = 0.10 + rng.random() * 0.22
        dx = np.minimum(np.abs(u - cx), 1.0 - np.abs(u - cx)) / rx
        dy = np.abs(u - cy) / ry
        texture += (0.5 + 0.5 * np.cos(np.clip(dx * dx + dy * dy, 0.0, 4.0) * math.pi * 0.5)) \
            * (0.4 + 0.6 * rng.random())
    texture -= texture.min()
    texture /= max(texture.max(), 1e-6)
    albedo = (0.84 + 0.16 * texture)[:, :, None].repeat(3, axis=2)
    return np.clip(albedo, 0.0, 1.0)


# --- writing GLBs -----------------------------------------------------------


def write_asset(path: Path, head: Head, pieces: list[dict], images: list[tuple[str, bytes]],
                materials: list[dict], bones: int = 66) -> dict:
    """One skinned GLB: the Ranger's own skeleton, fresh meshes and materials."""
    nodes = []
    for index in range(bones):
        node = json.loads(json.dumps(head.doc["nodes"][index]))
        node.pop("mesh", None)
        node.pop("skin", None)
        nodes.append(node)
    armature_index = len(nodes)
    nodes.append({"name": "Armature", "children": [65]})
    blob = Blob()
    skin = {"joints": list(head.skin["joints"]),
            "inverseBindMatrices": blob.add(head.ibm, "MAT4", target=None),
            "name": "Armature"}
    meshes, mesh_nodes = [], []
    joint_column = np.full((1, 4), head.head_joint, dtype=np.uint16)
    for piece in pieces:
        builder = piece["builder"]
        if builder.triangles() == 0:
            continue
        pos, nrm, uv, tri = builder.arrays()
        rigid = bool(piece.get("rigid"))
        joints = np.repeat(joint_column, len(pos), axis=0) if rigid else piece["joints"]
        weights = (np.tile(np.array([1.0, 0.0, 0.0, 0.0]), (len(pos), 1)) if rigid
                   else piece["weights"])
        attributes = {
            "POSITION": blob.add(pos, "VEC3", bounds=True),
            "NORMAL": blob.add(nrm, "VEC3"),
            "TEXCOORD_0": blob.add(uv, "VEC2"),
            "JOINTS_0": blob.add(joints.astype(np.uint16), "VEC4", component=5123),
            "WEIGHTS_0": blob.add(np.asarray(weights, dtype=np.float64), "VEC4"),
        }
        meshes.append({"name": piece["name"], "primitives": [{
            "attributes": attributes,
            "indices": blob.add(tri.reshape(-1).astype(np.uint32), "SCALAR",
                                component=5125, target=34963),
            "material": int(piece["material"]), "mode": 4}]})
        mesh_nodes.append({"name": piece["name"], "mesh": len(meshes) - 1, "skin": 0})
    nodes[armature_index]["children"] = [65] + [len(nodes) + index
                                                for index in range(len(mesh_nodes))]
    nodes.extend(mesh_nodes)

    image_docs, textures = [], []
    for name, payload in images:
        image_docs.append({"name": name, "mimeType": "image/png",
                           "bufferView": blob.add_view(payload)})
        textures.append({"sampler": 0, "source": len(image_docs) - 1})
    material_docs = []
    for spec in materials:
        item = {"name": spec["name"], "doubleSided": bool(spec.get("double_sided", False)),
                "pbrMetallicRoughness": {
                    "metallicFactor": 0.0,
                    "roughnessFactor": float(spec.get("roughness", 0.8)),
                    "baseColorTexture": {"index": int(spec["albedo"])}}}
        if "normal" in spec:
            item["normalTexture"] = {"index": int(spec["normal"])}
        if "orm" in spec:
            orm = {"index": int(spec["orm"])}
            item["pbrMetallicRoughness"]["metallicRoughnessTexture"] = orm
            item["occlusionTexture"] = orm
        if spec.get("alpha"):
            # Depth-writing cutout: fine tips, no alpha-sort dependency.
            item["alphaMode"] = "MASK"
            item["alphaCutoff"] = 0.5
        material_docs.append(item)
    document = {
        "asset": {"version": "2.0",
                  "generator": "Ironwood warband looks (tools/prepare_warband_looks.py)"},
        "scene": 0,
        "scenes": [{"name": "Scene", "nodes": [armature_index]}],
        "nodes": nodes,
        "skins": [skin],
        "materials": material_docs,
        "meshes": meshes,
        "textures": textures,
        "images": image_docs,
        "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
        "accessors": blob.accessors,
        "bufferViews": blob.views,
        "buffers": [{"byteLength": 0}],
    }
    write_glb(path, document, blob.data)
    return {"nodes": len(nodes), "meshes": len(meshes), "materials": len(material_docs),
            "images": len(image_docs), "bytes": path.stat().st_size,
            "triangles": int(sum(piece["builder"].triangles() for piece in pieces))}


def iris_variants(rgb_u8: np.ndarray) -> list[np.ndarray]:
    """Recolour the authored brown iris into a handful of eye colours."""
    linear = srgb_to_linear(rgb_u8.astype(np.float64) / 255.0)
    luma = linear @ LUMA
    saturation = linear.max(axis=2) - linear.min(axis=2)
    iris = saturation > 0.06
    shape = np.clip(luma / 0.20, 0.0, 1.6)
    out = []
    for tone in EYE_TONES:
        tint = srgb_to_linear(np.array([[int(tone[1:3], 16), int(tone[3:5], 16),
                                         int(tone[5:7], 16)]], dtype=np.float64) / 255.0)[0]
        coloured = tint[None, None, :] * shape[:, :, None]
        out.append(linear_to_srgb(np.where(iris[:, :, None], coloured, linear)))
    return out


def field_surfaces():
    skin_body, skin_base = veiled(np.asarray(Image.open(SKIN_ATLAS).convert("RGB")))
    skin_head = np.asarray(Image.fromarray(
        np.clip(np.round(skin_body * 255.0), 0, 255).astype(np.uint8))
        .resize((1024, 1024), Image.LANCZOS)).astype(np.float64) / 255.0
    shirt, shirt_base = veiled(np.asarray(Image.open(SHIRT_ATLAS).convert("RGB")))
    shorts, shorts_base = veiled(np.asarray(Image.open(SHORTS_ATLAS).convert("RGB")))
    doc, blob = read_glb(ARMOUR / "ironwood_naked.glb")
    skin_body, shirt, shorts = field_maps(doc, blob, read_accessor, skin_body, shirt, shorts)
    save_png(OUT / "warband_skin_basecolor.png", skin_body)
    save_png(OUT / "warband_shirt_basecolor.png", shirt)
    save_png(OUT / "warband_shorts_basecolor.png", shorts)
    save_png(OUT / "warband_hair_basecolor.png", cut_hair())
    return skin_head, skin_base, shirt_base, shorts_base


def write_groom(head: Head, meta: dict) -> None:
    from warband_facial_groom import build_beard, beard_maps, GROOM_METADATA

    doc, blob = read_glb(FACES_GLB)
    source = {node["name"]: doc["meshes"][node["mesh"]]["primitives"][0]
              for node in doc["nodes"] if "mesh" in node}
    faces = []
    for i in range(len(FACE_VARIANTS)):
        prim = source[f"Face{i+1}_Skin"]
        if not np.array_equal(accessor_data(doc, blob, prim["indices"]), head.part["head"]["indices"]):
            raise ValueError(f"Face{i+1}_Skin has incompatible scalp topology")
        faces.append(accessor_data(doc, blob, prim["attributes"]["POSITION"]).astype(np.float64))

    pieces, images, materials, textures, measurements = [], [], [], [], {}

    def material(name, prefix, maps):
        first = len(images)
        for suffix, pixels in zip(("Pigment", "Normal", "ORM"), maps, strict=True):
            ident = prefix + "_" + suffix
            images.append((ident, png_bytes(pixels)))
            textures.append({"image": ident, "size": [pixels.shape[1], pixels.shape[0]]})
        materials.append({"name": name, "albedo": first, "normal": first+1, "orm": first+2,
                          "roughness": 1., "alpha": True, "double_sided": False})
        return len(materials)-1

    def add(name, surface, builder, face):
        p, n, uv, tris = builder.arrays()
        if len(tris.reshape(-1)) % 3 or not (np.isfinite(p).all() and np.isfinite(n).all()
                                               and np.isfinite(uv).all()):
            raise ValueError(f"Invalid groom geometry for {name}")
        pieces.append({"name": name, "builder": builder, "material": surface, "rigid": True})
        measurements[name] = {"fit": f"Face{face+1}_Skin", "vertices": len(p),
                              "triangles": tris.size//3, "bounds_m": [p.min(axis=0).round(6).tolist(),
                                                                      p.max(axis=0).round(6).tolist()]}
        if hasattr(builder, "support_clearance_mm"):
            measurements[name]["min_support_clearance_mm_at_centres_and_edges"] = builder.support_clearance_mm

    hair_mat = material("Warband_Hair_Mass", "Warband_Scalp", hair_maps())
    for index, style in enumerate(HAIR_STYLES):
        if not style.get("bare"):
            # WarbandLooks.profile_for chooses (face+2)%8, so a cut has one
            # real wearer even as the roster wraps. Beards are independent.
            face = (index - 2) % len(faces)
            add("Hair_" + style['name'], hair_mat, build_hair(head, style, faces[face], Builder), face)
    for style in BEARD_STYLES[1:]:
        maps = beard_maps(head, style)
        prefix = "Warband_Beard_" + style['name']
        mat = material("Warband_Beard", prefix, maps)
        save_png(OUT / ("warband_beard_%s.png" % style['name'].lower()), maps[0])
        for i, face in enumerate(faces):
            add(f"Beard_{style['name']}_Face{i+1}", mat, build_beard(head, style, face, Builder), i)

    stats = write_asset(HAIR_GLB, head, pieces, images, materials)
    meta["files"][HAIR_GLB.name] = stats
    meta["hair"] = HAIR_STYLES
    meta["beards"] = BEARD_STYLES
    meta["groom"] = {
        "command": "python tools/prepare_warband_looks.py --groom-only",
        "requires": ["Python 3.10+", "numpy", "Pillow", FACES_GLB.name, RANGER.name],
        "fit_source_sha256": hashlib.sha256(FACES_GLB.read_bytes()).hexdigest(),
        "authors": ["tools/scalp_groom.py", "tools/warband_facial_groom.py"],
        "licence": "Shipped derivatives CC BY-NC-SA 4.0; Quaternius CC0 inputs, assets/characters/LICENSE.txt",
        "basis": "metres, +Y up, +Z forward; Ranger bind-space, rigid Head; no clips",
        "import": "Embedded images, generated tangents, named skins; retain the imported cutout materials when tinting",
        "channels": "RGBA sRGB pigment and linear coverage; glTF tangent normal (+Y); linear ORM (AO, roughness, metal=0)",
        "facial": GROOM_METADATA, "textures": textures, "pieces": measurements,
    }
    META.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"WARBAND_GROOM {stats['meshes']} meshes, {stats['triangles']} triangles in library, {stats['bytes']} bytes")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--field-outfit", action="store_true")
    group.add_argument("--groom-only", action="store_true")
    args = parser.parse_args()
    if args.groom_only:
        write_groom(Head(), json.loads(META.read_text(encoding="utf-8")))
        return 0
    skin_head, skin_base, shirt_base, shorts_base = field_surfaces()
    if args.field_outfit:
        print("WARBAND_FIELD_OUTFIT painted shirt, shorts, skin and hair")
        return 0
    head = Head()
    # The unconfigured face/hair assets keep their original embedded defaults.
    # An archer with a look uses the external field textures instead.
    save_png(OUT / "warband_skin_head_basecolor.png", skin_head)
    default_hair = png_bytes(hair_albedo())

    iris_source = np.asarray(Image.open(io.BytesIO(head.image_bytes("T_Eye_Brown")))
                             .convert("RGB"))
    for index, iris in enumerate(iris_variants(iris_source)):
        save_png(OUT / ("warband_eye_%d_basecolor.png" % index), iris)

    # -- faces --------------------------------------------------------------
    face_images = [
        ("Warband_Skin_Head", (OUT / "warband_skin_head_basecolor.png").read_bytes()),
        ("Warband_Skin_Normal", head.image_bytes("T_Superhero_Male_Normal")),
        ("Warband_Hair", default_hair),
        ("Warband_Eye_Normal", head.image_bytes("T_Eye_Normal_png")),
    ] + [("Warband_Eye_%d" % index, (OUT / ("warband_eye_%d_basecolor.png" % index)).read_bytes())
         for index in range(len(EYE_TONES))]
    face_texture = {name: index for index, (name, _payload) in enumerate(face_images)}
    face_materials = [
        {"name": "Warband_Skin", "albedo": face_texture["Warband_Skin_Head"],
         "normal": face_texture["Warband_Skin_Normal"], "roughness": 0.75},
        {"name": "Warband_Hair", "albedo": face_texture["Warband_Hair"], "roughness": 0.90,
         "double_sided": True},
    ] + [{"name": "Warband_Eye_%d" % index, "albedo": face_texture["Warband_Eye_%d" % index],
          "normal": face_texture["Warband_Eye_Normal"], "roughness": 0.25,
          "double_sided": True} for index in range(len(EYE_TONES))]
    skin_material, hair_material, eye_material = 0, 1, 2

    face_pieces = []
    for index, prm in enumerate(FACE_VARIANTS):
        warped = {
            "head": face_warp(head.part["head"]["position"], head, prm),
            "brows": face_warp(head.part["brows"]["position"], head, prm),
            "eyes": rigid_eye_offset(head.part["eyes"]["position"], head, prm),
        }
        for key, suffix, material in (("head", "Skin", skin_material),
                                      ("brows", "Brows", hair_material),
                                      ("eyes", "Eyes", eye_material)):
            source = head.part[key]
            builder = Builder()
            builder.add(warped[key], source["normal"], source["uv"])
            builder.tri.append(source["indices"].reshape(-1, 3))
            face_pieces.append({"name": "Face%d_%s" % (index + 1, suffix), "builder": builder,
                                "material": material, "joints": source["joints"],
                                "weights": source["weights"]})
    face_stats = write_asset(FACES_GLB, head, face_pieces, face_images, face_materials)

    # -- metadata -----------------------------------------------------------
    TONES["skin"][0] = hex_of(skin_base)
    TONES["shirt"][0] = hex_of(shirt_base)
    TONES["shorts"][0] = hex_of(shorts_base)
    meta = {
        "asset": "warband looks",
        "tool": "tools/prepare_warband_looks.py",
        "command": "python tools/prepare_warband_looks.py",
        "source": "assets/characters/ironwood_ranger.glb (head, brows, eyes) and the "
                  "naked set's own atlases in assets/characters/armor/",
        "licence": "Derived from the CC0 Quaternius Universal Base Characters pack; see "
                   "assets/characters/LICENSE.txt",
        "head": {"chin_y": round(head.chin_y, 5), "top_y": round(head.top, 5),
                 "half_width": round(head.half_width, 5), "back_z": round(head.back, 5),
                 "nose_tip": [round(float(value), 5) for value in head.nose],
                 "eye_centre": [round(float(value), 5) for value in head.eye_centre],
                 "mouth": [round(float(value), 5) for value in head.mouth],
                 "head_joint": head.head_joint},
        "faces": [dict(variant) for variant in FACE_VARIANTS],
        "hair": [dict(style) for style in HAIR_STYLES],
        "beards": [dict(style) for style in BEARD_STYLES],
        "tones": TONES,
        "eye_tones": EYE_TONES,
        "veil": {"skin": [round(float(value), 4) for value in skin_base],
                 "shirt": [round(float(value), 4) for value in shirt_base],
                 "shorts": [round(float(value), 4) for value in shorts_base]},
        "files": {FACES_GLB.name: face_stats},
    }
    write_groom(head, meta)
    print(f"WARBAND_LOOKS faces={len(FACE_VARIANTS)} face_tris={face_stats['triangles']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
