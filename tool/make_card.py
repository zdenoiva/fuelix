"""Generates a portrait Fuelix business card (55 x 85 mm) with the app icon."""

import io
import sys
from pathlib import Path

import segno
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "print"
OUT.mkdir(exist_ok=True)
sys.path.insert(0, str(ROOT / "tool"))

from make_icon import draw_pump as icon_pump, gradient as icon_gradient  # noqa: E402

DPI = 300
SS = 2
PX = DPI / 25.4 * SS

TRIM_W, TRIM_H = 55.0, 85.0
BLEED = 3.0
W = round((TRIM_W + 2 * BLEED) * PX)
H = round((TRIM_H + 2 * BLEED) * PX)
OFF = round(BLEED * PX)

BG_TOP = (5, 16, 12)
BG_BOTTOM = (8, 34, 25)
GREEN = (31, 211, 148)
WHITE = (255, 255, 255)
MUTED = (150, 182, 168)
TEXT = (206, 231, 220)
QR_DARK = (7, 35, 26)

FONT_DIR = Path(r"C:\Windows\Fonts")
FONT_REG = FONT_DIR / "segoeui.ttf"
FONT_SEMI = FONT_DIR / "seguisb.ttf"
FONT_BOLD = FONT_DIR / "segoeuib.ttf"


def mm(value: float) -> int:
    """Size in pixels (no bleed offset)."""
    return round(value * PX)


def pos(value: float) -> int:
    """Position in trim coordinates (3 mm bleed included)."""
    return OFF + round(value * PX)


def font(path: Path, size_mm: float) -> ImageFont.FreeTypeFont:
    path = path if path.exists() else FONT_BOLD
    return ImageFont.truetype(str(path), mm(size_mm))


def text(image, xy, value, fnt, fill, anchor="la"):
    ImageDraw.Draw(image).text(
        (pos(xy[0]), pos(xy[1])), value, font=fnt, fill=fill, anchor=anchor
    )


def rounded(size, radius_mm, fill):
    image = Image.new("RGBA", (round(size[0]), round(size[1])), (0, 0, 0, 0))
    ImageDraw.Draw(image).rounded_rectangle(
        [0, 0, round(size[0]) - 1, round(size[1]) - 1],
        radius=round(radius_mm * PX),
        fill=fill,
    )
    return image


def background() -> Image.Image:
    image = Image.new("RGB", (W, H), BG_TOP)
    draw = ImageDraw.Draw(image)
    for y in range(H):
        t = y / max(1, H - 1)
        color = tuple(
            round(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)
        )
        draw.line([(0, y), (W, y)], fill=color)

    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    cx, cy = pos(48), pos(88)
    radius = mm(52)
    steps = 40
    for i in range(steps, 0, -1):
        r = radius * i / steps
        alpha = int(24 * (1 - i / steps) ** 1.6)
        gd.ellipse(
            [cx - r, cy - r, cx + r, cy + r],
            fill=(31, 211, 148, alpha),
        )
    glow = glow.filter(ImageFilter.GaussianBlur(mm(7)))
    return Image.alpha_composite(image.convert("RGBA"), glow)


def app_icon(size_px: int) -> Image.Image:
    """The exact launcher artwork: green gradient + white pump."""
    icon = icon_gradient(size_px).convert("RGBA")
    icon_pump(icon, scale=0.92)
    mask = Image.new("L", (size_px, size_px), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, size_px - 1, size_px - 1],
        radius=round(size_px * 0.225),
        fill=255,
    )
    icon.putalpha(mask)
    return icon


def qr_image(url: str, target_px: int) -> Image.Image:
    qr = segno.make(url, error="q")
    modules = qr.symbol_size(scale=1, border=0)[0]
    module_px = max(4, target_px // modules)
    buffer = io.BytesIO()
    qr.save(
        buffer,
        kind="png",
        scale=module_px,
        border=0,
        dark="#" + "".join(f"{c:02x}" for c in QR_DARK),
        light=None,
    )
    buffer.seek(0)
    image = Image.open(buffer).convert("RGBA")
    size = module_px * modules
    return image.resize((size, size), Image.NEAREST)


def main() -> None:
    card = background()
    center_x = TRIM_W / 2

    # App icon, centered.
    icon_size = mm(12.0)
    icon = app_icon(icon_size)
    card.alpha_composite(
        icon,
        (pos(center_x) - icon_size // 2, pos(5.5)),
    )

    # Wordmark and tagline.
    text(
        card,
        (center_x, 24.7),
        "Fuelix",
        font(FONT_BOLD, 7.0),
        WHITE,
        anchor="ms",
    )
    text(
        card,
        (center_x, 28.7),
        "Palivo, servis a pripomienky",
        font(FONT_REG, 2.45),
        MUTED,
        anchor="ms",
    )

    # Android badge.
    badge_w, badge_h = mm(24.5), mm(4.4)
    badge = rounded((badge_w, badge_h), 2.3, (31, 211, 148, 30))
    border = ImageDraw.Draw(badge)
    border.rounded_rectangle(
        [0, 0, badge_w - 1, badge_h - 1],
        radius=round(2.3 * PX),
        outline=(31, 211, 148, 120),
        width=max(1, mm(0.12)),
    )
    card.alpha_composite(
        badge,
        (pos(center_x) - badge_w // 2, pos(32.2)),
    )
    text(
        card,
        (center_x, 35.1),
        "Android aplikácia",
        font(FONT_SEMI, 2.05),
        GREEN,
        anchor="ms",
    )

    # Feature lines.
    text(
        card,
        (center_x, 40.5),
        "Tankovanie · Servis · Štatistiky",
        font(FONT_REG, 2.3),
        TEXT,
        anchor="ms",
    )
    text(
        card,
        (center_x, 44.3),
        "Skenovanie bločkov · Pripomienky",
        font(FONT_REG, 2.3),
        TEXT,
        anchor="ms",
    )

    # QR tile.
    tile_mm = 25.5
    tile = rounded((mm(tile_mm), mm(tile_mm)), 3.8, WHITE + (255,))
    tx = pos((TRIM_W - tile_mm) / 2)
    ty = pos(46.5)
    card.alpha_composite(tile, (tx, ty))

    qr = qr_image("https://zdenoiva.github.io/fuelix/", mm(20.4))
    card.alpha_composite(
        qr,
        (tx + (tile.width - qr.width) // 2, ty + (tile.height - qr.height) // 2),
    )

    text(
        card,
        (center_x, 75.4),
        "Naskenuj a nainštaluj",
        font(FONT_SEMI, 2.4),
        TEXT,
        anchor="ms",
    )
    text(
        card,
        (center_x, 79.7),
        "zdenoiva.github.io/fuelix",
        font(FONT_SEMI, 2.5),
        GREEN,
        anchor="ms",
    )

    trimmed = card.crop(
        (
            OFF,
            OFF,
            OFF + round(TRIM_W * PX),
            OFF + round(TRIM_H * PX),
        )
    )

    bleed_png = OUT / "fuelix-card-55x85-bleed.png"
    bleed_pdf = OUT / "fuelix-card-55x85-bleed.pdf"
    trim_png = OUT / "fuelix-card-55x85.png"
    trim_pdf = OUT / "fuelix-card-55x85.pdf"

    card = card.resize((W // SS, H // SS), Image.LANCZOS)
    card.convert("RGB").save(bleed_png, dpi=(DPI, DPI))
    card.convert("RGB").save(bleed_pdf, "PDF", resolution=DPI)

    trimmed = trimmed.resize(
        (round(TRIM_W * PX / SS), round(TRIM_H * PX / SS)), Image.LANCZOS
    )
    trimmed.convert("RGB").save(trim_png, dpi=(DPI, DPI))
    trimmed.convert("RGB").save(trim_pdf, "PDF", resolution=DPI)

    for path in (bleed_png, bleed_pdf, trim_png, trim_pdf):
        print("written:", path)

    make_sheet()


def make_sheet() -> None:
    """A4 sheet with nine cards and crop marks for cutting."""
    src = Image.open(OUT / "fuelix-card-55x85-bleed.png").convert("RGB")
    mm_px = DPI / 25.4
    page = Image.new("RGB", (round(210 * mm_px), round(297 * mm_px)), "white")
    draw = ImageDraw.Draw(page)

    gutter = 10.0
    cols, rows = 3, 3
    content_w = cols * TRIM_W + (cols - 1) * gutter
    content_h = rows * TRIM_H + (rows - 1) * gutter
    x0 = (210 - content_w) / 2
    y0 = (297 - content_h) / 2

    positions: list[tuple[float, float]] = []
    for row in range(rows):
        for col in range(cols):
            x = x0 + col * (TRIM_W + gutter)
            y = y0 + row * (TRIM_H + gutter)
            positions.append((x, y))
            page.paste(
                src,
                (
                    round((x - BLEED) * mm_px),
                    round((y - BLEED) * mm_px),
                ),
            )

    mark_color = (105, 105, 105)
    offset = 1.5
    length = 3.0
    width = max(1, round(0.18 * mm_px))

    def mark(cx: float, cy: float, dx: int, dy: int) -> None:
        if dx:
            draw.line(
                [
                    (round((cx + dx * offset) * mm_px), round(cy * mm_px)),
                    (
                        round((cx + dx * (offset + length)) * mm_px),
                        round(cy * mm_px),
                    ),
                ],
                fill=mark_color,
                width=width,
            )
        if dy:
            draw.line(
                [
                    (round(cx * mm_px), round((cy + dy * offset) * mm_px)),
                    (
                        round(cx * mm_px),
                        round((cy + dy * (offset + length)) * mm_px),
                    ),
                ],
                fill=mark_color,
                width=width,
            )

    for x, y in positions:
        mark(x, y, -1, -1)
        mark(x + TRIM_W, y, 1, -1)
        mark(x, y + TRIM_H, -1, 1)
        mark(x + TRIM_W, y + TRIM_H, 1, 1)

    footer_font = ImageFont.truetype(str(FONT_REG), round(2.3 * mm_px))
    draw.text(
        (page.width / 2, (297 - 4) * mm_px),
        "Fuelix · vizitky 55 × 85 mm · 9 ks",
        font=footer_font,
        fill=(150, 150, 150),
        anchor="ms",
    )

    pdf = OUT / "fuelix-cards-a4-sheet.pdf"
    png = OUT / "fuelix-cards-a4-sheet.png"
    preview = OUT / "fuelix-cards-a4-preview.png"
    page.save(png, dpi=(DPI, DPI))
    page.save(pdf, "PDF", resolution=DPI)
    page.resize((page.width // 2, page.height // 2), Image.LANCZOS).save(preview)
    for path in (pdf, png, preview):
        print("written:", path)


if __name__ == "__main__":
    main()
