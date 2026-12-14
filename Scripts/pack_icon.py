from pathlib import Path
import struct
root = Path(".build/TapTap.iconset")
entries = []
for code, size in [
    ("icp4","16"), ("ic11","16@2x"), ("icp5","32"), ("ic12","32@2x"),
    ("ic07","128"), ("ic13","128@2x"), ("ic08","256"), ("ic14","256@2x"),
    ("ic09","512"), ("ic10","512@2x")
]:
    blob = (root / f"icon_{size.split('@')[0]}x{size}.png").read_bytes()
    entries.append(struct.pack(">4sI", code.encode(), len(blob)+8) + blob)
data = b"".join(entries)
Path("Resources/TapTap.icns").write_bytes(struct.pack(">4sI", b"icns", len(data)+8) + data)
