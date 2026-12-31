#!/usr/bin/env python3
"""zipalign fallback for Termux DPC.

Aligns uncompressed (STORED) zip entries to 4-byte boundaries by padding the
local file header extra field, matching Android's zipalign behavior. Used when
the `zipalign` binary is not available (some Termux mirrors do not package it).

Usage (drop-in for `zipalign`):
    python3 scripts/zipalign.py [-f] <alignment> <input.apk> <output.apk>

The alignment value must be 4 (Android's required alignment).
"""
import argparse
import os
import struct
import sys
import zipfile

DEFAULT_ALIGNMENT = 4
# Private extra-field block id used for alignment padding. Unknown extra blocks
# are ignored by Android's zip parser, so this is safe.
ALIGN_BLOCK_ID = 0xD935


def needed_padding(pos, filename_len, extra_len, alignment):
    """Bytes to add to the extra field so data offset aligns to `alignment`."""
    data_offset = pos + 30 + filename_len + extra_len
    return (alignment - (data_offset % alignment)) % alignment


def padding_block(n):
    """A valid extra-field block of total size 4 + n (data_size = n).

    Adding this block shifts the data offset by 4 + n, which is congruent to
    n modulo 4, so it achieves the needed alignment while keeping the extra
    field a valid sequence of blocks.
    """
    data_size = n
    return struct.pack("<HH", ALIGN_BLOCK_ID, data_size) + b"\x00" * data_size


def align_zip(src, dst, alignment):
    with zipfile.ZipFile(src, "r") as zin:
        entries = zin.infolist()
        with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zout:
            for info in entries:
                data = zin.read(info.filename)
                new_info = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                new_info.compress_type = info.compress_type
                new_info.external_attr = info.external_attr
                new_info.internal_attr = info.internal_attr
                new_info.create_system = info.create_system

                extra = bytearray(info.extra or b"")
                if info.compress_type == zipfile.ZIP_STORED:
                    # Local header offset is the current output position.
                    pos = zout.fp.tell()
                    filename_len = len(info.filename.encode("utf-8"))
                    p = needed_padding(pos, filename_len, len(extra), alignment)
                    if p:
                        extra += padding_block(p)
                new_info.extra = bytes(extra)
                zout.writestr(new_info, data)
    return dst


def main():
    parser = argparse.ArgumentParser(description="zipalign fallback (4-byte alignment).")
    parser.add_argument("-f", "--force", action="store_true", help="overwrite the output file")
    parser.add_argument("alignment", type=int, help="alignment in bytes (must be 4)")
    parser.add_argument("input", help="input zip/apk")
    parser.add_argument("output", help="output zip/apk")
    args = parser.parse_args()

    if args.alignment != DEFAULT_ALIGNMENT:
        print(f"zipalign-fallback: only alignment {DEFAULT_ALIGNMENT} is supported", file=sys.stderr)
        return 2
    if not os.path.exists(args.input):
        print(f"zipalign-fallback: input not found: {args.input}", file=sys.stderr)
        return 1
    if os.path.exists(args.output) and not args.force:
        print(f"zipalign-fallback: output exists, use -f: {args.output}", file=sys.stderr)
        return 1

    align_zip(args.input, args.output, args.alignment)
    print(f"zipalign-fallback: aligned {args.input} -> {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
