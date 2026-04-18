"""
droidBridge icon — MacBook → arrow → Android phone.
Instantly communicates "transfer files from Mac to Android".
"""

import math
from PIL import Image, ImageDraw, ImageFilter

S = 1024   # canvas size
PAD = int(S * 0.10)

img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# ── 1. Background: deep navy with subtle radial glow ─────────────────────────
bg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
bg_draw = ImageDraw.Draw(bg)

for r in range(S // 2, 0, -4):
    t = r / (S / 2)
    col = (
        int(10 + 22 * (1 - t)),
        int(14 + 30 * (1 - t)),
        int(35 + 50 * (1 - t)),
        255,
    )
    bg_draw.ellipse([S//2 - r, S//2 - r, S//2 + r, S//2 + r], fill=col)

# fill corners
bg_draw.rectangle([0, 0, S, S], fill=(10, 14, 35, 255))
for r in range(S // 2, 0, -4):
    t = r / (S / 2)
    col = (
        int(10 + 22 * (1 - t)),
        int(14 + 30 * (1 - t)),
        int(35 + 50 * (1 - t)),
        255,
    )
    bg_draw.ellipse([S//2 - r, S//2 - r, S//2 + r, S//2 + r], fill=col)

img = Image.alpha_composite(img, bg)

draw = ImageDraw.Draw(img)

# ── 2. MacBook (left side) ────────────────────────────────────────────────────
# Laptop sits in left third, vertically centred
LX = int(S * 0.08)          # left edge of laptop
LW = int(S * 0.30)          # laptop width
LH = int(S * 0.20)          # screen height
LY = int(S * 0.32)          # top of screen
LID_R = 8                   # corner radius

MAC_BODY  = (200, 210, 225, 255)   # silver
MAC_DARK  = (140, 150, 165, 255)
MAC_SCREEN_BG = (15, 25, 50, 255)
BLUE_GLOW = (0, 122, 255, 255)

# ---- screen lid
draw.rounded_rectangle([LX, LY, LX + LW, LY + LH], radius=LID_R, fill=MAC_BODY)
# screen bezel inset
BZ = 8
draw.rounded_rectangle(
    [LX + BZ, LY + BZ, LX + LW - BZ, LY + LH - BZ],
    radius=4, fill=MAC_SCREEN_BG,
)
# tiny Apple-like glowing dot on screen (WiFi / ADB indicator)
cx_scr = LX + LW // 2
cy_scr = LY + LH // 2
for gr in range(24, 0, -2):
    alpha = int(200 * (1 - gr / 24) ** 1.5)
    draw.ellipse(
        [cx_scr - gr, cy_scr - gr, cx_scr + gr, cy_scr + gr],
        fill=(0, 122, 255, alpha),
    )
draw.ellipse([cx_scr - 6, cy_scr - 6, cx_scr + 6, cy_scr + 6],
             fill=(255, 255, 255, 240))

# ---- base / keyboard
BASE_T = int(S * 0.03)
BASE_Y = LY + LH
draw.rounded_rectangle(
    [LX - 4, BASE_Y, LX + LW + 4, BASE_Y + BASE_T],
    radius=4, fill=MAC_BODY,
)
# thin keyboard area shading
draw.rounded_rectangle(
    [LX + 6, BASE_Y + 3, LX + LW - 6, BASE_Y + BASE_T - 3],
    radius=2, fill=MAC_DARK,
)
# trackpad
TP_W, TP_H = int(LW * 0.28), int(BASE_T * 0.5)
draw.rounded_rectangle(
    [LX + LW//2 - TP_W//2, BASE_Y + 4,
     LX + LW//2 + TP_W//2, BASE_Y + 4 + TP_H],
    radius=2, fill=MAC_DARK,
)

# blue glow behind laptop
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
mcx = LX + LW // 2
mcy = LY + LH // 2
for gr in range(120, 0, -4):
    a = int(60 * (1 - gr / 120) ** 2)
    gd.ellipse([mcx - gr, mcy - gr, mcx + gr, mcy + gr], fill=(0, 122, 255, a))
img = Image.alpha_composite(img, glow)
draw = ImageDraw.Draw(img)   # refresh after composite

# ── 3. Android Phone (right side) ────────────────────────────────────────────
PW = int(S * 0.20)          # phone width
PH = int(S * 0.38)          # phone height
PX = int(S * 0.68)          # phone left edge
PY = int(S * 0.22)          # phone top edge
PR = 22                     # corner radius

AND_GREEN  = (61, 220, 132, 255)
AND_BODY   = (40, 45, 60, 255)
AND_BORDER = (80, 90, 110, 255)

# green glow behind phone
glow2 = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gd2 = ImageDraw.Draw(glow2)
pcx = PX + PW // 2
pcy = PY + PH // 2
for gr in range(130, 0, -4):
    a = int(65 * (1 - gr / 130) ** 2)
    gd2.ellipse([pcx - gr, pcy - gr, pcx + gr, pcy + gr],
                fill=(61, 220, 132, a))
img = Image.alpha_composite(img, glow2)
draw = ImageDraw.Draw(img)

# phone body
draw.rounded_rectangle([PX, PY, PX + PW, PY + PH], radius=PR, fill=AND_BORDER)
draw.rounded_rectangle(
    [PX + 3, PY + 3, PX + PW - 3, PY + PH - 3],
    radius=PR - 2, fill=AND_BODY,
)

# screen area
SC_PAD = 10
SC_TOP = PY + int(PH * 0.08)
SC_BOT = PY + int(PH * 0.88)
draw.rounded_rectangle(
    [PX + SC_PAD, SC_TOP, PX + PW - SC_PAD, SC_BOT],
    radius=10, fill=MAC_SCREEN_BG,
)

# Android robot head (minimal: two square eyes, antennae) in green
RHW = int(PW * 0.45)
RHH = int(RHW * 0.65)
RHX = PX + PW // 2 - RHW // 2
RHY = PY + int(PH * 0.25)

# antennae
ANT_W = 3
draw.line([(RHX + RHW//4, RHY), (RHX + RHW//4 - 8, RHY - 16)],
          fill=AND_GREEN, width=ANT_W)
draw.line([(RHX + 3*RHW//4, RHY), (RHX + 3*RHW//4 + 8, RHY - 16)],
          fill=AND_GREEN, width=ANT_W)
draw.ellipse([RHX + RHW//4 - 10, RHY - 20,
              RHX + RHW//4 - 4,  RHY - 14], fill=AND_GREEN)
draw.ellipse([RHX + 3*RHW//4 + 4, RHY - 20,
              RHX + 3*RHW//4 + 10, RHY - 14], fill=AND_GREEN)

# robot head rounded rect
draw.rounded_rectangle([RHX, RHY, RHX + RHW, RHY + RHH], radius=8, fill=AND_GREEN)

# eyes (white)
EYE_R = int(RHW * 0.10)
EY = RHY + RHH // 2 - EYE_R
draw.ellipse([RHX + RHW//4 - EYE_R, EY,
              RHX + RHW//4 + EYE_R, EY + EYE_R*2], fill=(255, 255, 255, 240))
draw.ellipse([RHX + 3*RHW//4 - EYE_R, EY,
              RHX + 3*RHW//4 + EYE_R, EY + EYE_R*2], fill=(255, 255, 255, 240))

# robot body (below head)
RBY = RHY + RHH + 6
RBH = int(RHH * 0.8)
draw.rounded_rectangle(
    [RHX + 4, RBY, RHX + RHW - 4, RBY + RBH],
    radius=5, fill=AND_GREEN,
)

# home bar
HB_W = int(PW * 0.30)
HB_Y = SC_BOT + int((PY + PH - SC_BOT) * 0.45)
draw.rounded_rectangle(
    [PX + PW//2 - HB_W//2, HB_Y - 3,
     PX + PW//2 + HB_W//2, HB_Y + 3],
    radius=3, fill=(100, 115, 140, 200),
)

# ── 4. Transfer arrow (centre) ────────────────────────────────────────────────
# Arrow from right edge of laptop to left edge of phone
ARR_X0 = LX + LW + 14          # arrow start x
ARR_X1 = PX - 14               # arrow end x
ARR_Y  = S // 2 - int(S * 0.02)  # vertical centre (slightly above mid)

ARR_SHAFT_H = int(S * 0.055)
ARR_HEAD_W  = int(S * 0.065)
ARR_HEAD_H  = int(S * 0.13)

# gradient arrow: blue → green
N = ARR_X1 - ARR_X0
arrow_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
al = ImageDraw.Draw(arrow_layer)

shaft_top = ARR_Y - ARR_SHAFT_H // 2
shaft_bot = ARR_Y + ARR_SHAFT_H // 2
head_x    = ARR_X1 - ARR_HEAD_W

# draw shaft in gradient strips
for i in range(N):
    x = ARR_X0 + i
    if x >= head_x:
        break
    t = i / N
    r = int(0   + (61  - 0)   * t)
    g = int(122 + (220 - 122) * t)
    b = int(255 + (132 - 255) * t)
    al.line([(x, shaft_top), (x, shaft_bot)], fill=(r, g, b, 255))

# arrowhead (filled triangle)
for i in range(ARR_HEAD_W):
    t_head = (ARR_X0 + head_x - ARR_X0 + i) / N
    r = int(0   + (61  - 0)   * t_head)
    g = int(122 + (220 - 122) * t_head)
    b = int(255 + (132 - 255) * t_head)
    frac = i / ARR_HEAD_W
    half = int(ARR_HEAD_H / 2 * (1 - frac))
    al.line(
        [(head_x + i, ARR_Y - half), (head_x + i, ARR_Y + half)],
        fill=(r, g, b, 255),
    )

# soft glow behind arrow
glow3 = arrow_layer.filter(ImageFilter.GaussianBlur(14))
glow3_dim = glow3.point(lambda p: int(p * 0.55))
img = Image.alpha_composite(img, glow3_dim)
img = Image.alpha_composite(img, arrow_layer)
draw = ImageDraw.Draw(img)

# small file-stack icon above arrow shaft (3 stacked rectangles)
FX = (ARR_X0 + ARR_X1) // 2 - int(S * 0.04)
FY = ARR_Y - ARR_SHAFT_H // 2 - int(S * 0.10)
FW = int(S * 0.08)
FH = int(S * 0.055)
FSP = int(FH * 0.45)
FILE_COLS = [
    (255, 255, 255, 200),
    (180, 220, 255, 180),
    (100, 180, 255, 150),
]
for k, fc in enumerate(FILE_COLS):
    fy0 = FY + k * FSP
    draw.rounded_rectangle([FX, fy0, FX + FW, fy0 + FH], radius=4, fill=fc)
    # dog-ear
    DE = int(FH * 0.3)
    draw.polygon(
        [(FX + FW - DE, fy0), (FX + FW, fy0 + DE),
         (FX + FW - DE, fy0 + DE)],
        fill=(10, 14, 35, 200),
    )

# ── 5. macOS squircle mask ────────────────────────────────────────────────────
mask = Image.new("L", (S, S), 0)
md = ImageDraw.Draw(mask)
n = 5.0
cx = cy = S / 2
radius = S / 2 - 2
px_mask = mask.load()
for y in range(S):
    for x in range(S):
        nx = abs((x - cx) / radius)
        ny = abs((y - cy) / radius)
        if (nx ** n + ny ** n) ** (1 / n) <= 1.0:
            px_mask[x, y] = 255

img.putalpha(mask)

img.save("icon_1024.png")
print("Saved icon_1024.png")
