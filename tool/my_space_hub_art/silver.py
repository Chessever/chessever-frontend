"""Lift a picture's mid-grey layer and dim silver onto Discovery's silver.

    python silver.py IN.png OUT.png BODY_MAX

Discovery draws its one bright detail at luma ~186-194 on graphite bodies at
~46-50. Generated takes often draw that detail (an outline, a ring, an arc)
in mid grey ~85-105, and their silver at ~160-175. Every pixel keeps its
hue; its luma moves along: identity up to BODY_MAX (the body's brightest
top light, read from the histogram), a steep ramp to 186 at BODY_MAX + 14,
then 186-192 across the silver range. Anti-aliased edges follow the ramp,
so no seam appears.
"""
import sys

import numpy as np
from PIL import Image

src, dst, body_max = sys.argv[1], sys.argv[2], float(sys.argv[3])
a = np.asarray(Image.open(src).convert("RGB")).astype(float)
luma = a @ np.array([0.2126, 0.7152, 0.0722])
xs = [0, body_max, body_max + 14, 200, 255]
ys = [0, body_max, 186, 192, 198]
target = np.interp(luma, xs, ys)
scale = np.where(luma > 1, target / np.maximum(luma, 1), 1.0)
out = np.clip(np.rint(a * scale[..., None]), 0, 255).astype(np.uint8)
Image.fromarray(out).save(dst)
print(f"{src}: lifted above {body_max:.0f}, bright area {100 * (target > 120).mean():.1f}%")
