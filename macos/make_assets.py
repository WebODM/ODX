#!/usr/bin/env python3
"""
Generates the macOS app icon (ODX.png) and the DMG window background
(dmg-background.png, dmg-background@2x.png). Requires Pillow.

The DMG layout in dmg_settings.py must match the positions used here.
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT_DIR = os.path.dirname(os.path.abspath(__file__))
MONO_FONT = '/System/Library/Fonts/Menlo.ttc'
SANS_FONT = '/System/Library/Fonts/Helvetica.ttc'

# DMG window (points) and icon centers; keep in sync with dmg_settings.py
DMG_SIZE = (660, 400)
APPS_POS = (170, 185)
ODX_POS = (490, 185)
ICON_SIZE = 160


def paste_centered(dst, layer, center):
    """Paste the visible pixels of layer so that they are centered on center"""
    bbox = layer.getbbox()
    ink = layer.crop(bbox)
    dst.alpha_composite(ink, (round(center[0] - ink.width / 2), round(center[1] - ink.height / 2)))


def make_icon():
    size = 1024
    box = (100, 100, 924, 924)  # macOS icon grid
    radius = 185

    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius, fill=255)

    top, bottom = (58, 58, 62), (22, 22, 24)
    gradient = Image.new('RGBA', (size, size))
    draw = ImageDraw.Draw(gradient)
    for y in range(size):
        t = min(max((y - box[1]) / (box[3] - box[1]), 0), 1)
        draw.line([(0, y), (size, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))

    icon = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    shadow = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    shadow.putalpha(mask.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.35)))
    icon.alpha_composite(shadow, (0, 10))
    icon.paste(gradient, (0, 0), mask)
    ImageDraw.Draw(icon).rounded_rectangle(box, radius, outline=(255, 255, 255, 40), width=4)

    prompt = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    font = ImageFont.truetype(MONO_FONT, 340, index=1)  # Menlo Bold
    ImageDraw.Draw(prompt).text((100, 100), '>_', font=font, fill=(235, 235, 235, 255))
    paste_centered(icon, prompt, ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2))

    icon.save(os.path.join(OUT_DIR, 'ODX.png'))


def make_dmg_background(scale):
    w, h = DMG_SIZE[0] * scale, DMG_SIZE[1] * scale
    bg = Image.new('RGBA', (w, h), (246, 246, 248, 255))
    draw = ImageDraw.Draw(bg)

    # Arrow from ODX (right) to Applications (left)
    color = (120, 120, 128, 255)
    y = APPS_POS[1] * scale
    x_start = (ODX_POS[0] - ICON_SIZE / 2 - 30) * scale
    x_end = (APPS_POS[0] + ICON_SIZE / 2 + 30) * scale
    head = 22 * scale
    draw.line([(x_start, y), (x_end + head * 0.8, y)], fill=color, width=8 * scale)
    draw.polygon([(x_end, y), (x_end + head, y - head * 0.8), (x_end + head, y + head * 0.8)], fill=color)

    font = ImageFont.truetype(SANS_FONT, 15 * scale)
    text = 'Drag ODX to the Applications folder to install'
    l, t, r, b = draw.textbbox((0, 0), text, font=font)
    draw.text(((w - (r - l)) / 2 - l, (DMG_SIZE[1] - 55) * scale), text, font=font, fill=(110, 110, 118, 255))

    suffix = '' if scale == 1 else '@%sx' % scale
    bg.save(os.path.join(OUT_DIR, 'dmg-background%s.png' % suffix), dpi=(72 * scale, 72 * scale))


if __name__ == '__main__':
    make_icon()
    make_dmg_background(1)
    make_dmg_background(2)
