#!/usr/bin/env python3
"""Draws art/splash.png, the developer logo shown at launch: a pixel psi
over "an original game by wph", centered on a portrait screen in the
game's space color. Needs Pillow.

    python3 tools/make_splash.py art/splash.png fonts/Nunito-ExtraBold.ttf
"""
import sys
from PIL import Image, ImageDraw, ImageFont
OUT = sys.argv[1]
FONT = sys.argv[2]
# A chunky psi: two arms that rise from a bowl, a stem through the middle
# with a pointed top, and a short foot. '#' main, '+' highlight.
PSI = [
    "......+##......",
    "+#....+##....+#",
    "+#....+##....+#",
    "+#....+##....+#",
    "+#....+##....+#",
    "+#....+##....+#",
    "+##...+##...+##",
    ".+##..+##..+##.",
    "..+##########..",
    "...+########...",
    "......+##......",
    "......+##......",
    "......+##......",
    "....+######....",
]
W_, H_ = 1290, 2796
BG = (12, 14, 34)
MAIN = (255, 210, 63)
LIGHT = (255, 236, 150)
SHADOW = (214, 104, 40)
TEXT = (195, 188, 224)
img = Image.new("RGB", (W_, H_), BG)
d = ImageDraw.Draw(img)
px = 26
gw = len(PSI[0]) * px
gh = len(PSI) * px
x0 = (W_ - gw) // 2
y0 = H_ // 2 - gh + 40
# Drop shadow one pixel down, then the glyph.
for pass_n in (0, 1):
    for r, row in enumerate(PSI):
        for c, ch in enumerate(row):
            if ch == ".":
                continue
            x = x0 + c * px
            y = y0 + r * px + (px if pass_n == 0 else 0)
            col = SHADOW if pass_n == 0 else (LIGHT if ch == "+" else MAIN)
            d.rectangle([x, y, x + px - 1, y + px - 1], fill=col)
# Pixel text: drawn small without smoothing, then scaled up square.
small = 13
f = ImageFont.truetype(FONT, small)
msg = "an original game by wph"
tw = int(d.textlength(msg, font=f)) + 4
t = Image.new("L", (tw, small + 8), 0)
td = ImageDraw.Draw(t)
td.fontmode = "1"
td.text((2, 1), msg, font=f, fill=255)
k = 4
t = t.resize((t.width * k, t.height * k), Image.NEAREST)
ty = y0 + gh + px + 70
img.paste(Image.new("RGB", t.size, TEXT), ((W_ - t.width) // 2, ty), t)
img.save(OUT, optimize=True)
