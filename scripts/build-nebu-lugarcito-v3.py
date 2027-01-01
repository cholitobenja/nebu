#!/usr/bin/env python3
"""Genera las animaciones nuevas de Nebu para su lugarcito (v3, pixel-art fino).

Fuentes:
  · scripts/lugarcito-v3-src/{comiendo,jugar,durmiendo,vibecoding,tele}.gif
    GIFs hechos por el usuario (480×432, fondo plano #F8FAFC). Se recorta el fondo,
    se escalan 2/3 con vecino más cercano (bloques de 12 px -> 8 px y de 6 px -> 4 px,
    sin resampling ni píxeles borrosos) y se centran con el mismo ancla de asiento:
    centro del cuerpo en x=198 y línea de patas en y=296 de la celda 396×396.
  · nebu_lugarcito_descanso.gif: dibujado aquí en la misma rejilla de 12 px y con el
    mismo ancla que los anteriores (boca/cejas/patitas del Nebu nuevo).

Salida en ~/skydive/nebu/ (396×396, transparencia real, bucle infinito):
  nebu_lugarcito_comiendo.gif    (comiendo)      ← snack (antes nebu_hambre)
  nebu_lugarcito_jugar.gif       (jugando)       ← jugar
  nebu_lugarcito_dormir.gif      (durmiendo)     ← dormir
  nebu_lugarcito_vibecoding.gif  (programando)   ← vibecoding
  nebu_lugarcito_tele.gif        (viendo tele)   ← tele
  nebu_lugarcito_descanso.gif    (descansar)     ← nuevo, mismo estilo
"""
import pathlib
import sys
import numpy as np
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "scripts" / "lugarcito-v3-src"
NEBU = ROOT / "nebu"

OUT = 396
SCALE = 2.0 / 3.0          # 12 px -> 8 px, 6 px -> 4 px (bloques exactos)
ANCHOR = (198, 296)        # (x, y) en la celda 396×396: centro del cuerpo y base de patas
BG = np.array([248, 250, 252], dtype=np.uint8)

# (archivo fuente, salida, centro del cuerpo en x, línea de patas en y) en px de la fuente 480×432
SOURCES = [
    ("comiendo.gif",   "nebu_lugarcito_comiendo.gif",   240, 396),
    ("jugar.gif",      "nebu_lugarcito_jugar.gif",      228, 354),
    ("durmiendo.gif",  "nebu_lugarcito_dormir.gif",     252, 330),
    ("vibecoding.gif", "nebu_lugarcito_vibecoding.gif", 240, 366),
    ("tele.gif",       "nebu_lugarcito_tele.gif",       252, 318),
]


# ------------------------------------------------------------------ utilidades

def rgba_from_rgb_bg(rgb, bg=BG):
    """Convierte RGB con fondo plano exacto a RGBA transparente (sin halos: paleta plana)."""
    a = np.asarray(rgb, dtype=np.uint8)
    fg = np.any(a != bg, axis=2)
    out = np.zeros((a.shape[0], a.shape[1], 4), dtype=np.uint8)
    out[..., :3] = a
    out[..., 3] = np.where(fg, 255, 0)
    return Image.fromarray(out, "RGBA")


def to_canvas(img, cx, by):
    """Escala 2/3 con vecino más cercano y coloca el ancla (cx, by) en ANCHOR."""
    w = round(img.width * SCALE)
    h = round(img.height * SCALE)
    small = img.resize((w, h), Image.NEAREST)
    ox = round(ANCHOR[0] - cx * SCALE)
    oy = round(ANCHOR[1] - by * SCALE)
    canvas = Image.new("RGBA", (OUT, OUT), (0, 0, 0, 0))
    canvas.alpha_composite(small, (ox, oy))
    return canvas


def load_gif_rgba(path, bg=BG):
    im = Image.open(path)
    frames, durs = [], []
    for i in range(im.n_frames):
        im.seek(i)
        arr = np.array(im.convert("RGB"), dtype=np.uint8)
        frames.append(rgba_from_rgb_bg(arr, bg))
        durs.append(int(im.info.get("duration", 100)))
    return frames, durs


def write_gif(path, frames, durations):
    """GIF animado con paleta global, índice 0 transparente, disposal 2 y bucle infinito."""
    assert len(frames) == len(durations)
    colors, seen = [], set()
    for f in frames:
        arr = np.array(f.convert("RGBA"))
        op = arr[arr[..., 3] > 0][:, :3]
        for c in np.unique(op, axis=0):
            c = (int(c[0]), int(c[1]), int(c[2]))
            if c not in seen:
                seen.add(c)
                colors.append(c)
    if len(colors) > 255:
        raise RuntimeError(f"{path.name}: demasiados colores ({len(colors)})")
    lut = {c: i + 1 for i, c in enumerate(colors)}
    pal = bytearray(768)
    for c, i in lut.items():
        pal[i * 3:i * 3 + 3] = bytes(c)
    pframes = []
    for f in frames:
        arr = np.array(f.convert("RGBA"))
        idx = np.zeros((arr.shape[0], arr.shape[1]), dtype=np.uint8)
        for y in range(arr.shape[0]):
            row = arr[y]
            for x in range(row.shape[0]):
                if row[x, 3] > 0:
                    idx[y, x] = lut[(int(row[x, 0]), int(row[x, 1]), int(row[x, 2]))]
        p = Image.fromarray(idx, "P")
        p.putpalette(bytes(pal))
        pframes.append(p)
    pframes[0].save(
        path, format="GIF", save_all=True, append_images=pframes[1:],
        duration=durations, loop=0, disposal=2, transparency=0, optimize=False,
    )


# ------------------------------------------------------------------ descansar (dibujado a mano en rejilla 40×36, celda 12 px)

# Paleta del Nebu nuevo (Tailwind, la misma de los GIFs del usuario)
COL = {
    "G": (107, 114, 128),   # gris cuerpo
    "d": (75, 85, 99),      # gris sombra / collar
    "K": (17, 24, 39),      # tinta
    "W": (255, 255, 255),   # blanco
    "s": (229, 231, 235),   # gris claro (ojos cerrados / brillo)
    "p": (249, 168, 212),   # cachetes
    "P": (244, 114, 182),   # rosa fuerte (boca / gorro)
    "y": (250, 204, 21),    # amarillo (chispa / bombilla / gorro)
    "Y": (254, 240, 138),   # amarillo claro
    "D": (31, 41, 55),      # gris muy oscuro (audífonos, base bombilla)
    "l": (156, 163, 175),   # gris medio (manos, bombilla apagada)
    "L": (209, 213, 219),   # gris claro
    "o": (249, 115, 22),    # naranja (taza)
    "a": (245, 158, 11),    # ámbar
    "r": (239, 68, 68),     # rojo (audífonos, botón)
    "R": (244, 63, 94),     # rosa rojizo (corazón)
    "c": (56, 189, 248),    # celeste
    "b": (59, 130, 246),    # azul
    "v": (168, 85, 247),    # morado
    "g": (34, 197, 94),     # verde
    "w": (255, 247, 237),   # crema (borde de la taza)
}

# Nebu sentado de frente (12×11 celdas), igual al de los GIFs nuevos.
# Fila 4-6: ojos/cachetes; fila 7: collar; 8-10: patitas.
BODY_TOP = [
    ".G........G.",   # 0 orejas
    "..G......G..",   # 1
    "..GGGGGGGG..",   # 2 cabeza
    "..GGGGGGGG..",   # 3
    ".GWKsGGWKsG.",   # 4 ojos abiertos (mirando al centro-derecha)
    "GGKKsGGKKsGG",   # 5
    "ppGGKGGKGGpp",   # 6 cachetes
    "dddddKKddddd",   # 7 collar
]
LEGS = [
    "..GG.GG.GG..",   # 8
    "..GG.GG.GG..",   # 9
    ".GG..GG..GG.",   # 10 patitas
]

FACE_OPEN = [
    ".GWKsGGWKsG.",
    "GGKKsGGKKsGG",
    "ppGGKGGKGGpp",
]
FACE_LEFT = [
    ".GKWsGGKWsG.",   # pupilas una celda a la izquierda (mira la ventana)
    "GGKKsGGKKsGG",
    "ppGGKGGKGGpp",
]
FACE_CLOSED = [
    ".GsssGGsssG.",   # ojitos cerrados/felices (como en la tele con música)
    "GGKKKGGKKKGG",
    "ppGGGKKGGGpp",
]
FACE_SIGH = [
    ".GsssGGsssG.",   # ojitos cerrados y boquita rosa de suspiro
    "GGKKKGGKKKGG",
    "ppGGGPPGGGpp",
]

COLS, ROWS, CELL = 40, 36, 12
PX0, PY0 = 14, 22          # esquina de Nebu en la rejilla (x=168, y=264 px; base y=396 como comiendo)


def new_art():
    return np.zeros((ROWS, COLS, 3), dtype=np.uint8), np.zeros((ROWS, COLS), dtype=bool)


def put_cell(art, mask, r, c, ch):
    if ch == "." or not (0 <= r < ROWS and 0 <= c < COLS):
        return
    art[r, c] = COL[ch]
    mask[r, c] = True


def put_map(art, mask, r0, c0, lines):
    for i, line in enumerate(lines):
        for j, ch in enumerate(line):
            put_cell(art, mask, r0 + i, c0 + j, ch)


def draw_nebu(art, mask, face, slouch=False, ear=None, dx=0, py=PY0, px=PX0):
    """Dibuja a Nebu en la rejilla. slouch: espira (cabeza/torso bajan 1 celda, patas se acortan).
    ear: None, 'L' o 'R' (oreja que se mueve 1 celda hacia afuera). dx: celdas a la derecha."""
    rows = list(BODY_TOP)
    rows[4:7] = face
    if ear == "L":
        rows[0] = "G..........G"
    elif ear == "R":
        rows[0] = ".G.........."
    px += dx
    # cabeza/torso
    top = py + (1 if slouch else 0)
    for i, line in enumerate(rows):
        for j, ch in enumerate(line):
            put_cell(art, mask, top + i, px + j, ch)
    # patas (siempre con la base en py+10; al aflojarse queda una fila menos de pierna)
    leg_rows = [(py + 9, LEGS[1]), (py + 10, LEGS[2])] if slouch else [
        (py + 8, LEGS[0]), (py + 9, LEGS[1]), (py + 10, LEGS[2])]
    for r, line in leg_rows:
        for j, ch in enumerate(line):
            put_cell(art, mask, r, px + j, ch)


def render_art(art, mask):
    """Rejilla 40×36 -> imagen 480×432 RGBA."""
    arr = np.zeros((ROWS * CELL, COLS * CELL, 4), dtype=np.uint8)
    for r in range(ROWS):
        for c in range(COLS):
            if mask[r, c]:
                arr[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL, :3] = art[r, c]
                arr[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL, 3] = 255
    img = Image.fromarray(arr, "RGBA")
    return img


def stamp_sub(img, px, py, pattern, cmap):
    """Pinta un mapa de subceldas de 6 px (0.5 celda) sobre la imagen 480×432 RGBA."""
    arr = np.array(img)
    for dy, line in enumerate(pattern):
        for dx, ch in enumerate(line):
            if ch in cmap and cmap[ch] is not None:
                x0 = (px + dx) * 6
                y0 = (py + dy) * 6
                if 0 <= x0 <= 474 and 0 <= y0 <= 426:
                    arr[y0:y0 + 6, x0:x0 + 6, :3] = cmap[ch]
                    arr[y0:y0 + 6, x0:x0 + 6, 3] = 255
    return Image.fromarray(arr, "RGBA")


PUFF_COL = {
    "W": (255, 255, 255),
    "s": (229, 231, 235),
    "S": (209, 213, 219),
}


def draw_puff(img, stage):
    """Nube del suspiro: sale de la boca y sube en diagonal hacia la derecha.
    Formas en subceldas de 6 px (el mismo bloque fino de los códigos de la laptop)."""
    # (x, y, patrón) en subceldas de 6 px; x=40 es el centro de la boca y y=56 su altura
    small = [".W.", "WWs"]
    medium = [".WW.", "WWWs", ".ss."]
    big = [".WWW..", "WWWWW.", "WWWWWs", ".ssss."]
    tiny = ["Ws"]
    seq = [
        (43, 55, tiny),   # 0  sale
        (44, 53, small),  # 1
        (45, 51, medium), # 2
        (46, 49, medium), # 3
        (47, 47, big),    # 4
        (48, 45, big),    # 5
        (49, 43, big),    # 6
        (50, 41, medium), # 7
        (51, 39, medium), # 8
        (52, 37, small),  # 9
        (53, 35, tiny),   # 10
        (53, 34, tiny),   # 11
    ]
    if not (0 <= stage < len(seq)):
        return img
    x, y, pat = seq[stage]
    return stamp_sub(img, x, y, pat, PUFF_COL)


SPARK_C = {"y": COL["y"], "Y": COL["Y"], "W": (255, 255, 255)}
SPARK = {
    "tiny": ["W"],
    "cross": [".y.", "YWy", ".y."],
    "dim": [".y.", "yWy", ".y."],
    "v": [".y.", ".W.", ".y."],
}


def draw_sparkle(img, x, y, kind):
    return stamp_sub(img, x, y, SPARK[kind], SPARK_C)


def generate_descanso():
    """Descansar: sentado tranquilo, parpadea, se afloja y suspira con una chispa,
    respira, mira la ventana y vuelve. 32 cuadros × 150 ms = 4.8 s en bucle."""
    n = 32
    frames, durs = [], []
    for i in range(n):
        art, mask = new_art()
        slouch = 7 <= i <= 19
        if i in (0, 1, 2, 3, 27, 28):
            face, ear = FACE_OPEN, None
        elif i in (4, 5):
            face, ear = FACE_CLOSED, None            # parpadeo
        elif 6 <= i <= 9:
            face, ear = FACE_CLOSED, None
        elif 10 <= i <= 13:
            face, ear = FACE_SIGH if i in (10, 11) else FACE_CLOSED, None
        elif 14 <= i <= 16:
            face, ear = FACE_CLOSED, ("R" if i in (14, 15) else None)
        elif 17 <= i <= 19:
            face, ear = FACE_CLOSED, None
        elif 20 <= i <= 24:
            face, ear = FACE_LEFT, None
        elif i in (25, 26):
            face, ear = FACE_OPEN, None
        elif i in (29, 30):
            face, ear = FACE_CLOSED, None            # segundo parpadeo
        else:
            face, ear = FACE_OPEN, None
        if i == 2:
            ear = "R"
        if i == 3:
            ear = None
        if i == 27:
            ear = "L"
        if i == 28:
            ear = "L"
        draw_nebu(art, mask, face, slouch=slouch, ear=ear)
        img = render_art(art, mask)
        # suspiro: 12 etapas repartidas entre los cuadros 6..17
        if 6 <= i <= 17:
            img = draw_puff(img, i - 6)
        # chispitas: una a la derecha (cuadros 10-15) y otra a la izquierda (14-17)
        if i == 10:
            img = draw_sparkle(img, 59, 33, "tiny")
        elif i == 11:
            img = draw_sparkle(img, 58, 32, "cross")
        elif i == 12:
            img = draw_sparkle(img, 58, 32, "cross")
        elif i == 13:
            img = draw_sparkle(img, 58, 32, "v")
        elif i == 14:
            img = draw_sparkle(img, 58, 32, "tiny")
        if i == 14:
            img = draw_sparkle(img, 20, 31, "tiny")
        elif i == 15:
            img = draw_sparkle(img, 19, 30, "cross")
        elif i == 16:
            img = draw_sparkle(img, 19, 30, "v")
        elif i == 17:
            img = draw_sparkle(img, 19, 30, "tiny")
        frames.append(to_canvas(img, 240, 396))
        durs.append(150)
    return frames, durs



# ------------------------------------------------------------------ más animaciones de la pieza (mismo estilo v3)

def draw_steam(img, phase):
    """Vaporcito de la taza (subceldas de 6 px). La taza está en cols 26..28, fila 27."""
    shapes = {
        0: [".W", "W.", "s."],
        1: [".W", "Ws"],
    }
    # (x, y, forma) por fase; sube y se renueva en ciclo de 4
    schedule = {
        0: [(53, 52, 0)],
        1: [(53, 49, 0), (56, 52, 1)],
        2: [(54, 46, 0), (56, 49, 1)],
        3: [(55, 44, 1), (56, 46, 0)],
    }
    cm = {"W": (255, 255, 255), "s": (209, 213, 219)}
    for x, y, sh in schedule[phase % 4]:
        img = stamp_sub(img, x, y, shapes[sh], cm)
    return img


def generate_once():
    """Tomando once: Nebu con una taza caliente al lado derecho; vapor, parpadeos y un brillito."""
    frames, durs = [], []
    n = 12
    for i in range(n):
        face = FACE_CLOSED if i in (3, 4, 8, 9) else FACE_OPEN
        ear = "R" if i == 7 else None
        art, mask = new_art()
        draw_nebu(art, mask, face, ear=ear)
        # taza (3×3 celdas) con asa a la derecha; queda junto a su costado derecho
        put_map(art, mask, 27, 26, ["www", "ooa", "ooo"])
        put_cell(art, mask, 28, 29, "o")
        put_cell(art, mask, 29, 29, "o")
        img = render_art(art, mask)
        img = draw_steam(img, i)
        if i in (1, 2):
            img = draw_sparkle(img, 59, 48, "tiny")
        frames.append(to_canvas(img, 240, 396))
        durs.append(220)
    return frames, durs


def draw_headphones(art, mask, dx=0):
    px, py = PX0 + dx, PY0
    for c in range(2, 10):
        put_cell(art, mask, py, px + c, "D")
    for side, c in ((0, 0), (1, 11)):
        put_cell(art, mask, py + 4, px + c, "D")
        put_cell(art, mask, py + 5, px + c, "r")
        put_cell(art, mask, py + 6, px + c, "D")


NOTE_SHAPE = ["...xx", "...x.", "...x.", ".xxx.", ".xxx."]
NOTE_SHAPE_M = ["xx...", ".x...", ".x...", ".xxx.", ".xxx."]
NOTE_COL = {
    "v": {"x": (168, 85, 247)},
    "y": {"x": (250, 204, 21)},
    "c": {"x": (56, 189, 248)},
    "g": {"x": (34, 197, 94)},
    "r": {"x": (239, 68, 68)},
}


def draw_note(img, x, y, color, mirrored=False):
    return stamp_sub(img, x, y, NOTE_SHAPE_M if mirrored else NOTE_SHAPE, NOTE_COL[color])


def generate_baila():
    """Escuchando música: audífonos, bailecito suave y notas de colores subiendo a los lados."""
    # (inicio, duración, x0, y0, dx, dy, color, espejo) en subceldas de 6 px
    events = [
        (0, 7, 22, 44, 1.2, -3.5, "v", False),
        (2, 7, 58, 38, -1.2, -3.0, "y", True),
        (5, 6, 24, 38, 1.1, -3.0, "c", False),
        (7, 5, 60, 40, -1.1, -2.8, "v", True),
    ]
    dxs = [0, 1, 1, 0, -1, -1, 0, 1, 1, 0, -1, -1]
    frames, durs = [], []
    for i in range(12):
        dx = dxs[i]
        slouch = i % 2 == 1
        face = FACE_SIGH if i % 2 == 1 else FACE_CLOSED
        art, mask = new_art()
        draw_nebu(art, mask, face, slouch=slouch, dx=dx)
        draw_headphones(art, mask, dx=dx)
        img = render_art(art, mask)
        for (start, length, x0, y0, ddx, ddy, color, mir) in events:
            k = i - start
            if 0 <= k < length:
                x = round(x0 + ddx * k)
                y = round(y0 + ddy * k)
                img = draw_note(img, x, y, color, mirrored=mir)
        frames.append(to_canvas(img, 240, 396))
        durs.append(220)
    return frames, durs


def generate_fiesta():
    """Fiesta: gorrito de cumpleaños, rebote y confeti de colores cayendo."""
    colors = [(244, 114, 182), (250, 204, 21), (56, 189, 248), (34, 197, 94),
              (168, 85, 247), (249, 115, 22), (244, 63, 94), (255, 255, 255)]
    pieces = []
    for k in range(22):
        x = 8 + (k * 17) % 62
        y0 = (k * 23) % 56
        speed = 2 + (k % 3)
        color = colors[k % len(colors)]
        pieces.append((x, y0, speed, color))
    dxs = [0, 1, 0, -1]
    frames, durs = [], []
    for i in range(10):
        dx = dxs[i % 4]
        slouch = i % 2 == 1
        face = FACE_SIGH if i % 2 == 1 else FACE_CLOSED
        art, mask = new_art()
        draw_nebu(art, mask, face, slouch=slouch, dx=dx)
        # gorrito cónico entre las orejas
        put_map(art, mask, PY0 - 2, PX0 + dx + 5, ["WW"])
        put_map(art, mask, PY0 - 1, PX0 + dx + 5, ["PP"])
        put_map(art, mask, PY0, PX0 + dx + 4, ["yPcy"])
        put_map(art, mask, PY0 + 1, PX0 + dx + 3, ["PyPyPy"])
        img = render_art(art, mask)
        for (x, y0, speed, color) in pieces:
            y = (y0 + speed * i) % 58
            if 1 <= y <= 55:
                img = stamp_sub(img, x, y, ["xx", "xx"], {"x": color})
        frames.append(to_canvas(img, 240, 396))
        durs.append(160)
    return frames, durs


def draw_wave_arm(art, mask, level, tilt):
    """Brazo izquierdo levantado saludando (celdas a la izquierda de Nebu)."""
    if level <= 0:
        return
    # hombro en (fila 28, col 13); el brazo sube pegado al costado
    cells = [(28, 13, "G"), (27, 13, "G"), (26, 13, "G"), (25, 13, "G"), (24, 13, "G")]
    for k in range(min(level, len(cells))):
        put_cell(art, mask, *cells[k])
    if level >= 4:
        top_r = cells[min(level, len(cells)) - 1][0]
        put_cell(art, mask, top_r - 1, 13, "G")           # muñeca
        put_cell(art, mask, top_r - 1, 13 + tilt, "l")    # manito que se mueve


def generate_saludo():
    """Saludo (one-shot 0.96 s): levanta la manito, saluda, corazón y chispa."""
    n = 8
    frames, durs = [], []
    for i in range(n):
        face = FACE_OPEN if i in (0, 7) else FACE_CLOSED
        art, mask = new_art()
        draw_nebu(art, mask, face)
        if i == 1:
            draw_wave_arm(art, mask, 3, 0)
        elif i == 2:
            draw_wave_arm(art, mask, 5, -1)
        elif i == 3:
            draw_wave_arm(art, mask, 5, 1)
        elif i == 4:
            draw_wave_arm(art, mask, 5, -1)
        elif i == 5:
            draw_wave_arm(art, mask, 5, 1)
        elif i == 6:
            draw_wave_arm(art, mask, 3, 0)
        img = render_art(art, mask)
        # corazón (subceldas 5×4) y chispa
        if i in (2, 3, 4, 5):
            yy = 30 - i  # sube un poco
            heart = [".R.R.", "RRRRR", ".RRR.", "..R.."]
            img = stamp_sub(img, 15, yy, heart, {"R": (244, 63, 94)})
        if i == 3:
            img = draw_sparkle(img, 60, 34, "cross")
        elif i == 4:
            img = draw_sparkle(img, 60, 34, "v")
        elif i == 5:
            img = draw_sparkle(img, 60, 34, "tiny")
        frames.append(to_canvas(img, 240, 396))
        durs.append(120)
    return frames, durs


BULB_ON = [
    "..yyy..",
    ".yYYYy.",
    "yYWYWYy",
    "yYYYYYy",
    "yYWYWYy",
    ".yYYYy.",
    "..yyy..",
    "..ddd..",
    "..dDd..",
]
BULB_OFF = [
    "..sss..",
    ".sllls.",
    "slWlWls",
    "sllllls",
    "slWlWls",
    ".sllls.",
    "..sss..",
    "..ddd..",
    "..dDd..",
]
ARM_PATH = [(28, 26, "G"), (27, 26, "G"), (26, 27, "G"), (25, 27, "G"), (24, 28, "G"),
            (23, 28, "G"), (22, 29, "G"), (21, 29, "G"), (20, 30, "G"), (19, 30, "l")]


def draw_bulb(art, mask, on):
    put_map(art, mask, 10, 27, BULB_ON if on else BULB_OFF)


def draw_reach_arm(art, mask, frac):
    k = int(round(len(ARM_PATH) * max(0.0, min(1.0, frac))))
    for (r, c, ch) in ARM_PATH[:k]:
        put_cell(art, mask, r, c, ch)


def draw_rays(img, big):
    cm = {"y": (250, 204, 21), "Y": (254, 240, 138)}
    pts = [(60, 16), (61, 16), (50, 28), (50, 29), (71, 28), (71, 29),
           (54, 17), (55, 18), (67, 17), (66, 18)]
    if big:
        pts += [(60, 15), (61, 15), (49, 28), (49, 29), (72, 28), (72, 29),
                (53, 16), (56, 18), (68, 16), (65, 18)]
    for (x, y) in pts:
        img = stamp_sub(img, x, y, ["x"], cm if big else {"y": cm["Y"]})
    return img


def generate_luz(turn_on):
    """Prender / apagar la luz (one-shot 1.2 s): Nebu estira la manito y toca la bombilla.
    El cambio de la bombilla ocurre en el cuadro 4 (0.4-0.5 s), sincronizado con la luz real (0.5 s)."""
    n = 12
    frames, durs = [], []
    for i in range(n):
        on = turn_on
        frac = 0.0
        if i in (0, 1, 2, 3):
            frac = [0.25, 0.55, 0.85, 1.0][i]
        elif 4 <= i <= 6:
            frac = 1.0
        elif i in (7, 8, 9):
            frac = [0.8, 0.5, 0.25][i - 7]
        if i >= 4:
            on = turn_on
        else:
            on = not turn_on
        art, mask = new_art()
        draw_nebu(art, mask, FACE_OPEN if frac < 1 else FACE_CLOSED)
        if frac > 0:
            draw_reach_arm(art, mask, frac)
        draw_bulb(art, mask, on)
        img = render_art(art, mask)
        if on:
            if i in (4, 6):
                img = draw_rays(img, True)
            elif i in (5, 7):
                img = draw_rays(img, False)
            if turn_on and i == 4:
                img = draw_sparkle(img, 49, 12, "cross")
        frames.append(to_canvas(img, 240, 396))
        durs.append(100)
    return frames, durs


def extract_vibe_block():
    """Extrae la zona Nebu+MacBook (rejilla de arte) del cuadro 0 de vibecoding.gif (sin símbolos)."""
    im = Image.open(SRC / "vibecoding.gif")
    im.seek(0)
    a = np.array(im.convert("RGB"), dtype=np.uint8)
    block = {}
    bg = tuple(int(v) for v in BG)
    for r in range(13, 30):
        for c in range(7, 32):
            rgb = tuple(int(v) for v in a[r * 12 + 6, c * 12 + 6])
            if rgb != bg:
                block[(r, c)] = rgb
    return block


VIBE_BLOCK = extract_vibe_block()


def render_vibe_block(dy, clip_row=30):
    art, mask = new_art()
    for (r, c), rgb in VIBE_BLOCK.items():
        rr = r + dy
        if rr > clip_row or not (0 <= rr < ROWS):
            continue
        art[rr, c] = np.array(rgb, dtype=np.uint8)
        mask[rr, c] = True
    return render_art(art, mask)


def generate_compu(guardar):
    """Sacar / guardar el MacBook: el bloque Nebu+MacBook sube o baja desde el asiento.
    Empieza/termina alineado con la cabeza de Nebu sentado (desfase 9 celdas)."""
    if guardar:
        seq = [(0, 110), (1, 110), (2, 110), (3, 110), (4, 110), (5, 110), (6, 110), (7, 110), (9, 150)]
    else:
        seq = [(9, 110), (8, 110), (6, 110), (5, 110), (4, 110), (3, 110), (2, 110), (1, 120), (0, 140)]
    frames, durs = [], []
    for k, (dy, dur) in enumerate(seq):
        img = render_vibe_block(dy)
        if not guardar:
            if k == len(seq) - 2:
                img = draw_sparkle(img, 66, 44, "cross")
            elif k == len(seq) - 1:
                img = draw_sparkle(img, 66, 44, "v")
                img = draw_sparkle(img, 22, 56, "tiny")
        else:
            if k == 1:
                img = draw_sparkle(img, 66, 44, "tiny")
        frames.append(to_canvas(img, 240, 366))
        durs.append(dur)
    return frames, durs


def generate_agarrado():
    """Nebu agarrado en la mano (vista de arrastre, 122 pt): carita sorprendida, patitas colgando,
    gotita azul y signo «!». Se compone a escala 1:1 y se recorta a 396×396 (sin escala 2/3)."""
    n = 12
    frames, durs = [], []
    face_surp = [".GWKsGGWKsG.", "GGKKsGGKKsGG", "ppGGKPPKGGpp"]
    py = 13
    for i in range(n):
        art, mask = new_art()
        # torso y cabeza (sin patas fijas; patas colgantes abajo)
        rows = list(BODY_TOP[:8])
        rows[4:7] = face_surp
        for ri, line in enumerate(rows):
            for cj, ch in enumerate(line):
                put_cell(art, mask, py + ri, PX0 + cj, ch)
        # manitos levantadas a los costados
        put_cell(art, mask, py + 4, PX0 - 1, "G")
        put_cell(art, mask, py + 5, PX0 - 1, "l")
        put_cell(art, mask, py + 4, PX0 + 12, "G")
        put_cell(art, mask, py + 5, PX0 + 12, "l")
        # patitas colgando (3 grupos como el cuerpo base) que se balancean
        bases = [(2, -1), (5, 0), (8, 1)]
        for g, (bc, out) in enumerate(bases):
            ph = (i // 2 + g) % 3 - 1      # -1, 0, 1
            sway = ph if (i // 2 + g) % 2 == 0 else -ph
            col = PX0 + bc
            for rr in range(py + 8, py + 11):
                put_cell(art, mask, rr, col + sway, "G")
                put_cell(art, mask, rr, col + 1 + sway, "G")
            # piecito
            outcol = col + (sway + (out if out != 0 else 0))
            put_cell(art, mask, py + 11, outcol, "G")
            put_cell(art, mask, py + 11, outcol + 1, "G")
        img = render_art(art, mask)
        # gotita azul a la izquierda y «!» amarillo arriba a la derecha (subceldas)
        drop = [".c.", "ccc", "ccc"]
        dy = 13 + (1 if (i // 3) % 2 else 0)
        img = stamp_sub(img, 16, dy, drop, {"c": (56, 189, 248)})
        mark = ["yy", "yy", "yy", "..", "yy"]
        img = stamp_sub(img, 59, 8 + (1 if (i // 2) % 2 == 0 else 0), mark, {"y": (250, 204, 21)})
        frames.append(img.crop((42, 18, 42 + OUT, 18 + OUT)))
        durs.append(80)
    return frames, durs


# ------------------------------------------------------------------ principal

def build(verbose=True):
    report = []
    for src, out, cx, by in SOURCES:
        frames, durs = load_gif_rgba(SRC / src)
        canv = [to_canvas(f, cx, by) for f in frames]
        write_gif(NEBU / out, canv, durs)
        report.append((out, len(frames), sum(durs)))
    extra = [
        ("nebu_lugarcito_descanso.gif", generate_descanso),
        ("nebu_lugarcito_once.gif", generate_once),
        ("nebu_lugarcito_baila.gif", generate_baila),
        ("nebu_lugarcito_fiesta.gif", generate_fiesta),
        ("nebu_lugarcito_saludo.gif", generate_saludo),
        ("nebu_lugarcito_prender.gif", lambda: generate_luz(True)),
        ("nebu_lugarcito_apagar.gif", lambda: generate_luz(False)),
        ("nebu_lugarcito_compu_tomar.gif", lambda: generate_compu(False)),
        ("nebu_lugarcito_compu_dejar.gif", lambda: generate_compu(True)),
        ("nebu_lugarcito_agarrado.gif", generate_agarrado),
    ]
    for out, fn in extra:
        frames, durs = fn()
        write_gif(NEBU / out, frames, durs)
        report.append((out, len(frames), sum(durs)))
    if verbose:
        for name, n, ms in report:
            print(f"  ✓ {name:32s} {n:3d} cuadros · {ms} ms")
    return report


if __name__ == "__main__":
    build()
