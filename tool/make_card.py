"""Generates a printable Fuelix business card (85 x 55 mm) with a QR code."""

import io
from pathlib import Path

import segno
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "print"
OUT.mkdir(exist_ok=True)

DPI = 300
SS = 2  # supersampling factor
PX = DPI / 25.4 * SS  # pixels per millimetre on the working canvas

TRIM_W, TRIM_H = 85.0, 55.0
BLEED = 3.0

W = round((TRIM_W + 2 * BLEED) * PX)
H = round((TRIM_H + 2 * BLEED) * PX)
OFF = BLEED * PX

BG_TOP = (5, 16, 12)
BG_BOTTOM = (8, 34, 25)
GREEN = (31, 211, 148)
GREEN_DARK = (14, 159, 110)
WHITE = (255, 255, 255)
MUTED = (150, 182, 168)
QR_DARK = (7, 35, 26)

FONT_DIR = Path(r"C:\Windows\Fonts")
FONT_REG = FONT_DIR / "segoeui.ttf"
FONT_SEMI = FONT_DIR / "seguisb.ttf"
FONT_BOLD = FONT_DIR / "segoeuib.ttf"


def mm(value: float) -> int:
    return round(value * PX)


def font(path: Path, size_mm: float) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(path), mm(size_mm))


def fit_font(path: Path, size_mm: float) -> ImageFont.FreeTypeFont:
    if path.exists():
        return ImageFont.truetype(str(path), mm(size_mm))
    return ImageFont.truetype(str(FONT_BOLD), mm(size_mm))


def text(image, xy, value, fnt, fill, anchor="la"):
    draw = ImageDraw.Draw(image)
    draw.text((mm(xy[0]), mm(xy[1])), value, font=fnt, fill=fill, anchor=anchor)


def rounded(size, radius_mm, fill):
    image = Image.new("RGBA", (round(size[0]), round(size[1])), (0, 0, 0, 0))
    d = ImageDraw.Draw(image)
    d.rounded_rectangle(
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

    # Soft green glow bottom-right.
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    cx, cy = mm(76), mm(62)
    radius = mm(46)
    steps = 40
    for i in range(steps, 0, -1):
        r = radius * i / steps
        alpha = int(26 * (1 - i / steps) ** 1.6)
        gd.ellipse(
            [cx - r, cy - r, cx + r, cy + r],
            fill=(31, 211, 148, alpha),
        )
    glow = glow.filter(ImageFilter.GaussianBlur(mm(6)))
    image = Image.alpha_composite(image.convert("RGBA"), glow)
    return image


def draw_pump(image: Image.Image, box, scale: float = 1.0, color=WHITE):
    """White fuel pump mark: body, display, hose and base."""
    draw = ImageDraw.Draw(image)
    cx = (box[0] + box[2]) / 2
    cy = (box[1] + box[3]) / 2
    unit = min(box[2] - box[0], box[3] - box[1]) * scale

    body_w = unit * 0.40
    body_h = unit * 0.56
    left = cx - body_w * 0.62
    top = cy - body_h * 0.50
    right = left + body_w
    bottom = top + body_h
    radius = unit * 0.075
    stroke = max(2, round(unit * 0.065))

    # Hose and nozzle.
    nozzle_x = right + unit * 0.17
    draw.line(
        [
            (right, top + unit * 0.08),
            (nozzle_x, top + unit * 0.12),
            (nozzle_x, bottom - unit * 0.18),
            (right + unit * 0.02, bottom - unit * 0.10),
        ],
        fill=color,
        width=stroke,
        joint="curve",
    )
    draw.rounded_rectangle(
        [nozzle_x - unit * 0.055, top + unit * 0.01,
         nozzle_x + unit * 0.055, top + unit * 0.12],
        radius=unit * 0.03,
        fill=color,
    )

    # Body.
    draw.rounded_rectangle(
        [left, top, right, bottom], radius=radius, fill=color
    )

    # Display window.
    draw.rounded_rectangle(
        [
            left + unit * 0.10,
            top + unit * 0.13,
            right - unit * 0.10,
            top + unit * 0.30,
        ],
        radius=unit * 0.025,
        fill=(11, 90, 66),
    )

    # Base plate.
    draw.rounded_rectangle(
        [
            left - unit * 0.03,
            bottom + unit * 0.01,
            right + unit * 0.03,
            bottom + unit * 0.055,
        ],
        radius=unit * 0.02,
        fill=color,
    )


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
    image = image.resize((size, size), Image.NEAREST)
    return image


def main() -> None:
    card = background()

    # Logo tile.
    tile_size = mm(12.5)
    tile = rounded((tile_size, tile_size), 3.2, GREEN + (255,))
    tx, ty = mm(7), mm(7.5)
    card.alpha_composite(tile, (tx, ty))
    draw_pump(card, (tx, ty, tx + tile_size, ty + tile_size), scale=0.58)

    # Wordmark and tagline.
    text(card, (22.5, 7.0), "Fuelix", fit_font(FONT_BOLD, 7.6), WHITE)
    text(
        card,
        (22.7, 16.6),
        "Palivo, servis a pripomienky",
        font(FONT_REG, 2.55),
        MUTED,
    )

    # Divider.
    d = ImageDraw.Draw(card)
    d.rounded_rectangle(
        [mm(7), mm(25.5), mm(20), mm(26.1)],
        radius=mm(0.3),
        fill=GREEN,
    )

    # Feature line.
    text(
        card,
        (7, 30.2),
        "Tankovanie · Servis · Štatistiky",
        font(FONT_REG, 2.5),
        (206, 231, 220),
    )
    text(
        card,
        (7, 35.2),
        "Záloha · Pripomienky · Offline",
        font(FONT_REG, 2.5),
        (206, 231, 220),
    )

    # URL.
    text(
        card,
        (7, 45.5),
        "zdenoiva.github.io/fuelix",
        fit_font(FONT_SEMI, 2.55),
        GREEN,
    )
    text(
        card,
        (7, 50.4),
        "Android · zadarmo",
        font(FONT_REG, 2.2),
        MUTED,
    )

    # QR tile.
    qr_tile_mm = 27.0
    qr_tile = rounded((mm(qr_tile_mm), mm(qr_tile_mm)), 3.6, WHITE + (255,))
    qx, qy = mm(56.5), mm(7.5)
    card.alpha_composite(qr_tile, (qx, qy))

    qr_target = mm(20.5)
    qr = qr_image("https://zdenoiva.github.io/fuelix/", qr_target)
    qr_x = qx + (qr_tile.width - qr.width) // 2
    qr_y = qy + (qr_tile.height - qr.height) // 2
    card.alpha_composite(qr, (qr_x, qr_y))

    # Caption under the QR.
    text(
        card,
        (56.5 + qr_tile_mm / 2, 36.4),
        "Naskenuj a nainštaluj",
        fit_font(FONT_SEMI, 2.35),
        (206, 231, 220),
        anchor="ma",
    )

    # Trim to final size.
    trimmed = card.crop(
        (round(OFF), round(OFF), round(OFF + TRIM_W * PX), round(OFF + TRIM_H * PX))
    )

    bleed_png = OUT / "fuelix-card-85x55-bleed.png"
    bleed_pdf = OUT / "fuelix-card-85x55-bleed.pdf"
    trim_png = OUT / "fuelix-card-85x55.png"
    trim_pdf = OUT / "fuelix-card-85x55.pdf"

    card = card.resize((W // SS, H // SS), Image.LANCZOS)
    card.convert("RGB").save(bleed_png, dpi=(DPI, DPI))
    card.convert("RGB").save(bleed_pdf, "PDF", resolution=DPI)

    trimmed = trimmed.resize(
        (round(TRIM_W * PX / SS), round(TRIM_H * PX / SS)), Image.LANCZOS
    )
    trimmed.convert("RGB").save(trim_png, dpi=(DPI, DPI))
    trimmed.convert("RGB").save(trim_pdf, "PDF", resolution=DPI)

    print("written:", bleed_png)
    print("written:", bleed_pdf)
    print("written:", trim_png)
    print("written:", trim_pdf)


if __name__ == "__main__":
    main()
