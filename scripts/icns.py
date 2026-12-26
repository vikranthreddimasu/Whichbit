import pathlib
import struct
import sys

def block(code, payload):
    return struct.pack(">4sI", code.encode(), len(payload) + 8) + payload

icons = pathlib.Path(".local/Whichbit.iconset")
records = []
for size, tags in [(16, ["icp4","ic11"]), (32, ["icp5","ic12"]), (128, ["ic07","ic13"]), (256, ["ic08","ic14"]), (512, ["ic09","ic10"])]:
    for tag, suffix in zip(tags, ("", "@2x")):
        records.append(block(tag, (icons / f"icon_{size}x{size}{suffix}.png").read_bytes()))
pathlib.Path(sys.argv[1]).write_bytes(block("icns", b"".join(records)))
