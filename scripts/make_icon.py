"""Telecadeta app icon: a bitmap-font T pushed back into a block, in three indigo tones.

    python3 make_icon.py [out.png] [size]

Writes an opaque square PNG (RGB, no alpha, square corners: iOS applies the mask).
Defaults: AppIcon-1024.png, 1024 px. Change the constants below and run again.
"""
import sys

from PIL import Image, ImageDraw

BG = (0x15, 0x14, 0x2E)      # background, deep indigo
FRONT = (0x7D, 0x7A, 0xFF)   # front faces (the app's dark-mode accent)
TOP = (0xB9, 0xB7, 0xFF)     # top faces
SIDE = (0x4E, 0x4C, 0xC9)    # right faces
SEAM = (0x69, 0x66, 0xEE)    # lines between pixels on the front
DEPTH = 0.42                 # how far the block is pushed back, in bitmap pixels
FIT_W, FIT_H = 0.70, 0.62    # share of the icon the drawing may fill

# 7x7 bitmap T: the arm ends drop one pixel, the foot is three pixels wide
T = ["#######",
     "#..#..#",
     "...#...",
     "...#...",
     "...#...",
     "...#...",
     "..###.."]


def shapes():
    cells = {(c, r) for r, row in enumerate(T) for c, ch in enumerate(row) if ch == "#"}
    back, front = [], []
    for c, r in sorted(cells):
        if (c, r - 1) not in cells:  # top face
            back.append(([(c, r), (c + 1, r), (c + 1 + DEPTH, r - DEPTH), (c + DEPTH, r - DEPTH)], TOP, None))
        if (c + 1, r) not in cells:  # right face
            back.append(([(c + 1, r), (c + 1, r + 1), (c + 1 + DEPTH, r + 1 - DEPTH), (c + 1 + DEPTH, r - DEPTH)],
                         SIDE, None))
        front.append(([(c, r), (c + 1, r), (c + 1, r + 1), (c, r + 1)], FRONT, SEAM))
    return back + front  # faces that recede first, the front on top


def render(size=1024, ss=2):
    m = size * ss
    polys = shapes()
    xs = [x for pts, _, _ in polys for x, _ in pts]
    ys = [y for pts, _, _ in polys for _, y in pts]
    s = min(FIT_W * m / (max(xs) - min(xs)), FIT_H * m / (max(ys) - min(ys)))
    ox = m / 2 - s * (min(xs) + max(xs)) / 2
    oy = m / 2 - s * (min(ys) + max(ys)) / 2
    im = Image.new("RGB", (m, m), BG)
    d = ImageDraw.Draw(im)
    for pts, fill, seam in polys:
        xy = [(ox + s * x, oy + s * y) for x, y in pts]
        if seam:
            d.polygon(xy, fill=fill, outline=seam, width=max(1, int(s * 0.03)))
        else:
            d.polygon(xy, fill=fill)
    return im.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "AppIcon-1024.png"
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 1024
    render(size).save(out, optimize=True)
    print(out, size)
