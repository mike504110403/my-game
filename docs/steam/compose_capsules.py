#!/usr/bin/env python3
"""Compose the full Steam capsule set from keyart_b.png + typography.

Title is rendered with a real font (Copperplate) — never AI-generated text.
Source art: 1024x1024, thin parchment border (~20px), black upper half with
hooded figure, horizon ~72% height, tentacles bottom.
"""
import os
from PIL import Image, ImageDraw, ImageFont

SRC = os.path.join(os.path.dirname(__file__), "keyart_b.png")
OUT = os.path.join(os.path.dirname(__file__), "steam")
os.makedirs(OUT, exist_ok=True)

FONT_PATH = "/System/Library/Fonts/Supplemental/Copperplate.ttc"
BONE = (232, 220, 192, 255)
BLOOD = (170, 20, 24, 255)
BLACK = (10, 8, 6)

art = Image.open(SRC).convert("RGB")
W, H = art.size
B = 22  # parchment border
inner = art.crop((B, B, W - B, H - B))  # 980x980-ish
IW, IH = inner.size


def font_at(size):
    return ImageFont.truetype(FONT_PATH, size=size, index=0)


def draw_tracked(draw, xy, text, font, fill, tracking):
    """Draw text with letter-spacing; returns total width."""
    x, y = xy
    for ch in text:
        draw.text((x, y), ch, font=font, fill=fill)
        w = draw.textlength(ch, font=font)
        x += w + tracking
    return x - tracking - xy[0]


def tracked_width(draw, text, font, tracking):
    return sum(draw.textlength(c, font=font) for c in text) + tracking * (len(text) - 1)


def add_title(img, rel_y=0.16, rel_height=0.13, subtitle=None):
    """Center 'SANITY TOLL' in the upper black area with a soft shadow."""
    d = ImageDraw.Draw(img)
    w, h = img.size
    size = int(h * rel_height)
    f = font_at(size)
    tracking = int(size * 0.18)
    text = "SANITY TOLL"
    tw = tracked_width(d, text, f, tracking)
    # scale down if wider than 92% of the canvas
    if tw > w * 0.92:
        size = int(size * w * 0.92 / tw)
        f = font_at(size)
        tracking = int(size * 0.18)
        tw = tracked_width(d, text, f, tracking)
    x = (w - tw) / 2
    y = h * rel_y
    # soft shadow for readability
    for ox, oy in [(-2, -2), (2, -2), (-2, 2), (2, 2), (0, 3), (3, 0)]:
        draw_tracked(d, (x + ox, y + oy), text, f, (0, 0, 0, 255), tracking)
    draw_tracked(d, (x, y), text, f, BONE, tracking)
    # thin blood-red rule under the title
    ry = y + size * 1.25
    d.rectangle([w * 0.5 - tw * 0.35, ry, w * 0.5 + tw * 0.35, ry + max(2, size // 24)], fill=BLOOD)
    if subtitle:
        sf = font_at(int(size * 0.34))
        st_tracking = int(size * 0.10)
        stw = tracked_width(d, subtitle, sf, st_tracking)
        draw_tracked(d, ((w - stw) / 2, ry + size * 0.22), subtitle, sf, BONE, st_tracking)
    return img


def crop_band(aspect_w, aspect_h, focus_y=0.48):
    """Crop the widest possible band of `inner` at the given aspect,
    vertically centered on focus_y (fraction of inner height)."""
    target = aspect_h / aspect_w
    if IH / IW >= target:
        cw, ch = IW, int(IW * target)
    else:
        ch, cw = IH, int(IH / target)
    cy = int(IH * focus_y - ch / 2)
    cy = max(0, min(IH - ch, cy))
    cx = (IW - cw) // 2
    return inner.crop((cx, cy, cx + cw, cy + ch))


def out(img, name):
    img.save(os.path.join(OUT, name), "PNG")
    print(name, img.size)


# --- wide capsules: focus on the hood (its apex ~0.36, eye ~0.50 of inner) ---
header = crop_band(920, 430, focus_y=0.52).resize((920, 430), Image.LANCZOS)
add_title(header, rel_y=0.07, rel_height=0.155)
out(header, "header_920x430.png")

small = crop_band(462, 174, focus_y=0.52).resize((462, 174), Image.LANCZOS)
add_title(small, rel_y=0.06, rel_height=0.22)
out(small, "small_462x174.png")

main = crop_band(1232, 706, focus_y=0.50).resize((1232, 706), Image.LANCZOS)
add_title(main, rel_y=0.06, rel_height=0.14)
out(main, "main_1232x706.png")

# --- vertical capsules: full inner height ---
vert = crop_band(748, 896, focus_y=0.5).resize((748, 896), Image.LANCZOS)
add_title(vert, rel_y=0.055, rel_height=0.085)
out(vert, "vertical_748x896.png")

lib = crop_band(600, 900, focus_y=0.5).resize((600, 900), Image.LANCZOS)
add_title(lib, rel_y=0.055, rel_height=0.075)
out(lib, "library_600x900.png")

# --- hero: black canvas, art scaled to full height, centered, edge fade ---
hero = Image.new("RGB", (3840, 1240), BLACK)
scaled = inner.resize((int(IW * 1240 / IH), 1240), Image.LANCZOS)
sx = (3840 - scaled.width) // 2
# horizontal fade mask so the art melts into the black canvas
mask = Image.new("L", scaled.size, 255)
md = ImageDraw.Draw(mask)
fade = scaled.width // 6
for i in range(fade):
    a = int(255 * i / fade)
    md.line([(i, 0), (i, scaled.height)], fill=a)
    md.line([(scaled.width - 1 - i, 0), (scaled.width - 1 - i, scaled.height)], fill=a)
hero.paste(scaled, (sx, 0), mask)
out(hero, "library_hero_3840x1240.png")

# --- logo: transparent title treatment (goes over the hero in library) ---
logo = Image.new("RGBA", (1280, 720), (0, 0, 0, 0))
add_title(logo, rel_y=0.30, rel_height=0.16)
out(logo, "logo_1280x720.png")

print("DONE")
