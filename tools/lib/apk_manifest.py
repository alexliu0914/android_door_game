"""Reads package name, SDK levels and requested permissions from an APK's binary manifest.

Standard library only, so it runs anywhere tools/export_android.sh runs (no aapt needed).
Usage: python3 tools/lib/apk_manifest.py <file.apk>   -> prints JSON
"""

import json
import struct
import sys
import zipfile

STRING_POOL = 0x0001
RESOURCE_MAP = 0x0180
START_ELEMENT = 0x0102
UTF8_FLAG = 0x100
NO_INDEX = 0xFFFFFFFF
TYPE_STRING = 0x03

ANDROID_ATTR_IDS = {
    0x01010003: "name",
    0x0101020C: "minSdkVersion",
    0x01010270: "targetSdkVersion",
}


def _read_length(data, pos, utf8):
    if utf8:
        length = data[pos]
        if length & 0x80:
            return ((length & 0x7F) << 8) | data[pos + 1], pos + 2
        return length, pos + 1
    length = struct.unpack_from("<H", data, pos)[0]
    if length & 0x8000:
        low = struct.unpack_from("<H", data, pos + 2)[0]
        return ((length & 0x7FFF) << 16) | low, pos + 4
    return length, pos + 2


def _string_pool(data, start):
    count, _styles, flags, strings_start = struct.unpack_from("<IIII", data, start + 8)
    utf8 = bool(flags & UTF8_FLAG)
    offsets = struct.unpack_from(f"<{count}I", data, start + 28)
    strings = []
    for offset in offsets:
        pos = start + strings_start + offset
        if utf8:
            _chars, pos = _read_length(data, pos, True)
            size, pos = _read_length(data, pos, True)
            strings.append(data[pos : pos + size].decode("utf-8", "replace"))
        else:
            size, pos = _read_length(data, pos, False)
            strings.append(data[pos : pos + size * 2].decode("utf-16-le", "replace"))
    return strings


def _attributes(data, chunk, header_size, strings, resource_ids):
    ext = chunk + header_size
    _ns, name_idx, attr_start, attr_size, attr_count = struct.unpack_from("<IIHHH", data, ext)
    attrs = {}
    for i in range(attr_count):
        pos = ext + attr_start + i * attr_size
        _ans, aname, raw, _size, _res0, dtype, value = struct.unpack_from("<IIIHBBI", data, pos)
        key = ANDROID_ATTR_IDS.get(resource_ids[aname]) if aname < len(resource_ids) else None
        key = key or strings[aname]
        if raw != NO_INDEX:
            attrs[key] = strings[raw]
        elif dtype == TYPE_STRING:
            attrs[key] = strings[value]
        else:
            attrs[key] = value
    return strings[name_idx], attrs


def read_manifest(apk_path):
    with zipfile.ZipFile(apk_path) as apk:
        data = apk.read("AndroidManifest.xml")
    strings, resource_ids = [], []
    info = {"package": None, "min_sdk": None, "target_sdk": None, "permissions": []}
    pos = struct.unpack_from("<H", data, 2)[0]
    while pos < len(data):
        chunk_type, header_size, size = struct.unpack_from("<HHI", data, pos)
        if chunk_type == STRING_POOL:
            strings = _string_pool(data, pos)
        elif chunk_type == RESOURCE_MAP:
            resource_ids = list(struct.unpack_from(f"<{(size - 8) // 4}I", data, pos + 8))
        elif chunk_type == START_ELEMENT:
            tag, attrs = _attributes(data, pos, header_size, strings, resource_ids)
            if tag == "manifest":
                info["package"] = attrs.get("package")
            elif tag == "uses-sdk":
                info["min_sdk"] = attrs.get("minSdkVersion")
                info["target_sdk"] = attrs.get("targetSdkVersion")
            elif tag.startswith("uses-permission"):
                info["permissions"].append(attrs.get("name"))
        pos += size
    return info


if __name__ == "__main__":
    print(json.dumps(read_manifest(sys.argv[1]), indent=2))
