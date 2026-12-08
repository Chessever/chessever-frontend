"""Seat a generated object in the upper right of a hub picture.

    TOP=0.02 BOTTOM=0.66 LEFT=0.45 [RIGHT=0.97] python place.py IN.png OUT.png

The generated object is found (luma above the field) and scaled so it runs
from TOP to BOTTOM of the height with its right edge at RIGHT, all as shares
of the canvas; an object too wide for that is held at LEFT from the left
edge instead, keeping its bottom. The uncovered field is the picture's own
field colour.

My Space (39.37.0) uses TOP 0.02, BOTTOM 0.66, LEFT 0.45, and for
Repertoire LEFT 0.61, RIGHT 1.02: on a compact tile the caption starts at
about 0.70 of the height and the title's last letter at about 0.58 of the
width, and no ink detail may sit under the words in light mode. Discovery's
own objects run to about 0.77 (defaults), with the dark ramp over the words.
"""
import os
import sys

import numpy as np
from PIL import Image

src, dst = sys.argv[1:]
img = Image.open(src).convert("RGB")
w, h = img.size
a = np.asarray(img).astype(float)
luma = a @ np.array([0.2126, 0.7152, 0.0722])
mask = luma > 22
ys, xs = np.where(mask)
x0, x1 = np.percentile(xs, 0.2), np.percentile(xs, 99.8)
y0, y1 = np.percentile(ys, 0.2), np.percentile(ys, 99.8)
field = tuple(int(v) for v in np.median(a[~mask], axis=0))

top = float(os.environ.get("TOP", 0.03)) * h
bottom = float(os.environ.get("BOTTOM", 0.78)) * h
right = float(os.environ.get("RIGHT", 0.97)) * w
left_limit = float(os.environ.get("LEFT", 0.30)) * w
s = (bottom - top) / (y1 - y0)
if right - s * (x1 - x0) < left_limit:
    s = (right - left_limit) / (x1 - x0)
# Output (X, Y) samples input (x, y): x = (X - right) / s + x1.
coeffs = (1 / s, 0, x1 - right / s, 0, 1 / s, y1 - bottom / s)
out = img.transform((w, h), Image.AFFINE, coeffs, resample=Image.BICUBIC, fillcolor=field)
out.save(dst)
print(f"{src}: scale {s:.2f}, box x {x0:.0f}-{x1:.0f} y {y0:.0f}-{y1:.0f}, field {field}")
