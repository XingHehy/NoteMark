#!/usr/bin/env python3
"""Pack the generated PNG representations into an ICNS without reusing old artwork."""

import struct
import sys
from pathlib import Path


def encode_argb(raw: bytes) -> bytes:
    """ICNS ARGB uses PackBits-style runs of 3–130, literals of 1–128."""
    output = bytearray(b"ARGB")
    plane_size = len(raw) // 4
    for plane in range(4):
        index = plane * plane_size
        end = index + plane_size
        while index < end:
            run = 1
            while index + run < end and raw[index + run] == raw[index] and run < 130:
                run += 1
            if run >= 3:
                output.extend((run + 125, raw[index]))
                index += run
            else:
                start = index
                index += run
                while index < end and index - start < 128:
                    if index + 2 < end and raw[index] == raw[index + 1] == raw[index + 2]:
                        break
                    index += 1
                output.append(index - start - 1)
                output.extend(raw[start:index])
    return bytes(output)


def main() -> None:
    iconset = Path(sys.argv[1])
    output = Path(sys.argv[2])
    representations = [
        (b"ic04", "icon_16x16.png", 16),
        (b"ic11", "icon_16x16@2x.png", 32),
        (b"ic05", "icon_32x32.png", 32),
        (b"ic12", "icon_32x32@2x.png", 64),
        (b"ic07", "icon_128x128.png", 128),
        (b"ic13", "icon_128x128@2x.png", 256),
        (b"ic08", "icon_256x256.png", 256),
        (b"ic14", "icon_256x256@2x.png", 512),
        (b"ic09", "icon_512x512.png", 512),
        (b"ic10", "icon_512x512@2x.png", 1024),
    ]
    chunks = []
    for kind, name, expected_size in representations:
        png = (iconset / name).read_bytes()
        if png[:8] != b"\x89PNG\r\n\x1a\n" or png[12:16] != b"IHDR":
            raise SystemExit(f"Invalid PNG: {name}")
        width, height = struct.unpack(">II", png[16:24])
        if (width, height) != (expected_size, expected_size):
            raise SystemExit(f"Unexpected dimensions in {name}: {width}x{height}")
        payload = png
        if kind in (b"ic04", b"ic05"):
            raw = (Path(str(iconset) + ".argb") / f"{expected_size}.argb").read_bytes()
            if len(raw) != expected_size * expected_size * 4:
                raise SystemExit(f"Invalid ARGB data for {name}")
            payload = encode_argb(raw)
        chunks.append(kind + struct.pack(">I", len(payload) + 8) + payload)

    body = b"".join(chunks)
    temporary = output.with_suffix(".icns.tmp")
    temporary.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
    temporary.replace(output)


if __name__ == "__main__":
    main()
