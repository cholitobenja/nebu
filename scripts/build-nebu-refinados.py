#!/usr/bin/env python3
"""Integra las animaciones refinadas entregadas por el usuario (pensando, listo y música).

Fuentes (por defecto en sources/refinados/):
  - nebu_refinado_pensando.gif : hoja animada 1152×620, 7 celdas (4 arriba + 3 abajo),
        cada celda 288×288 de arte (rejilla fina de 4 px) + 22 px de etiqueta.
        Orden: default, minimal, low, medium / high, xhigh, max.
  - nebu_refinado_listo.gif    : igual, para el estado "listo".
  - nebu_musica_simple.gif     : GIF 416×416 (32×32 bloques de 13 px) de Nebu escuchando música.

Salida en nebu/ (396×396, fondo transparente real, mismas duraciones que el original):
  - nebu_pensando_<effort>.gif (7)  · se conserva el detalle fino 72×72 reescalado 288→396
  - nebu_listo_<effort>.gif    (7)
  - nebu_baila.gif             · animación de escuchar música (reemplaza al baile anterior);
                                 la rejilla 32×32 se centra en la celda canónica 36×36
                                 (desplazamiento +3,+3) para alinear cuerpo y sombra.
"""
import argparse
import importlib.util
import pathlib
import sys

import numpy as np
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
NEBU = ROOT / "nebu"
DEFAULT_SRC = ROOT / "sources" / "refinados"

SPEC = importlib.util.spec_from_file_location("nebu_gen", ROOT / "scripts" / "extract-nebu-animations.py")
GEN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GEN)

EFFORTS = ["default", "minimal", "low", "medium", "high", "xhigh", "max"]
OUT = 396
BG = (248, 250, 252)           # fondo claro de las hojas originales
SHEET_CELL_W = 288             # 72 px lógicos × 4 px
SHEET_CELL_H = 310             # 288 de arte + 22 de etiqueta
SHEET_COLS = 4
MUSIC_BLOCK = 13               # 32 × 13 = 416
MUSIC_GRID = 32
MUSIC_DX = 3                   # centra el cuerpo (32→36) en la celda canónica
MUSIC_DY = 3                   # alinea la sombra con la fila de suelo (32)


def load_frames(path):
    im = Image.open(path)
    out = []
    for i in range(im.n_frames):
        im.seek(i)
        out.append((np.array(im.convert("RGB")), int(im.info.get("duration", 0))))
    return out


def write_pixel_gif(path, frames, durations):
    """GIF89a 396×396 a resolución completa (para arte fino 72×72 reescalado), transparente real."""
    colors = []
    seen = set()
    for f in frames:
        rgb = f[:, :, :3]
        opaque = f[:, :, 3] > 0
        if opaque.any():
            for c in np.unique(rgb[opaque].reshape(-1, 3), axis=0):
                t = (int(c[0]), int(c[1]), int(c[2]))
                if t not in seen:
                    seen.add(t)
                    colors.append(t)
    if len(colors) > 255:
        raise RuntimeError(f"{path}: demasiados colores ({len(colors)}) para GIF")
    cmap = {c: i + 1 for i, c in enumerate(colors)}
    gct = bytearray(768)
    for i, (r, g, b) in enumerate(colors):
        gct[(i + 1) * 3:(i + 1) * 3 + 3] = bytes([r, g, b])

    out = bytearray()
    out += b"GIF89a"
    out += OUT.to_bytes(2, "little") + OUT.to_bytes(2, "little")
    out += bytes([0xF7, 0, 0]) + gct
    out += b"\x21\xff\x0bNETSCAPE2.0\x03\x01\x00\x00\x00"
    for f, dur in zip(frames, durations):
        delay = max(2, int(round(dur / 10.0)))
        out += b"\x21\xf9\x04\x09" + delay.to_bytes(2, "little") + b"\x00\x00"
        out += b"\x2c" + (0).to_bytes(2, "little") + (0).to_bytes(2, "little")
        out += OUT.to_bytes(2, "little") + OUT.to_bytes(2, "little") + b"\x00"
        idx = np.zeros((OUT, OUT), dtype=np.uint8)
        rgb = f[:, :, :3]
        a = f[:, :, 3] > 0
        for c, ci in cmap.items():
            m = a & (rgb[:, :, 0] == c[0]) & (rgb[:, :, 1] == c[1]) & (rgb[:, :, 2] == c[2])
            idx[m] = ci
        out += GEN._lzw_encode(idx.tobytes(), 8)
    out += b"\x3b"
    path.write_bytes(out)


def verify_pixel_gif(path, frames, durations):
    im = Image.open(path)
    assert im.size == (OUT, OUT), (path, im.size)
    assert im.n_frames == len(frames), (path, im.n_frames, len(frames))
    total = 0
    for i, (exp, dur) in enumerate(zip(frames, durations)):
        im.seek(i)
        total += int(im.info.get("duration", 0))
        got = np.array(im.convert("RGBA"))
        ea = exp[:, :, 3] > 0
        ga = got[:, :, 3] > 0
        assert np.array_equal(ea, ga), f"{path} f{i}: alfa distinto"
        assert np.array_equal(exp[:, :, :3][ea], got[:, :, :3][ga]), f"{path} f{i}: color distinto"
    assert abs(total - sum(durations)) <= 24, (path, total, sum(durations))


def build_refinado(src, which, verbose=True):
    """which: 'pensando' o 'listo'."""
    path = src / (f"nebu_refinado_{which}.gif")
    frames = load_frames(path)
    n = len(frames)
    # Rejilla 4 columnas × 2 filas; las 7 primeras celdas son los 7 esfuerzos.
    per_eff = {e: [] for e in EFFORTS}
    durs = None
    for arr, dur in frames:
        assert arr.shape == (620, 1152, 3), arr.shape
        if durs is None:
            durs = dur
        for idx, eff in enumerate(EFFORTS):
            r, c = divmod(idx, SHEET_COLS)
            cell = arr[r * SHEET_CELL_H:r * SHEET_CELL_H + SHEET_CELL_W, c * SHEET_CELL_W:(c + 1) * SHEET_CELL_W]
            rgba = np.zeros((SHEET_CELL_W, SHEET_CELL_W, 4), dtype=np.uint8)
            rgba[:, :, :3] = cell
            rgba[:, :, 3] = np.where(np.all(cell == np.array(BG, dtype=np.uint8), axis=2), 0, 255)
            big = Image.fromarray(rgba, "RGBA").resize((OUT, OUT), Image.NEAREST)
            per_eff[eff].append(np.array(big))
    for eff in EFFORTS:
        out = NEBU / f"nebu_{which}_{eff}.gif"
        write_pixel_gif(out, per_eff[eff], [durs] * n)
        verify_pixel_gif(out, per_eff[eff], [durs] * n)
        if verbose:
            print(f"✓ {out.name:<28} {n}f · {n * durs / 1000:.2f}s · 396×396 · refinado {which} ({eff})")
    return n, durs


def build_musica(src, verbose=True):
    path = src / "nebu_musica_simple.gif"
    frames = load_frames(path)
    out_frames = []
    durs = []
    for arr, dur in frames:
        assert arr.shape == (416, 416, 3), arr.shape
        grid = [[None] * 36 for _ in range(36)]
        for by in range(MUSIC_GRID):
            for bx in range(MUSIC_GRID):
                p = tuple(int(v) for v in arr[by * MUSIC_BLOCK + MUSIC_BLOCK // 2, bx * MUSIC_BLOCK + MUSIC_BLOCK // 2])
                if p == BG:
                    continue
                nx, ny = bx + MUSIC_DX, by + MUSIC_DY
                assert 0 <= nx < 36 and 0 <= ny < 36, (nx, ny)
                grid[ny][nx] = p
        out_frames.append(grid)
        durs.append(dur)
    out = NEBU / "nebu_baila.gif"
    GEN.write_gif(str(out), out_frames, durs)
    GEN.verify_gif(str(out), out_frames, durs)
    if verbose:
        print(f"✓ {out.name:<28} {len(out_frames)}f · {sum(durs) / 1000:.2f}s · 396×396 · escuchando música")
    return len(out_frames), sum(durs)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=str(DEFAULT_SRC))
    args = ap.parse_args()
    src = pathlib.Path(args.src)
    for name in ["nebu_refinado_pensando.gif", "nebu_refinado_listo.gif", "nebu_musica_simple.gif"]:
        p = src / name
        if not p.exists():
            print(f"Falta la fuente: {p}")
            return 1
    print("Integrando animaciones refinadas de Nebu en", NEBU)
    build_refinado(src, "pensando")
    build_refinado(src, "listo")
    build_musica(src)
    print("\nListo: 7 pensando + 7 listo + 1 música (escuchando) actualizados.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
