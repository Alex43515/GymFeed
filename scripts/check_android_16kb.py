"""Fail when an Android App Bundle does not support 16 KB memory pages.

Google Play rejects updates without it from February 1, 2027. Two things must
hold: every 64-bit library is linked for 16 KB pages, and the bundle tells Play
to align libraries to 16 KB (Android Gradle Plugin 8.5.1+ writes that setting).

Usage: check_android_16kb.py app-release.aab
"""

import struct
import sys
import zipfile

PAGE = 16 * 1024


def fields(data):
    """Yield (field number, value) pairs of one protobuf message."""
    position = 0

    def varint():
        nonlocal position
        result = shift = 0
        while True:
            byte = data[position]
            position += 1
            result |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                return result

    while position < len(data):
        tag = varint()
        if tag & 7 == 0:
            yield tag >> 3, varint()
        elif tag & 7 == 2:
            size = varint()
            yield tag >> 3, data[position : position + size]
            position += size
        else:
            raise ValueError(f"Unexpected protobuf wire type {tag & 7}")


def bundle_is_aligned(config):
    # BundleConfig.optimizations(2).uncompress_native_libraries(2):
    # enabled(1), alignment(2) where 2 = 16 KB and 3 = 64 KB.
    # Libraries that stay compressed are extracted on install, so they pass.
    for number, optimizations in fields(config):
        if number != 2:
            continue
        for number, native in fields(optimizations):
            if number == 2:
                setting = dict(fields(native))
                return not setting.get(1) or setting.get(2, 0) in (2, 3)
    return True


def library_is_aligned(data):
    if data[:5] != b"\x7fELF\x02":
        return False
    table = struct.unpack_from("<Q", data, 32)[0]
    size, count = struct.unpack_from("<HH", data, 54)
    return all(
        struct.unpack_from("<Q", data, table + index * size + 48)[0] >= PAGE
        for index in range(count)
        if struct.unpack_from("<I", data, table + index * size)[0] == 1
    )


def problems(bundle):
    with zipfile.ZipFile(bundle) as archive:
        found = [
            f"{name} is not linked for 16 KB pages"
            for name in archive.namelist()
            if name.endswith(".so")
            and ("/arm64-v8a/" in name or "/x86_64/" in name)
            and not library_is_aligned(archive.read(name))
        ]
        if not bundle_is_aligned(archive.read("BundleConfig.pb")):
            found.append("the bundle does not request 16 KB library alignment")
    return found


if __name__ == "__main__":
    failures = problems(sys.argv[1])
    for failure in failures:
        print(f"::error::{failure}")
    if failures:
        sys.exit(1)
    print("The bundle supports 16 KB memory pages")
