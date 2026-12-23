"""Reads a GLB's skeleton and clips with numpy alone, to compare an exported file with what the clips should be."""

from __future__ import annotations

import json
import struct
from pathlib import Path

import numpy as np

SIZES = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
TYPES = {5120: "i1", 5121: "u1", 5122: "<i2", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
# glTF's Y-up axes to Blender's Z-up ones.
TO_BLENDER = np.array([[1.0, 0, 0, 0], [0, 0, -1, 0], [0, 1, 0, 0], [0, 0, 0, 1]])


class Glb:
    def __init__(self, path: str | Path) -> None:
        raw = Path(path).read_bytes()
        length = struct.unpack_from("<I", raw, 12)[0]
        self.doc = json.loads(raw[20 : 20 + length])
        self.blob = raw[20 + length + 8 :]
        self.nodes = self.doc["nodes"]
        self.parent = {c: i for i, n in enumerate(self.nodes) for c in n.get("children", [])}
        self.skin = self.doc["skins"][0]
        self.joints = [self.nodes[j]["name"] for j in self.skin["joints"]]
        self.clips = {a["name"]: a for a in self.doc.get("animations", [])}

    def array(self, index: int) -> np.ndarray:
        a = self.doc["accessors"][index]
        view = self.doc["bufferViews"][a["bufferView"]]
        kind, width = np.dtype(TYPES[a["componentType"]]), SIZES[a["type"]]
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        step = view.get("byteStride", kind.itemsize * width)
        rows = [np.frombuffer(self.blob, kind, width, start + i * step) for i in range(a["count"])] if step != kind.itemsize * width \
            else np.frombuffer(self.blob, kind, a["count"] * width, start).reshape(-1, width)
        out = np.array(rows, float)
        return out / np.iinfo(kind).max if a.get("normalized") else out

    def frames(self, clip: str, fps: float = 30.0) -> list:
        """Per key: joint -> skin matrix (world times inverse bind) in Blender's axes."""
        tracks, last = {}, 0
        for channel in self.clips[clip]["channels"]:
            sampler = self.clips[clip]["samplers"][channel["sampler"]]
            times = np.round(self.array(sampler["input"])[:, 0] * fps).astype(int)
            tracks[channel["target"]["node"], channel["target"]["path"]] = dict(zip(times.tolist(), self.array(sampler["output"])))
            last = max(last, int(times[-1]))
        inverse = self.array(self.skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
        out = []
        for k in range(last + 1):
            world: dict = {}
            row = {}
            for joint, name, inv in zip(self.skin["joints"], self.joints, inverse):
                row[name] = TO_BLENDER @ self._world(joint, tracks, k, world) @ inv @ np.linalg.inv(TO_BLENDER)
            out.append(row)
        return out

    def _world(self, node: int, tracks: dict, k: int, done: dict) -> np.ndarray:
        if node not in done:
            n = self.nodes[node]
            t, q, s = (self._value(tracks, node, path, k, n.get(path, rest)) for path, rest in
                       (("translation", (0, 0, 0)), ("rotation", (0, 0, 0, 1)), ("scale", (1, 1, 1))))
            x, y, z, w = np.asarray(q) / np.linalg.norm(q)
            m = np.eye(4)
            m[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                                  [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                                  [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]) * np.asarray(s)
            m[:3, 3] = t
            done[node] = (self._world(self.parent[node], tracks, k, done) if node in self.parent else np.eye(4)) @ m
        return done[node]

    @staticmethod
    def _value(tracks: dict, node: int, path: str, k: int, rest):
        track = tracks.get((node, path))
        return rest if track is None else track.get(k, track[max(track)])
