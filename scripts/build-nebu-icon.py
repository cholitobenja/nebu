#!/usr/bin/env python3
"""Genera el icono de Nebu.app: alien gris default sobre fondo negro.

Salidas:
  nebu/nebu_icon.png        icono maestro 1024x1024 con esquinas transparentes
  assets/AppIcon.icns       icono compilado para Nebu.app
"""
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "nebu" / "nebu_esfuerzo_default.gif"
OUT_PNG = ROOT / "nebu" / "nebu_icon.png"
ICNS = ROOT / "assets" / "AppIcon.icns"


def build_master():
    gif = Image.open(SRC)
    gif.seek(0)
    frame = gif.convert("RGBA")
    bbox = frame.getbbox()
    alien = frame.crop(bbox)

    # Escala entera con vecino más cercano para conservar el pixel-art nítido.
    scale = 5
    alien = alien.resize((alien.width * scale, alien.height * scale), Image.NEAREST)

    size = 1024
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # Cuerpo redondeado negro tipo icono de macOS (esquina transparente + margen).
    inset = 64
    radius = 208
    body = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(body)
    d.rounded_rectangle((inset, inset, size - inset, size - inset), radius=radius, fill=(0, 0, 0, 255))

    # Brillo casi imperceptible en el negro para que no se pegue al Dock oscuro.
    grad = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for r in range(600, 0, -8):
        alpha = int(16 * (1 - r / 600))
        gd.ellipse((512 - r, 390 - r, 512 + r, 390 + r), fill=(255, 255, 255, alpha))
    body.alpha_composite(grad)

    # Filo interior muy sutil.
    d = ImageDraw.Draw(body)
    d.rounded_rectangle((inset + 3, inset + 3, size - inset - 3, size - inset - 3), radius=radius - 3, outline=(42, 42, 54, 255), width=3)

    canvas.alpha_composite(body)
    ax = (size - alien.width) // 2
    ay = (size - alien.height) // 2 - 2
    canvas.alpha_composite(alien, (ax, ay))

    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUT_PNG)
    return canvas


def build_icns(master):
    ICNS.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        specs = [
            ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
        ]
        for name, px in specs:
            if px >= 512:
                img = master.resize((px, px), Image.LANCZOS)
            else:
                # Para tamaños chicos, reducir desde 1024 con LANCZOS conserva mejor el redondeo.
                img = master.resize((px, px), Image.LANCZOS)
            img.save(iconset / name)
        tmp_icns = Path(tmp) / "AppIcon.icns"
        subprocess.run(["/usr/bin/iconutil", "-c", "icns", str(iconset), "-o", str(tmp_icns)], check=True)
        if tmp_icns.exists():
            ICNS.unlink(missing_ok=True)
            shutil.copyfile(tmp_icns, ICNS)


if __name__ == "__main__":
    master = build_master()
    build_icns(master)
    print(f"Icono maestro: {OUT_PNG}")
    print(f"ICNS: {ICNS}")
