"""Dibuja el icono de la app (requiere Pillow): python scripts/make_icon.py"""
from pathlib import Path

from PIL import Image, ImageDraw

SIZE, SCALE = 1024, 2
S = SIZE * SCALE
OUT = Path(__file__).parent.parent / "JoiPlayiOS/Resources/Assets.xcassets/AppIcon.appiconset/icon.png"


def box(x0, y0, x1, y1):
    return [v * SCALE for v in (x0, y0, x1, y1)]


top, bottom = (88, 62, 214), (226, 74, 128)
column = Image.new("RGB", (1, S))
for y in range(S):
    t = y / (S - 1)
    column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
icon = column.resize((S, S))
draw = ImageDraw.Draw(icon)

white, ink = (255, 255, 255), (62, 44, 140)
# Mando: dos empuñaduras unidas por el cuerpo.
draw.ellipse(box(112, 372, 452, 752), fill=white)
draw.ellipse(box(572, 372, 912, 752), fill=white)
draw.rounded_rectangle(box(212, 322, 812, 642), radius=150 * SCALE, fill=white)
# Cruceta.
draw.rounded_rectangle(box(270, 414, 322, 554), radius=14 * SCALE, fill=ink)
draw.rounded_rectangle(box(226, 458, 366, 510), radius=14 * SCALE, fill=ink)
# Botones.
for cx, cy, color in ((728, 434, bottom), (728, 534, ink), (678, 484, ink), (778, 484, bottom)):
    draw.ellipse(box(cx - 26, cy - 26, cx + 26, cy + 26), fill=color)
# Símbolo de reproducir, en el centro.
draw.polygon([v * SCALE for v in (458, 396, 458, 572, 600, 484)], fill=bottom)

OUT.parent.mkdir(parents=True, exist_ok=True)
icon.resize((SIZE, SIZE), Image.LANCZOS).save(OUT, optimize=True)
