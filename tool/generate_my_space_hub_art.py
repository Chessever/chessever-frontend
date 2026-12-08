#!/usr/bin/env python3
"""Draws the My Space hub tile art (My Games, Repertoire, Prep, Library).

Each scene is drawn twice, for the dark media tile and for the light paper
tile, at 768 x 512 on a transparent field, in the flat charcoal and silver
language of the Discovery tiles. Needs rsvg-convert, magick and cwebp.

    python3 tool/generate_my_space_hub_art.py            # writes assets/pngs
    python3 tool/generate_my_space_hub_art.py --out DIR  # writes elsewhere
"""
import argparse
import math
import os
import subprocess
import tempfile

W, H = 768, 512

PALETTES = {
    "dark": {
        "hero": ("#C9C9CB", "#B7B8BA"),
        "body": ("#36373A", "#2A2B2D"),
        "lid": ("#48494D", "#3C3D41"),
        "echo": ("#1E1F21", "#1A1B1D"),
        "echo_lid": ("#2B2C2F", "#252629"),
        "detail": "#63656A",
        "detail_dim": "#4A4C50",
        "outline": "#9C9DA1",
        "arrow": "#7B7C81",
        "stroke": 3.6,
    },
    "light": {
        "hero": ("#2B3F44", "#32474B"),
        "body": ("#C8D7D6", "#B9CBCB"),
        "lid": ("#AFC2C2", "#A3B8B8"),
        "echo": ("#DAE5E4", "#D3DFDE"),
        "echo_lid": ("#CBD8D7", "#C2D1D0"),
        "detail": "#5E7174",
        "detail_dim": "#8CA1A2",
        "outline": "#5E7174",
        "arrow": "#6C8083",
        "stroke": 3.2,
    },
}


def f(v):
    return f"{v:.2f}".rstrip("0").rstrip(".")


def rrect(x, y, w, h, top, bottom=None):
    """A rounded rectangle path with its own top and bottom corner radii."""
    b = top if bottom is None else bottom
    return (
        f"M{f(x + top)},{f(y)} L{f(x + w - top)},{f(y)} "
        f"Q{f(x + w)},{f(y)} {f(x + w)},{f(y + top)} L{f(x + w)},{f(y + h - b)} "
        f"Q{f(x + w)},{f(y + h)} {f(x + w - b)},{f(y + h)} L{f(x + b)},{f(y + h)} "
        f"Q{f(x)},{f(y + h)} {f(x)},{f(y + h - b)} L{f(x)},{f(y + top)} "
        f"Q{f(x)},{f(y)} {f(x + top)},{f(y)} Z"
    )


def mirrored(start, segments):
    """Closes a right-hand profile (bottom centre to top centre) with its
    mirror image, so a piece is exactly symmetric."""
    d = [f"M{f(start[0])},{f(start[1])}"]
    points = [start]
    for seg in segments:
        kind, nums = seg[0], seg[1:]
        d.append(kind + " ".join(f"{f(nums[i])},{f(nums[i + 1])}" for i in range(0, len(nums), 2)))
        points.append((nums[-2], nums[-1]))
    for i in range(len(segments) - 1, -1, -1):
        kind, nums = segments[i][0], segments[i][1:]
        end = points[i]
        if kind == "L":
            d.append(f"L{f(-end[0])},{f(end[1])}")
        elif kind == "Q":
            d.append(f"Q{f(-nums[0])},{f(nums[1])} {f(-end[0])},{f(end[1])}")
        else:
            d.append(
                f"C{f(-nums[2])},{f(nums[3])} {f(-nums[0])},{f(nums[1])} {f(-end[0])},{f(end[1])}"
            )
    return " ".join(d) + " Z"


# Pieces are drawn in the knight's own units (it is 366 tall), with the
# origin at the bottom centre of the base and y running up as negative.

# The knight is the silver one of the Discovery art's Head to Head drawing,
# traced, so every piece here is cut from the same hand: its body, then
# its base.
KNIGHT = [
    [
        (50.4, -366.3), (47.1, -365.2), (42.2, -362.8), (30.8, -356.0), (20.2, -348.6),
        (6.4, -337.6), (-3.7, -337.0), (-10.8, -336.1), (-16.5, -335.0), (-24.0, -333.0),
        (-32.6, -329.9), (-39.8, -326.8), (-45.2, -324.0), (-54.7, -318.3), (-60.2, -314.5),
        (-68.9, -307.5), (-76.3, -300.5), (-81.0, -295.5), (-87.0, -288.3), (-91.9, -281.4),
        (-99.5, -268.7), (-103.6, -260.1), (-107.5, -250.1), (-111.7, -235.4), (-113.6, -224.8),
        (-114.5, -215.8), (-114.8, -205.1), (-114.5, -196.4), (-113.5, -188.7), (-111.6, -178.8),
        (-109.6, -171.4), (-106.6, -162.6), (-100.7, -149.2), (-89.0, -127.9), (-84.0, -116.6),
        (-82.0, -108.0), (-81.7, -98.8), (-82.1, -95.1), (-83.1, -90.3), (-84.2, -86.7),
        (-86.8, -80.8), (-87.8, -80.0), (-96.1, -78.9), (-100.5, -77.0), (-104.2, -74.3),
        (-106.9, -71.1), (-108.9, -67.2), (-110.0, -62.7), (-109.8, -57.9), (-109.0, -55.7),
        (-107.4, -53.5), (-105.4, -52.0), (-103.4, -51.7), (99.6, -51.2), (104.8, -51.5),
        (106.7, -52.8), (108.2, -54.6), (109.2, -56.8), (109.8, -60.2), (109.1, -66.0),
        (106.3, -71.5), (104.4, -73.6), (101.5, -75.9), (97.0, -78.1), (93.6, -79.0),
        (89.1, -79.3), (88.2, -79.9), (87.7, -92.6), (87.0, -99.2), (85.9, -104.9),
        (83.9, -112.6), (81.0, -120.4), (75.9, -131.1), (71.6, -138.5), (67.5, -144.4),
        (58.6, -155.5), (46.9, -167.5), (29.1, -184.2), (22.7, -190.9), (17.0, -197.9),
        (12.7, -204.2), (9.4, -210.8), (6.5, -219.4), (5.7, -224.1), (5.3, -229.7),
        (5.4, -233.6), (5.7, -234.3), (6.3, -234.5), (9.9, -229.1), (14.9, -223.5),
        (19.6, -219.8), (25.1, -216.6), (28.1, -215.3), (35.1, -213.3), (40.6, -212.4),
        (59.7, -211.1), (69.2, -208.9), (75.2, -206.1), (81.5, -201.9), (86.4, -197.6),
        (95.0, -189.4), (97.5, -188.2), (102.8, -188.5), (112.2, -190.3), (121.9, -193.6),
        (127.3, -196.9), (130.5, -199.6), (132.5, -201.8), (134.1, -205.1), (134.6, -208.8),
        (134.6, -227.1), (134.2, -229.4), (133.4, -231.1), (103.0, -264.0), (86.8, -282.2),
        (85.5, -284.5), (81.8, -295.2), (80.4, -297.8), (78.5, -300.2), (73.4, -304.6),
        (47.0, -323.9), (46.0, -324.9), (45.9, -326.0), (46.3, -329.0), (52.6, -363.0),
        (52.2, -365.4), (51.5, -366.1), (50.6, -366.3),
    ],
    [
        (-105.3, -42.8), (-110.0, -42.0), (-113.9, -40.9), (-117.0, -39.5), (-120.2, -37.5),
        (-123.9, -34.2), (-127.0, -30.5), (-130.6, -23.3), (-131.6, -19.4), (-131.9, -14.9),
        (-131.6, -11.0), (-130.6, -8.1), (-128.9, -5.3), (-126.6, -3.1), (-124.1, -1.5),
        (-120.8, -0.4), (-116.4, -0.1), (105.1, -0.1), (119.1, -0.2), (121.3, -0.5),
        (124.2, -1.6), (127.5, -3.8), (129.4, -6.1), (131.1, -9.5), (131.8, -13.2),
        (131.8, -17.4), (130.1, -24.2), (127.9, -28.6), (125.3, -32.2), (122.2, -35.6),
        (117.6, -38.8), (113.0, -40.9), (108.7, -41.9), (103.3, -42.4), (-105.1, -42.9),
    ],
]


def knight_paths():
    return [
        "M" + " L".join(f"{f(x)},{f(y)}" for x, y in loop) + " Z" for loop in KNIGHT
    ]


def king_paths():
    body = mirrored(
        (0, -51),
        [
            ("L", 98, -51),
            ("Q", 110, -51, 110, -63),
            ("L", 110, -73),
            ("Q", 110, -87, 96, -87),
            ("L", 90, -87),
            ("C", 88, -152, 40, -192, 40, -272),
            ("L", 0, -272),
        ],
    )
    crown = mirrored(
        (0, -284),
        [
            ("L", 46, -284),
            ("L", 67, -360),
            ("Q", 71, -377, 54, -381),
            ("Q", 27, -390, 0, -390),
        ],
    )
    return [
        rrect(-132, -43, 264, 43, 20, 13),
        body,
        rrect(-63, -294, 126, 24, 12),
        crown,
        rrect(-11, -458, 22, 76, 5),
        rrect(-37, -441, 74, 22, 5),
    ]


def pawn_paths():
    body = mirrored(
        (0, -43),
        [
            ("L", 71, -43),
            ("Q", 82, -43, 82, -54),
            ("L", 82, -62),
            ("Q", 82, -73, 71, -73),
            ("L", 66, -73),
            ("C", 64, -122, 25, -138, 25, -184),
            ("L", 0, -184),
        ],
    )
    r = 50
    head = (
        f"M{-r},-240 A{r},{r} 0 1 1 {r},-240 A{r},{r} 0 1 1 {-r},-240 Z"
    )
    return [rrect(-100, -36, 200, 36, 17, 11), body, rrect(-47, -200, 94, 20, 10), head]


PIECES = {
    "knight": (knight_paths, 367),
    "king": (king_paths, 458),
    "pawn": (pawn_paths, 290),
}


class Scene:
    def __init__(self, theme, frame):
        self.theme = theme
        self.pal = PALETTES[theme]
        self.scale, self.tx, self.ty = frame
        self.defs = []
        self.body = []
        self._ids = 0

    def gradient(self, pair, y1, y2):
        self._ids += 1
        name = f"g{self._ids}"
        self.defs.append(
            f'<linearGradient id="{name}" gradientUnits="userSpaceOnUse" x1="0" y1="{f(y1)}" '
            f'x2="0" y2="{f(y2)}"><stop offset="0" stop-color="{pair[0]}"/>'
            f'<stop offset="1" stop-color="{pair[1]}"/></linearGradient>'
        )
        return f"url(#{name})"

    def stroke(self, width=None):
        return (width or self.pal["stroke"]) / self.scale

    def add(self, markup):
        self.body.append(markup)

    def piece(self, kind, x, y, scale, tone, outlined=False, rotate=0):
        """A piece standing with its base centred on (x, y)."""
        paths, height = PIECES[kind]
        fill = self.gradient(self.pal[tone], -height, 0)
        parts = paths()
        local = scale
        group = [f'<g transform="translate({f(x)},{f(y)}) rotate({f(rotate)}) scale({f(local)})">']
        if outlined:
            width = 2 * self.stroke() / local
            for d in parts:
                group.append(
                    f'<path d="{d}" fill="none" stroke="{self.pal["outline"]}" '
                    f'stroke-width="{f(width)}" stroke-linejoin="round"/>'
                )
        for d in parts:
            group.append(f'<path d="{d}" fill="{fill}"/>')
        group.append("</g>")
        self.add("".join(group))

    def svg(self):
        return (
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" '
            f'viewBox="0 0 {W} {H}"><defs>{"".join(self.defs)}</defs>'
            f'<g transform="translate({f(self.tx)},{f(self.ty)}) scale({f(self.scale)})">'
            f'{"".join(self.body)}</g></svg>'
        )


def my_games(s):
    """A king beside the score sheet of a game: the games you played."""
    p = s.pal
    rows = [(70, 84), (92, 58), (58, 96), (84, 72), (66, 90), (90, 54), (74, 80)]
    sheet = [
        '<g transform="translate(706,204) rotate(-9)">',
        f'<path d="{rrect(-160, -214, 320, 428, 26)}" fill="{s.gradient(p["body"], -214, 214)}"/>',
        # The players' names over the moves.
        f'<path d="{rrect(-126, -176, 112, 18, 9)}" fill="{p["detail"]}"/>',
        f'<path d="{rrect(10, -176, 92, 18, 9)}" fill="{p["detail"]}"/>',
    ]
    for i, (white, black) in enumerate(rows):
        y = -118 + i * 46
        sheet.append(f'<path d="{rrect(-126, y, 16, 16, 5)}" fill="{p["detail_dim"]}"/>')
        sheet.append(f'<path d="{rrect(-96, y, white, 16, 8)}" fill="{p["detail"]}"/>')
        sheet.append(f'<path d="{rrect(22, y, black, 16, 8)}" fill="{p["detail"]}"/>')
    sheet.append("</g>")
    s.add("".join(sheet))
    s.piece("king", 522, 446, 0.84, "hero")


def repertoire(s):
    """The pawn that steps out of the rank: the opening you chose."""
    k = 0.92
    # Where it stood, then the pawn itself, then its neighbours in front.
    s.piece("pawn", 600, 418, k, "echo")
    s.piece("pawn", 600, 306, k, "hero")
    s.piece("pawn", 464, 418, k, "body", outlined=True)
    s.piece("pawn", 736, 418, k, "body", outlined=True)


def arrow(s, start, control, tip, width, head):
    tx, ty = tip[0] - control[0], tip[1] - control[1]
    n = math.hypot(tx, ty)
    tx, ty = tx / n, ty / n
    neck = (tip[0] - tx * head * 0.86, tip[1] - ty * head * 0.86)
    base = (tip[0] - tx * head, tip[1] - ty * head)
    half = head * 0.56
    left = (base[0] - ty * half, base[1] + tx * half)
    right = (base[0] + ty * half, base[1] - tx * half)
    color = s.pal["arrow"]
    s.add(
        f'<path d="M{f(start[0])},{f(start[1])} Q{f(control[0])},{f(control[1])} '
        f'{f(neck[0])},{f(neck[1])}" fill="none" stroke="{color}" '
        f'stroke-width="{f(width)}" stroke-linecap="round"/>'
        f'<path d="M{f(tip[0])},{f(tip[1])} L{f(left[0])},{f(left[1])} '
        f'L{f(right[0])},{f(right[1])} Z" fill="{color}" stroke="{color}" '
        f'stroke-width="{f(width * 0.3)}" stroke-linejoin="round"/>'
    )


def prep(s):
    """A knight forking two pawns: the plan made before the game."""
    nose = (486, 178)
    arrow(s, nose, (556, 130), (610, 120), 15, 40)
    arrow(s, nose, (568, 212), (612, 292), 15, 40)
    s.piece("pawn", 678, 190, 0.52, "body", outlined=True)
    s.piece("pawn", 678, 392, 0.52, "body", outlined=True)
    s.piece("knight", 382, 374, 0.9, "hero")


def drum(s, x, y, rotate, wall, faces, top, mark=True, scale=1.0):
    p = s.pal
    rx, ry, tier, gap, tiers = 150, 40, 78, 9, 3
    out = [f'<g transform="translate({f(x)},{f(y)}) rotate({f(rotate)}) scale({f(scale)})">']
    total = tiers * tier + (tiers - 1) * gap
    fill = s.gradient(p[wall], 0, total + 2 * ry)
    for i in range(tiers - 1, -1, -1):
        level = ry + i * (tier + gap)
        side = (
            f"M{-rx},{f(level)} L{-rx},{f(level + tier)} A{rx},{ry} 0 0 0 {rx},{f(level + tier)} "
            f"L{rx},{f(level)} A{rx},{ry} 0 0 1 {-rx},{f(level)} Z"
        )
        out.append(f'<path d="{side}" fill="{fill}"/>')
        # The face each disc shows above the one in front of it.
        face = s.gradient(p[top if i == 0 else faces], level - ry, level + ry)
        out.append(f'<ellipse cx="0" cy="{f(level)}" rx="{rx}" ry="{ry}" fill="{face}"/>')
    if mark:
        # The board mark on the middle disc: this database holds games.
        side = 30
        cy = ry + tier + gap + ry + tier / 2 - 3
        tones = [p["hero"][0], p["detail"]]
        cells = [
            (-side, cy - side, (5, 0, 0, 0)),
            (0, cy - side, (0, 5, 0, 0)),
            (-side, cy, (0, 0, 0, 5)),
            (0, cy, (0, 0, 5, 0)),
        ]
        for n, (cx, cy_, radii) in enumerate(cells):
            tl, tr, br, bl = radii
            d = (
                f"M{f(cx + tl)},{f(cy_)} L{f(cx + side - tr)},{f(cy_)} "
                f"Q{f(cx + side)},{f(cy_)} {f(cx + side)},{f(cy_ + tr)} "
                f"L{f(cx + side)},{f(cy_ + side - br)} "
                f"Q{f(cx + side)},{f(cy_ + side)} {f(cx + side - br)},{f(cy_ + side)} "
                f"L{f(cx + bl)},{f(cy_ + side)} Q{f(cx)},{f(cy_ + side)} {f(cx)},{f(cy_ + side - bl)} "
                f"L{f(cx)},{f(cy_ + tl)} Q{f(cx)},{f(cy_)} {f(cx + tl)},{f(cy_)} Z"
            )
            out.append(f'<path d="{d}" fill="{tones[(n + n // 2) % 2]}"/>')
    out.append("</g>")
    s.add("".join(out))


def library(s):
    """A database of games, and another behind it."""
    drum(s, 456, 148, -13, "echo", "echo_lid", "echo_lid", mark=False, scale=0.84)
    drum(s, 612, 42, -8, "body", "lid", "hero")


SCENES = {
    "my_games": my_games,
    "repertoire": repertoire,
    "my_prep": prep,
    "library": library,
}

# Dark fills the tile and fades under the label's ramp. Light has no ramp,
# so the same drawing sits smaller in the top right, clear of the label:
# (scale, shift right, shift down) for each scene.
LIGHT_FRAMES = {
    "my_games": (0.48, 2, 0),
    "repertoire": (0.50, 0, 4),
    "my_prep": (0.535, -14, 2),
    "library": (0.49, 4, 4),
}


def frame(name, theme):
    if theme == "dark":
        return (1.0, 0, 0)
    scale, dx, dy = LIGHT_FRAMES[name]
    return (scale, W * (1 - scale) + dx, dy)


def render(name, theme, out_dir):
    scene = Scene(theme, frame(name, theme))
    SCENES[name](scene)
    suffix = "_light" if theme == "light" else ""
    target = os.path.join(out_dir, f"hub_{name}_simple{suffix}.webp")
    with tempfile.TemporaryDirectory() as tmp:
        svg, big, png = (os.path.join(tmp, n) for n in ("a.svg", "big.png", "a.png"))
        with open(svg, "w") as handle:
            handle.write(scene.svg())
        subprocess.run(["rsvg-convert", "-w", str(W * 3), "-h", str(H * 3), svg, "-o", big], check=True)
        subprocess.run(["magick", big, "-filter", "Lanczos", "-resize", f"{W}x{H}!", png], check=True)
        subprocess.run(["cwebp", "-quiet", "-lossless", "-exact", "-z", "9", png, "-o", target], check=True)
        if os.environ.get("KEEP_PNG"):
            subprocess.run(["cp", png, target.replace(".webp", ".png")], check=True)
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "assets", "pngs"))
    parser.add_argument("--only", default="")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for scene_name in SCENES:
        if args.only and scene_name not in args.only.split(","):
            continue
        for theme_name in PALETTES:
            print(render(scene_name, theme_name, args.out))
