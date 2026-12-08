"""Light twin of a processed dark hub picture: the same drawing, recoloured.

    python tonemap.py DARK.webp LIGHT.webp

Every pixel keeps its place; only its tone moves, along Discovery's light
palette: the ink field becomes the paper #eaf2f2, dark charcoal the pale
grey-teal planes, mid grey the mid slate, silver the deep slate-teal ink.
"""
import subprocess
import sys

import numpy as np

src, dst = sys.argv[1:]
W, H = 768, 512
raw = subprocess.run(
    ["magick", src, "-alpha", "off", "-depth", "8", "rgb:-"], check=True, capture_output=True
).stdout
img = np.frombuffer(raw, np.uint8).reshape(H, W, 3).astype(np.float64)
luma = img @ np.array([0.2126, 0.7152, 0.0722])
# The lifted ink field (within a few levels of #0c0c0e) is paper exactly.
luma[luma <= 16] = 12

# Graphite bodies carry faint generator grain that the steep light curve
# would turn into mottling. Smooth the body only: each body pixel becomes the
# mean of the body pixels around it, so edges to the field and to the silver
# detail stay where they are.
body = ((luma >= 30) & (luma <= 80)).astype(np.float64)
_k = np.exp(-0.5 * (np.arange(-9, 10) / 3.0) ** 2)
_k /= _k.sum()


def _blur(a):
    a = np.apply_along_axis(lambda r: np.convolve(r, _k, mode="same"), 1, a)
    return np.apply_along_axis(lambda c: np.convolve(c, _k, mode="same"), 0, a)


smooth = _blur(luma * body) / np.maximum(_blur(body), 1e-6)
luma = np.where(body > 0, smooth, luma)

# Dark luma -> light colour, pinned to the modal tones of Discovery's own
# dark/light pairs (Feed, News, Collections, Events, Versus): graphite body
# luma 44-52 -> #c2d2d2-#bacccc, News' mid-grey lines (100) -> #5a6c72,
# silver (185+) -> #2a3c42.
points = [
    (12, (0xEA, 0xF2, 0xF2)),   # tile ink -> paper
    (28, (0xD2, 0xDE, 0xDE)),   # ghost charcoal -> pale ghost
    (44, (0xC2, 0xD2, 0xD2)),   # graphite body -> sage plane
    (52, (0xBA, 0xCC, 0xCC)),
    (62, (0xB4, 0xC6, 0xC6)),   # lit graphite top -> deeper plane
    (100, (0x5A, 0x6C, 0x72)),  # mid grey -> mid slate
    (185, (0x2A, 0x3C, 0x42)),  # silver -> ink
    (255, (0x2A, 0x3C, 0x42)),
]
xs = [p[0] for p in points]
out = np.stack([np.interp(luma, xs, [p[1][c] for p in points]) for c in range(3)], axis=2)
out = np.clip(np.rint(out), 0, 255).astype(np.uint8)
tmp = dst + ".png"
subprocess.run(
    ["magick", "-size", f"{W}x{H}", "-depth", "8", "rgb:-", "PNG24:" + tmp],
    input=out.tobytes(), check=True,
)
subprocess.run(["cwebp", "-quiet", "-lossless", "-exact", "-z", "9", tmp, "-o", dst], check=True)
subprocess.run(["rm", tmp], check=True)
