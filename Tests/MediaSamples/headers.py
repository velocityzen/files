#!/usr/bin/env python3
"""Writes the EXIF header of a raw file that is a TIFF structure: headers.py <raw file> <sample>

The sample has the first two EXIF directories and their values, at the same offsets as in the raw
file. All other bytes before the last value are zeros, and nothing follows it. The values that say
who took the photo, and the notes of the maker, which hold serial numbers, are left out.
"""

import struct
import sys

SIZES = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 129: 1}
EXIF_DIRECTORY = 0x8769
# Artist, Copyright, MakerNote, UserComment, CameraOwnerName, BodySerialNumber, LensSerialNumber
LEFT_OUT = {0x013B, 0x8298, 0x927C, 0x9286, 0xA430, 0xA431, 0xA435}

raw = open(sys.argv[1], "rb").read()
order = "<" if raw[:2] == b"II" else ">"
kept = {}


def keep(offset, count):
    kept[offset] = raw[offset : offset + count]


def directory(offset):
    count = struct.unpack_from(order + "H", raw, offset)[0]
    keep(offset, 2)
    for entry in range(offset + 2, offset + 2 + 12 * count, 12):
        tag, kind, length, value = struct.unpack_from(order + "HHII", raw, entry)
        if tag in LEFT_OUT:
            # An entry with a tag of its own and no value, so the count stays right
            kept[entry] = struct.pack(order + "HHII", 0xFFFF, 7, 0, 0)
            continue
        keep(entry, 12)
        if tag == EXIF_DIRECTORY:
            directory(value)
        elif SIZES.get(kind, 1) * length > 4:
            keep(value, SIZES.get(kind, 1) * length)
    # The zeros after the last entry say that no directory follows


keep(0, 8)
directory(struct.unpack_from(order + "I", raw, 4)[0])

sample = bytearray(max(offset + len(content) for offset, content in kept.items()) + 4)
for offset, content in kept.items():
    sample[offset : offset + len(content)] = content
open(sys.argv[2], "wb").write(sample)
