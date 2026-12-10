"""Pure read-only source slices and GLB animation fingerprints for the review index."""
from __future__ import annotations
import hashlib
import json
import re
import struct
import textwrap


def checksum(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def normalized(source):
    return "\n".join(line.rstrip() for line in textwrap.dedent(source).splitlines()
                     if line.strip() and not line.lstrip().startswith("#"))


def functions(source):
    """Top-level authored function bodies; no attempted controller call-graph inference."""
    lines = source.splitlines()
    starts = [(i, re.match(r"(?:static )?func (\w+)\(", line)) for i, line in enumerate(lines)]
    result = {}
    for index, match in starts:
        if not match:
            continue
        end = index + 1
        while end < len(lines) and (not lines[end].strip() or lines[end][0].isspace() or lines[end].startswith("#")):
            end += 1
        result[match[1]] = "\n".join(lines[index:end])
    return result


def art_closure(source, roots):
    """Resolve local authored emitter functions/classes, never actor/controller code."""
    blocks = functions(source)
    lines = source.splitlines()
    class_names = set()
    for index, line in enumerate(lines):
        match = re.match(r"class (\w+)", line)
        if not match:
            continue
        end = index + 1
        while end < len(lines) and (not lines[end].strip() or lines[end][0].isspace() or lines[end].startswith("#")):
            end += 1
        class_names.add(match[1])
        blocks[match[1]] = "\n".join(lines[index:end])
    selected = {}
    pending = list(roots)
    while pending:
        name = pending.pop()
        if name in selected or name not in blocks:
            continue
        body = normalized(blocks[name])
        selected[name] = body
        calls = set(re.findall(r"\b(\w+)\s*\(", body))
        calls.update(class_names & set(re.findall(r"\b\w+\b", body)))
        pending.extend(calls - selected.keys())
    return selected


def constant_ids(source, name):
    match = re.search(r"\bconst\s+" + re.escape(name) + r"\s*(?::=|=)\s*\[([^]]*)\]", source, re.S)
    return set(re.findall(r'"([^"\n]+)"', match[1])) if match else set()


def action_matches(source, action):
    """Keep authored match-id branches for one action, retaining shared method code.

    Only literal match-id arms are specialized. Unknown expressions remain in the
    slice and must not be interpreted as proven per-action dependency closure.
    """
    lines = source.expandtabs(4).splitlines()
    result = []
    i = 0
    matched = False
    while i < len(lines):
        line = lines[i]
        if not re.match(r"\s*match id\s*:\s*$", line):
            result.append(line)
            i += 1
            continue
        level = len(line) - len(line.lstrip())
        result.append(line)
        i += 1
        while i < len(lines):
            branch = lines[i]
            if not branch.strip():
                i += 1
                continue
            indent = len(branch) - len(branch.lstrip())
            if indent <= level:
                break
            start = i
            i += 1
            while i < len(lines) and (not lines[i].strip() or len(lines[i]) - len(lines[i].lstrip()) > indent):
                i += 1
            labels = re.findall(r'"([^"\n]+)"', branch)
            if action in labels or branch.strip() == "_:":
                result.extend(lines[start:i])
                matched = matched or action in labels
    return normalized("\n".join(result)), matched


def palette_entries(source, action):
    # Only this action's authored colour/core records, not neighbouring palette rows.
    return re.findall(r'"' + re.escape(action) + r'"\s*:\s*(Color\([^)]*\)|"[^"\n]*")', source)


def glb_animations(data):
    """Fingerprint each GLB animation's actual accessor bytes and target hierarchy.

    Ignores buffer offsets, accessor indices, JSON ordering and unrelated meshes.
    Sparse accessors, strided buffers and interpolation modes retain their evidence.
    This is authored animation evidence, not procedural pose/controller equivalence.
    """
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError("Expected a binary glTF resource")
    version, length = struct.unpack_from("<II", data, 4)
    if version != 2 or length > len(data):
        raise ValueError("Unsupported or truncated GLB")
    document = None
    binary = memoryview(b"")
    position = 12
    while position + 8 <= length:
        size, kind = struct.unpack_from("<II", data, position)
        position += 8
        if kind == 0x4E4F534A:
            document = json.loads(data[position:position + size])
        elif kind == 0x004E4942:
            binary = memoryview(data)[position:position + size]
        position += size
    if document is None:
        raise ValueError("GLB has no JSON chunk")
    widths = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}
    counts = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}
    cache = {}

    def buffer_bytes(view_index, byte_offset, count, element_size):
        view = document["bufferViews"][view_index]
        if view.get("buffer", 0) != 0:
            raise ValueError("External animation buffer is not embedded in GLB")
        start = view.get("byteOffset", 0) + byte_offset
        stride = view.get("byteStride", element_size)
        h = hashlib.sha256()
        for index in range(count):
            at = start + index * stride
            if at + element_size > len(binary):
                raise ValueError("Animation accessor exceeds binary chunk")
            h.update(binary[at:at + element_size])
        return h.hexdigest()

    def accessor(index):
        if index in cache:
            return cache[index]
        value = document["accessors"][index]
        size = widths[value["componentType"]] * counts[value["type"]]
        record = {k: value[k] for k in ("type", "componentType", "count", "normalized") if k in value}
        if "bufferView" in value:
            record["values_sha256"] = buffer_bytes(value["bufferView"], value.get("byteOffset", 0), value["count"], size)
        else:
            record["implicit_zero_values"] = True
        if "sparse" in value:
            sparse = value["sparse"]
            indices, values = sparse["indices"], sparse["values"]
            record["sparse"] = {"count": sparse["count"], "index_component_type": indices["componentType"],
                "indices_sha256": buffer_bytes(indices["bufferView"], indices.get("byteOffset", 0), sparse["count"], widths[indices["componentType"]]),
                "values_sha256": buffer_bytes(values["bufferView"], values.get("byteOffset", 0), sparse["count"], size)}
        cache[index] = checksum(record)
        return cache[index]

    nodes = document.get("nodes", [])
    parents = {child: parent for parent, node in enumerate(nodes) for child in node.get("children", [])}

    def target(index):
        chain = []
        while index is not None:
            node = nodes[index]
            chain.append({k: node[k] for k in ("name", "matrix", "translation", "rotation", "scale") if k in node})
            index = parents.get(index)
        return list(reversed(chain))

    clips = {}
    for ordinal, animation in enumerate(document.get("animations", [])):
        tracks = []
        for channel in animation.get("channels", []):
            sampler = animation["samplers"][channel["sampler"]]
            destination = channel["target"]
            tracks.append({"target": target(destination["node"]), "property": destination["path"],
                "interpolation": sampler.get("interpolation", "LINEAR"),
                "times": accessor(sampler["input"]), "values": accessor(sampler["output"])})
        tracks.sort(key=lambda item: json.dumps(item, sort_keys=True))
        name = animation.get("name", "unnamed_animation_" + str(ordinal))
        if name in clips:
            raise ValueError("Duplicate animation name prevents exact name mapping: " + name)
        clips[name] = {"sha256": checksum(tracks), "tracks": len(tracks), "algorithm": "gltf-accessors-and-target-hierarchy-v1"}
    return {"kind": "gltf_animations", "members": clips, "status": "loaded"}
