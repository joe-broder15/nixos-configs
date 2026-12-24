import math
import re
import struct
import sys
from pathlib import Path

TYPE_LAYOUTS = {0: (1, 4), 8: (32, 34), 30: (1, 2), 39: (32, 17)}
TYPE_NAMES = {"f32": 0, "q8_0": 8, "mxfp4": 39}
META_WIDTHS = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}


def read_header(path):
    with path.open("rb") as f:
        def read(fmt):
            return struct.unpack("<" + fmt, f.read(struct.calcsize("<" + fmt)))

        def string():
            (length,) = read("Q")
            if length > 16 * 1024 * 1024:
                raise ValueError(f"{path}: oversized metadata string")
            return f.read(length)

        def skip(kind):
            if kind == 8:
                (length,) = read("Q")
                f.seek(length, 1)
            elif kind == 9:
                item_kind, count = read("IQ")
                if item_kind in META_WIDTHS:
                    f.seek(META_WIDTHS[item_kind] * count, 1)
                elif item_kind == 8 and count <= 1_000_000:
                    for _ in range(count):
                        skip(item_kind)
                else:
                    raise ValueError(f"{path}: unsupported metadata array")
            else:
                f.seek(META_WIDTHS[kind], 1)

        if f.read(4) != b"GGUF" or read("I") != (3,):
            raise ValueError(f"{path}: expected GGUF v3")
        count, metadata_count = read("QQ")
        if not 0 < count <= 4096 or metadata_count > 4096:
            raise ValueError(f"{path}: unexpected header counts")
        architecture, alignment = None, 32
        for _ in range(metadata_count):
            key = string()
            (kind,) = read("I")
            if key == b"general.architecture" and kind == 8:
                architecture = string()
            elif key == b"general.alignment" and kind == 4:
                (alignment,) = read("I")
            else:
                skip(kind)
        if architecture != b"nemochonk" or alignment not in (32, 64, 128, 256, 512, 1024, 4096):
            raise ValueError(f"{path}: unexpected architecture or alignment")
        tensors = {}
        ranges = []
        for _ in range(count):
            name = string().decode("ascii")
            (ndim,) = read("I")
            if not 1 <= ndim <= 4 or name in tensors:
                raise ValueError(f"{path}: invalid tensor descriptor for {name}")
            dims = read("Q" * ndim)
            kind, offset = read("IQ")
            block, width = TYPE_LAYOUTS[kind]
            if not all(dims) or dims[0] % block or offset % alignment:
                raise ValueError(f"{path}: invalid shape or offset for {name}")
            while len(dims) > 1 and dims[-1] == 1:
                dims = dims[:-1]
            ranges.append((offset, offset + math.prod(dims) // block * width))
            tensors[name] = (kind, dims)
        data_start = (f.tell() + alignment - 1) // alignment * alignment
        previous_end = 0
        size = path.stat().st_size
        for start, end in sorted(ranges):
            if start < previous_end or data_start + end > size:
                raise ValueError(f"{path}: tensor data overlaps or extends past EOF")
            previous_end = end
        return tensors


def verify(source, output, type_map):
    original, converted = read_header(source), read_header(output)
    rules = [line.split("=") for line in type_map.read_text().splitlines()]
    if original.keys() != converted.keys() or len(rules) != len(original):
        raise ValueError("tensor sets do not agree")
    expected = {}
    for pattern, kind in rules:
        name = pattern.removeprefix("^").removesuffix("$").replace("[.]", ".")
        if pattern != "^" + name.replace(".", "[.]") + "$" or not re.fullmatch(r"[A-Za-z0-9_.]+", name):
            raise ValueError(f"expected an exact tensor pattern, got {pattern}")
        expected[name] = TYPE_NAMES[kind]
    if expected.keys() != original.keys():
        raise ValueError("type map does not match the input tensor names")
    for name, (kind, dims) in converted.items():
        if (kind, dims) != (expected[name], original[name][1]):
            raise ValueError(f"{name}: converted type or dimensions do not match the map")
    print(f"Validated {len(converted)} tensor types, shapes and file extents")


if __name__ == "__main__":
    try:
        verify(*(Path(arg) for arg in sys.argv[1:]))
    except (ValueError, KeyError, OSError, struct.error) as exc:
        sys.exit(str(exc))
