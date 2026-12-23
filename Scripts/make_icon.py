#!/usr/bin/env python3
"""Render SimLink's minimal monochrome/slate iOS app icon with pure Pillow."""

from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "SimLink" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon1024.png"

S = 2  # 2x supersampling for crisp anti-aliased edges
N = 1024 * S


def px(value: float) -> int:
    return int(round(value * S))


def vertical_tone(size: tuple[int, int], top: tuple[int, int, int], bottom: tuple[int, int, int]) -> Image.Image:
    w, h = size
    strip = Image.new("RGB", (1, h))
    draw = ImageDraw.Draw(strip)
    for y in range(h):
        t = y / max(1, h - 1)
        color = tuple(int(round(top[i] + (bottom[i] - top[i]) * t)) for i in range(3))
        draw.point((0, y), fill=color)
    return strip.resize((w, h), Image.Resampling.BILINEAR).convert("RGBA")


def draw_sim_symbol(canvas: Image.Image) -> None:
    card_w, card_h = px(520), px(640)
    card_x = (N - card_w) // 2
    card_y = (N - card_h) // 2

    # Crisp SIM card silhouette with upper-right chamfer.
    mask = Image.new("L", (card_w, card_h), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle((0, 0, card_w - 1, card_h - 1), radius=px(76), fill=255)
    cut = px(148)
    md.polygon([(card_w - cut, 0), (card_w, 0), (card_w, cut)], fill=0)

    face = vertical_tone((card_w, card_h), (247, 248, 250), (232, 235, 240))
    card = Image.new("RGBA", (card_w, card_h), (0, 0, 0, 0))
    card.paste(face, (0, 0), mask)

    d = ImageDraw.Draw(card)

    # Minimal etched SIM contact pads (upper half).
    pad_box = (px(92), px(96), px(428), px(280))
    d.rounded_rectangle(pad_box, radius=px(32), fill=(214, 219, 227, 255))
    d.rounded_rectangle(
        (pad_box[0] + px(6), pad_box[1] + px(6), pad_box[2] - px(6), pad_box[3] - px(6)),
        radius=px(26),
        fill=(242, 244, 247, 255),
    )

    line_color = (196, 203, 214, 255)
    line_w = px(6)
    for x in (px(204), px(316)):
        d.line((x, pad_box[1] + px(8), x, pad_box[3] - px(8)), fill=line_color, width=line_w)
    for y in (px(158), px(218)):
        d.line((pad_box[0] + px(8), y, pad_box[2] - px(8), y), fill=line_color, width=line_w)

    # Clean opposing horizontal arrows (switch / link motif) in restrained slate + system blue.
    slate = (34, 38, 46, 255)
    accent = (10, 122, 255, 255)
    left = px(108)
    right = px(412)
    top_y = px(398)
    bot_y = px(512)
    stroke = px(38)
    r = stroke // 2
    head_w = px(78)
    head_h = px(62)

    # Right arrow (top, slate)
    d.line((left, top_y, right - px(36), top_y), fill=slate, width=stroke)
    d.ellipse((left - r, top_y - r, left + r, top_y + r), fill=slate)
    d.polygon(
        [(right - head_w, top_y - head_h), (right + px(6), top_y), (right - head_w, top_y + head_h)],
        fill=slate,
    )

    # Left arrow (bottom, subtle system blue)
    d.line((left + px(36), bot_y, right, bot_y), fill=accent, width=stroke)
    d.ellipse((right - r, bot_y - r, right + r, bot_y + r), fill=accent)
    d.polygon(
        [(left + head_w, bot_y - head_h), (left - px(6), bot_y), (left + head_w, bot_y + head_h)],
        fill=accent,
    )

    canvas.alpha_composite(card, (card_x, card_y))


def main() -> None:
    canvas = vertical_tone((N, N), (34, 38, 46), (22, 25, 31))
    draw_sim_symbol(canvas)

    icon = canvas.convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    icon.save(OUT, optimize=True)
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
