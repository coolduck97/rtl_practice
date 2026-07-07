#!/usr/bin/env python3
"""Convert an 8-bit RGB/RGBA PNG to a resized binary PPM (P6) image."""

import argparse
import struct
import sys
import zlib
from pathlib import Path


PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def paeth_predictor(left: int, above: int, upper_left: int) -> int:
    estimate = left + above - upper_left
    left_distance = abs(estimate - left)
    above_distance = abs(estimate - above)
    upper_left_distance = abs(estimate - upper_left)

    if left_distance <= above_distance and left_distance <= upper_left_distance:
        return left
    if above_distance <= upper_left_distance:
        return above
    return upper_left


def undo_filter(filter_type: int, row: bytearray, previous: bytearray,
                bytes_per_pixel: int) -> None:
    for index in range(len(row)):
        left = row[index - bytes_per_pixel] if index >= bytes_per_pixel else 0
        above = previous[index] if previous else 0
        upper_left = (
            previous[index - bytes_per_pixel]
            if previous and index >= bytes_per_pixel
            else 0
        )

        if filter_type == 0:
            value = row[index]
        elif filter_type == 1:
            value = row[index] + left
        elif filter_type == 2:
            value = row[index] + above
        elif filter_type == 3:
            value = row[index] + ((left + above) // 2)
        elif filter_type == 4:
            value = row[index] + paeth_predictor(left, above, upper_left)
        else:
            raise ValueError(f"unsupported PNG filter type: {filter_type}")

        row[index] = value & 0xFF


def read_png(path: Path) -> tuple[int, int, bytes]:
    data = path.read_bytes()
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError("input is not a PNG file")

    offset = len(PNG_SIGNATURE)
    width = height = color_type = bit_depth = interlace = None
    compressed = bytearray()

    while offset + 12 <= len(data):
        length = struct.unpack(">I", data[offset:offset + 4])[0]
        chunk_type = data[offset + 4:offset + 8]
        chunk_start = offset + 8
        chunk_end = chunk_start + length
        if chunk_end + 4 > len(data):
            raise ValueError("truncated PNG chunk")

        chunk_data = data[chunk_start:chunk_end]
        if chunk_type == b"IHDR":
            width, height, bit_depth, color_type, compression, filtering, \
                interlace = struct.unpack(">IIBBBBB", chunk_data)
            if compression != 0 or filtering != 0:
                raise ValueError("unsupported PNG compression or filter method")
        elif chunk_type == b"IDAT":
            compressed.extend(chunk_data)
        elif chunk_type == b"IEND":
            break
        offset = chunk_end + 4

    if width is None or height is None:
        raise ValueError("PNG IHDR chunk is missing")
    if bit_depth != 8 or color_type not in (2, 6) or interlace != 0:
        raise ValueError(
            "only non-interlaced 8-bit RGB/RGBA PNG files are supported"
        )

    channels = 3 if color_type == 2 else 4
    row_bytes = width * channels
    raw = zlib.decompress(compressed)
    expected_size = height * (row_bytes + 1)
    if len(raw) != expected_size:
        raise ValueError("unexpected decompressed PNG data size")

    rgb = bytearray(width * height * 3)
    previous = bytearray()
    raw_offset = 0
    rgb_offset = 0

    for _ in range(height):
        filter_type = raw[raw_offset]
        row = bytearray(raw[raw_offset + 1:raw_offset + 1 + row_bytes])
        raw_offset += row_bytes + 1
        undo_filter(filter_type, row, previous, channels)

        if channels == 3:
            rgb[rgb_offset:rgb_offset + width * 3] = row
        else:
            for x in range(width):
                source = x * 4
                destination = rgb_offset + x * 3
                rgb[destination:destination + 3] = row[source:source + 3]

        rgb_offset += width * 3
        previous = row

    return width, height, bytes(rgb)


def resize_nearest(rgb: bytes, source_width: int, source_height: int,
                   target_width: int, target_height: int) -> bytes:
    resized = bytearray(target_width * target_height * 3)

    for target_y in range(target_height):
        source_y = target_y * source_height // target_height
        for target_x in range(target_width):
            source_x = target_x * source_width // target_width
            source = (source_y * source_width + source_x) * 3
            destination = (target_y * target_width + target_x) * 3
            resized[destination:destination + 3] = rgb[source:source + 3]

    return bytes(resized)


def write_ppm(path: Path, width: int, height: int, rgb: bytes) -> None:
    with path.open("wb") as output:
        output.write(f"P6\n{width} {height}\n255\n".encode("ascii"))
        output.write(rgb)


def positive_integer(value: str) -> int:
    parsed = int(value)
    if parsed <= 0:
        raise argparse.ArgumentTypeError("size must be a positive integer")
    return parsed


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Resize an 8-bit RGB/RGBA PNG and write binary PPM (P6)."
    )
    parser.add_argument("input_png", type=Path)
    parser.add_argument("output_ppm", type=Path)
    parser.add_argument("width", type=positive_integer)
    parser.add_argument("height", type=positive_integer)
    args = parser.parse_args()

    try:
        source_width, source_height, rgb = read_png(args.input_png)
        resized = resize_nearest(
            rgb, source_width, source_height, args.width, args.height
        )
        write_ppm(args.output_ppm, args.width, args.height, resized)
    except (OSError, ValueError, zlib.error) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1

    print(
        f"Converted {args.input_png} ({source_width}x{source_height}) "
        f"to {args.output_ppm} ({args.width}x{args.height})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
