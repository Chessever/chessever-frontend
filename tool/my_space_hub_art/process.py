"""Dark hub picture from a generated 1536x1024 image.

    python process.py IN.png OUT.webp

The near-black field is lifted onto the tile ink #0c0c0e, the lift fading
out by level 28 so graphite and silver are untouched; the field then ends
within one level of the tile, so a whole-row tile shows no edge where the
picture starts. 768x512 Lanczos, lossy WebP q85. Needs ImageMagick (magick)
and cwebp. KEEP_PNG=1 keeps the lossless 768x512 PNG beside the WebP.
"""
import os
import subprocess
import sys

import numpy as np

src, dst = sys.argv[1:]
W, H = 1536, 1024
raw = subprocess.run(
    ["magick", src, "-resize", f"{W}x{H}!", "-depth", "8", "rgb:-"],
    check=True, capture_output=True,
).stdout
img = np.frombuffer(raw, np.uint8).reshape(H, W, 3).astype(np.float64)

# The empty label corner: left third, bottom fifth.
corner = np.concatenate([
    img[:, : W // 3].reshape(-1, 3),
    img[int(H * 0.8):].reshape(-1, 3),
])
target = np.array([0x0C, 0x0C, 0x0E], float)
field = np.median(corner, axis=0)
out = img.copy()
for c in range(3):
    v = img[..., c]
    f, t = field[c], target[c]
    weight = np.clip((28 - v) / max(28 - f, 1), 0, 1)
    out[..., c] = v + (t - f) * weight
print(f"{src}: field {field} -> {target}")

out = np.clip(np.rint(out), 0, 255).astype(np.uint8)
tmp = dst + ".png"
subprocess.run(
    ["magick", "-size", f"{W}x{H}", "-depth", "8", "rgb:-", "-filter", "Lanczos",
     "-resize", "768x512!", "-alpha", "off", "PNG24:" + tmp],
    input=out.tobytes(), check=True,
)
subprocess.run(["cwebp", "-quiet", "-q", "85", tmp, "-o", dst], check=True)
if not os.environ.get("KEEP_PNG"):
    os.remove(tmp)
