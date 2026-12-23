#!/usr/bin/env python3
"""Render SimLink's Light, Dark, and Tinted iOS app icons with pure Pillow."""

from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
APPICON_DIR = ROOT / "SimLink" / "Assets.xcassets" / "AppIcon.appiconset"

S = 4  # 4x supersampling (4096 -> 1024) for razor-sharp anti-aliased curves
N = 1024 * S


def px(value: float) -> float:
    return value * S


def ipx(value: float) -> int:
    return int(round(value * S))


def vertical_gradient(
    size: tuple[int, int],
    top: tuple[int, int, int],
    bottom: tuple[int, int, int],
) -> Image.Image:
    w, h = size
    strip = Image.new("RGB", (1, h))
    draw = ImageDraw.Draw(strip)
    for y in range(h):
        t = y / max(1, h - 1)
        # Smooth ease curve for natural anodized aluminum look
        e = t * t * (3.0 - 2.0 * t)
        color = tuple(int(round(top[i] + (bottom[i] - top[i]) * e)) for i in range(3))
        draw.point((0, y), fill=color)
    return strip.resize((w, h), Image.Resampling.BILINEAR).convert("RGBA")


def rounded_polygon_points(
    vertices: list[tuple[float, float]],
    radii: list[float],
    steps: int = 28,
) -> list[tuple[float, float]]:
    """Build a smooth polygon with mathematically tangent circular arcs at every corner."""
    pts: list[tuple[float, float]] = []
    n = len(vertices)
    for i in range(n):
        p_prev = vertices[(i - 1) % n]
        p_curr = vertices[i]
        p_next = vertices[(i + 1) % n]
        r = radii[i]

        v1x, v1y = p_prev[0] - p_curr[0], p_prev[1] - p_curr[1]
        v2x, v2y = p_next[0] - p_curr[0], p_next[1] - p_curr[1]
        len1 = math.hypot(v1x, v1y)
        len2 = math.hypot(v2x, v2y)
        u1x, u1y = v1x / len1, v1y / len1
        u2x, u2y = v2x / len2, v2y / len2

        dot = max(-1.0, min(1.0, u1x * u2x + u1y * u2y))
        theta = math.acos(dot)
        half = theta / 2.0
        dist = min(r / math.tan(half), len1 * 0.45, len2 * 0.45)
        eff_r = dist * math.tan(half)

        t1 = (p_curr[0] + u1x * dist, p_curr[1] + u1y * dist)
        t2 = (p_curr[0] + u2x * dist, p_curr[1] + u2y * dist)

        bx, by = u1x + u2x, u1y + u2y
        blen = math.hypot(bx, by)
        bx, by = bx / blen, by / blen
        center_dist = eff_r / math.sin(half)
        cx = p_curr[0] + bx * center_dist
        cy = p_curr[1] + by * center_dist

        a1 = math.atan2(t1[1] - cy, t1[0] - cx)
        a2 = math.atan2(t2[1] - cy, t2[0] - cx)
        diff = a2 - a1
        while diff <= -math.pi:
            diff += 2 * math.pi
        while diff > math.pi:
            diff -= 2 * math.pi

        for s in range(steps + 1):
            a = a1 + diff * (s / steps)
            pts.append((cx + eff_r * math.cos(a), cy + eff_r * math.sin(a)))
    return pts


def draw_round_segment(
    draw: ImageDraw.ImageDraw,
    p1: tuple[float, float],
    p2: tuple[float, float],
    width: float,
    fill: tuple[int, int, int, int],
) -> None:
    """Draw a smooth capsule-capped line segment (true semicircular caps)."""
    x1, y1 = p1
    x2, y2 = p2
    dx, dy = x2 - x1, y2 - y1
    length = math.hypot(dx, dy)
    r = width / 2.0
    if length > 1e-6:
        nx, ny = -dy / length * r, dx / length * r
        draw.polygon(
            [(x1 + nx, y1 + ny), (x2 + nx, y2 + ny), (x2 - nx, y2 - ny), (x1 - nx, y1 - ny)],
            fill=fill,
        )
    draw.ellipse((x1 - r, y1 - r, x1 + r, y1 + r), fill=fill)
    draw.ellipse((x2 - r, y2 - r, x2 + r, y2 + r), fill=fill)


def draw_sf_arrow(
    draw: ImageDraw.ImageDraw,
    x_left: float,
    x_right: float,
    y: float,
    pointing_right: bool,
    stroke: float,
    chevron: float,
    fill: tuple[int, int, int, int],
) -> None:
    """Draw an SF Symbols-style rounded-cap open chevron arrow."""
    draw_round_segment(draw, (x_left, y), (x_right, y), stroke, fill)
    if pointing_right:
        tip = (x_right, y)
        upper = (x_right - chevron, y - chevron)
        lower = (x_right - chevron, y + chevron)
    else:
        tip = (x_left, y)
        upper = (x_left + chevron, y - chevron)
        lower = (x_left + chevron, y + chevron)
    draw_round_segment(draw, upper, tip, stroke, fill)
    draw_round_segment(draw, lower, tip, stroke, fill)


def draw_sim_chip(
    canvas: Image.Image,
    box: tuple[float, float, float, float],
    plate_top: tuple[int, int, int],
    plate_bottom: tuple[int, int, int],
    groove_color: tuple[int, int, int, int],
    rim_color: tuple[int, int, int, int],
) -> None:
    """Render an authentic, clean 6-pad SIM contact chip with rounded grooves."""
    x0, y0, x1, y1 = (int(round(v)) for v in box)
    w, h = x1 - x0, y1 - y0
    radius = ipx(34)

    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)

    chip = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    fill = vertical_gradient((w, h), plate_top, plate_bottom)
    chip.paste(fill, (0, 0), mask)

    d = ImageDraw.Draw(chip)
    gw = ipx(9)
    # Two vertical contact dividers + center horizontal splits matching real SIM pad topology.
    vx1 = int(round(w * 0.34))
    vx2 = int(round(w * 0.66))
    hy_mid = h // 2
    hy_top = int(round(h * 0.33))
    hy_bot = int(round(h * 0.67))

    # Left & right side contact splits
    draw_round_segment(d, (0, hy_top), (vx1, hy_top), gw, groove_color)
    draw_round_segment(d, (0, hy_bot), (vx1, hy_bot), gw, groove_color)
    draw_round_segment(d, (vx2, hy_top), (w, hy_top), gw, groove_color)
    draw_round_segment(d, (vx2, hy_bot), (w, hy_bot), gw, groove_color)

    # Vertical main rails with clean center bridge gap
    draw_round_segment(d, (vx1, 0), (vx1, h), gw, groove_color)
    draw_round_segment(d, (vx2, 0), (vx2, h), gw, groove_color)
    # Subtle middle bar splitting top/bottom center pads
    draw_round_segment(d, (vx1, hy_mid), (vx2, hy_mid), gw, groove_color)

    # Clean outer rim masked inside the rounded chip silhouette
    rim = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        (ipx(2), ipx(2), w - ipx(3), h - ipx(3)),
        radius=max(1, radius - ipx(2)),
        outline=rim_color,
        width=ipx(5),
    )
    chip.alpha_composite(rim)
    chip.putalpha(Image.composite(chip.getchannel("A"), Image.new("L", (w, h), 0), mask))
    canvas.alpha_composite(chip, (x0, y0))


def render_variant(
    filename: str,
    bg_top: tuple[int, int, int],
    bg_bottom: tuple[int, int, int],
    card_top: tuple[int, int, int],
    card_bottom: tuple[int, int, int],
    card_rim: tuple[int, int, int, int],
    shadow_alpha: int,
    chip_top: tuple[int, int, int],
    chip_bottom: tuple[int, int, int],
    chip_groove: tuple[int, int, int, int],
    chip_rim: tuple[int, int, int, int],
    arrow_primary: tuple[int, int, int, int],
    arrow_accent: tuple[int, int, int, int],
) -> None:
    canvas = vertical_gradient((N, N), bg_top, bg_bottom)

    # Optical safe bounds (~66% height, centered cleanly inside iOS squircle mask)
    card_w = px(536)
    card_h = px(664)
    left = (N - card_w) / 2.0
    top = (N - card_h) / 2.0
    right = left + card_w
    bottom = top + card_h
    chamfer = px(142)

    vertices = [
        (left, top),
        (right - chamfer, top),
        (right, top + chamfer),
        (right, bottom),
        (left, bottom),
    ]
    # Smooth corner radii at all 5 vertices (including gentler bends at the 135-deg chamfer!)
    radii = [px(76), px(42), px(42), px(76), px(76)]
    poly = rounded_polygon_points(vertices, radii, steps=32)

    # Full-canvas mask for the SIM silhouette
    card_mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(card_mask).polygon(poly, fill=255)

    # Subtle grounded drop shadow (monochrome, low radius, no glow)
    if shadow_alpha > 0:
        shadow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
        s_poly = [(x, y + px(22)) for (x, y) in poly]
        ImageDraw.Draw(shadow).polygon(s_poly, fill=(0, 0, 0, shadow_alpha))
        shadow = shadow.filter(ImageFilter.GaussianBlur(px(28)))
        canvas.alpha_composite(shadow)

    # SIM plate body
    plate = vertical_gradient((N, N), card_top, card_bottom)
    card_layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    card_layer.paste(plate, (0, 0), card_mask)

    # Crisp subtle edge highlight/rim along the SIM plate
    rim_layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ImageDraw.Draw(rim_layer).line(poly + [poly[0]], fill=card_rim, width=ipx(6), joint="curve")
    rim_layer.putalpha(Image.composite(rim_layer.getchannel("A"), Image.new("L", (N, N), 0), card_mask))
    card_layer.alpha_composite(rim_layer)

    canvas.alpha_composite(card_layer)

    # Metallic SIM contact chip (upper interior)
    chip_w = px(352)
    chip_h = px(208)
    chip_x0 = (N - chip_w) / 2.0
    chip_y0 = top + px(112)
    draw_sim_chip(
        canvas,
        (chip_x0, chip_y0, chip_x0 + chip_w, chip_y0 + chip_h),
        plate_top=chip_top,
        plate_bottom=chip_bottom,
        groove_color=chip_groove,
        rim_color=chip_rim,
    )

    # Precision SF-style opposing arrows (lower interior)
    arrows = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ad = ImageDraw.Draw(arrows)
    arrow_x0 = left + px(118)
    arrow_x1 = right - px(118)
    arrow_top_y = top + px(426)
    arrow_bot_y = top + px(546)
    stroke = px(32)
    chevron = px(44)

    draw_sf_arrow(ad, arrow_x0, arrow_x1, arrow_top_y, pointing_right=True, stroke=stroke, chevron=chevron, fill=arrow_primary)
    draw_sf_arrow(ad, arrow_x0, arrow_x1, arrow_bot_y, pointing_right=False, stroke=stroke, chevron=chevron, fill=arrow_accent)
    canvas.alpha_composite(arrows)

    out_path = APPICON_DIR / filename
    icon = canvas.convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS)
    APPICON_DIR.mkdir(parents=True, exist_ok=True)
    icon.save(out_path, optimize=True)
    print(f"wrote {out_path} ({out_path.stat().st_size} bytes)")


def main() -> None:
    # Default (Light) — Space Black anodized metal + clean frosted titanium-white SIM
    render_variant(
        filename="AppIcon1024.png",
        bg_top=(38, 42, 50),
        bg_bottom=(18, 20, 26),
        card_top=(251, 252, 254),
        card_bottom=(231, 235, 242),
        card_rim=(255, 255, 255, 195),
        shadow_alpha=95,
        chip_top=(228, 233, 240),
        chip_bottom=(210, 217, 227),
        chip_groove=(245, 247, 250, 255),
        chip_rim=(192, 200, 212, 210),
        arrow_primary=(30, 34, 43, 255),
        arrow_accent=(0, 122, 255, 255),
    )

    # Dark Mode (iOS 18+) — Dark obsidian glass + dark anodized SIM card
    render_variant(
        filename="AppIcon1024-Dark.png",
        bg_top=(28, 31, 38),
        bg_bottom=(11, 13, 17),
        card_top=(52, 57, 68),
        card_bottom=(36, 40, 48),
        card_rim=(112, 122, 140, 120),
        shadow_alpha=120,
        chip_top=(70, 77, 91),
        chip_bottom=(56, 62, 74),
        chip_groove=(38, 42, 50, 255),
        chip_rim=(96, 106, 124, 140),
        arrow_primary=(236, 240, 246, 255),
        arrow_accent=(10, 132, 255, 255),
    )

    # Tinted Mode (iOS 18+) — High-contrast monochrome luminance artwork
    render_variant(
        filename="AppIcon1024-Tinted.png",
        bg_top=(22, 22, 24),
        bg_bottom=(8, 8, 10),
        card_top=(224, 224, 228),
        card_bottom=(192, 192, 198),
        card_rim=(255, 255, 255, 160),
        shadow_alpha=85,
        chip_top=(182, 182, 188),
        chip_bottom=(162, 162, 168),
        chip_groove=(212, 212, 218, 255),
        chip_rim=(148, 148, 154, 190),
        arrow_primary=(24, 24, 28, 255),
        arrow_accent=(84, 84, 92, 255),
    )


if __name__ == "__main__":
    main()
