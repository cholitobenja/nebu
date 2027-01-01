#!/usr/bin/env python3
"""Arte pixel-art del lugarcito de Nebu (Rinconera Rincón v2, 210×126 px = 210×126 pt).

Toda la pieza se dibuja en una rejilla de píxeles de 1 pt (como Nebu pero mucho más fina).
Capas:
  bg.png          pared de ladrillos azul marino, piso, ventana (con hueco), tele (marco),
                  repisas, cuadros, consola de videojuegos, lámpara, mesita, planta, alfombra, peluches de nave
  sofa_back.png   sofá: respaldo, cojines/respaldares gris oscuro juntos, almohadas grises,
                  ballena azul de peluche
  sofa_front.png  primera fila del sofá (asiento, brazos, patas) que tapa las patitas de Nebu
  laptop_rest.png MacBook cerrado descansando en el sofá
  window_*.png    vistas de la ventana según hora y clima en Rancagua (40×32 px)
  tv_*.png        pantalla de la tele a 2× densidad (156×84 px = 0.5 pt por píxel) -> build-lugarcito-tv.py
  lamp_glow.png, night_dim.png, tv_glow_*.png   luces suaves (capas de ambiente)
  store_dot.png, store_star.png   animación «guarda tu pieza»
  held_shadow.png sombra de Nebu agarrado
  zoom_hint.png   lupita de la esquina superior izquierda (agrandar la pieza)

Uso: python3 scripts/build-lugarcito-pixel.py
"""
import math
import pathlib
import random
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "nebu" / "lugarcito"
OUT.mkdir(parents=True, exist_ok=True)

W, H = 210, 126
WIN_VIEW = (11, 15, 40, 32)          # x, y_top, w, h
TV_SCREEN = (119, 11, 78, 42)        # x, y_top, w, h (se pinta a 156×84)
PET_CENTER_LOCAL = (100, 50)         # x, y desde abajo
LAPTOP_REST = (120, 89, 24, 12)      # x, y_top, w, h


def C(hexs):
    hexs = hexs.lstrip("#")
    if len(hexs) == 6:
        return (int(hexs[0:2], 16), int(hexs[2:4], 16), int(hexs[4:6], 16), 255)
    return (int(hexs[0:2], 16), int(hexs[2:4], 16), int(hexs[4:6], 16), int(hexs[6:8], 16))


# paleta
NAVY = C("#0b1d30")
NAVY_D = C("#071524")
NAVY_L = C("#12304a")
BRICK_FACE = [C("#0f253c"), C("#102940"), C("#0d2237"), C("#122c45")]
BRICK_BORDER = C("#193752")
BRICK_BORDER_L = C("#2a4f70")
BRICK_BORDER_D = C("#0a1b2c")
MORTAR = C("#06121f")
MORTAR_B = C("#040c16")
WOOD_FLOOR = [C("#5a3a26"), C("#523422"), C("#62402a"), C("#4b3020")]
WOOD_DARK = C("#3a2416")
WOOD_MID = C("#6b4a31")
WOOD_LIGHT = C("#8c6545")
WOOD_HI = C("#a87d58")
WALNUT = C("#3e2a1c")
WALNUT_L = C("#5c3f2a")
TRIM_HI = C("#8a6546")
TEAL = C("#1e4a4c")
TEAL_M = C("#2a6060")
TEAL_L = C("#3f7d79")
TEAL_HI = C("#5fa39c")
TEAL_D = C("#123032")
TEAL_DD = C("#0b2224")
GRAY_BASE = C("#363f4b")
GRAY_L = C("#465261")
GRAY_LL = C("#5a6778")
GRAY_M = C("#2c333d")
GRAY_D = C("#222831")
GRAY_DD = C("#14181e")
INK = C("#080c12")
WHITE = C("#f6f1e6")
CREAM = C("#e8d7b8")
CREAM_D = C("#c9b592")
TERRA = C("#b85a42")
TERRA_L = C("#d67b5c")
TERRA_D = C("#8a3e2c")
OCHRE = C("#c9963f")
OCHRE_L = C("#e2b55a")
OCHRE_D = C("#8f6524")
GREEN = C("#3f684f")
GREEN_M = C("#568a68")
GREEN_L = C("#76a67d")
GREEN_HI = C("#93bf97")
GREEN_D = C("#2c4d3b")
BLUE = C("#3c7be0")
BLUE_L = C("#65a0f2")
BLUE_LL = C("#a8cbff")
BLUE_D = C("#2655a8")
BLUE_DD = C("#173a78")
SILVER = C("#c8d0da")
SILVER_L = C("#eef2f6")
SILVER_D = C("#8a95a2")
SILVER_DD = C("#5c6673")
PINK = C("#e58aa8")
GOLD = C("#f3c95c")
YELLOW = C("#ffe07a")
SKIN = C("#e8b78e")
SKIN_D = C("#b9815c")


def new(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def _c(im, c):
    if isinstance(c, str):
        c = C(c)
    if isinstance(c, tuple) and im.mode == "RGB" and len(c) == 4:
        return c[:3]
    return c


def R(im, x, y, w, h, c):
    if w <= 0 or h <= 0:
        return
    d = ImageDraw.Draw(im)
    d.rectangle([int(x), int(y), int(x + w - 1), int(y + h - 1)], fill=_c(im, c))


def P(im, x, y, c):
    x, y = int(x), int(y)
    if 0 <= x < im.width and 0 <= y < im.height:
        im.putpixel((x, y), _c(im, c))


def HL(im, x, y, w, c):
    R(im, x, y, w, 1, c)


def VL(im, x, y, h, c):
    R(im, x, y, 1, h, c)


def L(im, pts, c):
    ImageDraw.Draw(im).line([(int(a), int(b)) for a, b in pts], fill=_c(im, c), width=1)


def rounded_rect_mask(w, h, r):
    """Máscara booleana de rectángulo redondeado pixelado."""
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=r, fill=255)
    return mask


def paste_layer(dst, src, x, y, mask=None):
    if mask is not None:
        r, g, b, a = src.split()
        from PIL import ImageChops
        a = ImageChops.multiply(a, mask)
        src = Image.merge("RGBA", (r, g, b, a))
    dst.alpha_composite(src, (int(x), int(y)))


def blit(dst, src, x=0, y=0):
    dst.alpha_composite(src, (int(x), int(y)))


# ================================================================ WALL + BRICKS + FLOOR

def build_wall(im):
    # base azul marino
    R(im, 0, 0, W, H, C("#0c2034"))
    # ladrillos sutiles en toda la pared (filas de 8 px, ladrillos de 20, alternados)
    bh, bw = 8, 20
    rng = random.Random(11)
    y = 0
    row = 0
    while y < 97:
        off = 0 if row % 2 == 0 else -bw // 2
        x = off
        while x < W:
            c = BRICK_FACE[(row * 7 + (x // bw) * 3 + rng.randint(0, 1)) % len(BRICK_FACE)]
            R(im, max(0, x + 1), y + 1, bw - 1, bh - 1, c)
            # bisel: luz arriba-izquierda, sombra abajo-derecha
            HL(im, max(0, x + 1), y, bw - 1, C("#1b3a57"))
            VL(im, max(0, x), y + 1, bh - 1, C("#091a2b"))
            HL(im, max(0, x + 1), y + bh - 1, bw - 1, C("#071422"))
            x += bw
        y += bh
        row += 1
    # textura de puntos/mota en algunos ladrillos
    for _ in range(160):
        x = rng.randint(10, W - 10)
        yy = rng.randint(10, 92)
        P(im, x, yy, rng.choice([C("#142f49"), C("#0a1c2f"), C("#163550")]))

    # ---- bordes de ladrillo (marco de la habitación): columnas izquierda/derecha y fila superior
    def border_brick(x0, y0, w, h, seed=0):
        R(im, x0, y0, w, h, BRICK_BORDER)
        HL(im, x0, y0, w, BRICK_BORDER_L)
        VL(im, x0, y0, h, BRICK_BORDER_L)
        HL(im, x0, y0 + h - 1, w, BRICK_BORDER_D)
        VL(im, x0 + w - 1, y0, h, BRICK_BORDER_D)
        R(im, x0 + 1, y0 + 2, w - 2, 1, C("#224764"))
        if (seed % 3) == 0:
            P(im, x0 + w // 2, y0 + h // 2, C("#0f2840"))
        if (seed % 4) == 0:
            P(im, x0 + 2, y0 + 2, C("#33608a"))
            P(im, x0 + w - 3, y0 + h - 3, C("#102841"))
        # pequeña grieta
        if seed % 5 == 2 and w > 7:
            L(im, [(x0 + 2, y0 + 3), (x0 + 3, y0 + 4), (x0 + 2, y0 + 5)], BRICK_BORDER_D)

    # columnas laterales (ladrillos verticales de 9×12, alternados)
    for side_x, sd in [(0, 0), (W - 9, 50)]:
        y = 0
        k = 0
        while y < H:
            hh = 12 if (k % 2 == 0) else 11
            border_brick(side_x, y, 9, hh, seed=sd + k)
            y += hh
            k += 1
    # fila superior (ladrillos horizontales 21×9)
    x = 0
    k = 0
    while x < W:
        ww = 21 if k % 2 == 0 else 22
        if x + ww > W:
            ww = W - x
        border_brick(x, 0, ww, 9, seed=100 + k)
        x += ww
        k += 1
    # esquinas superiores reforzadas
    border_brick(0, 0, 10, 10, seed=7)
    border_brick(W - 10, 0, 10, 10, seed=8)
    # zócalo de ladrillo oscuro sobre el piso
    R(im, 9, 93, W - 18, 4, C("#0a1828"))
    HL(im, 9, 93, W - 18, C("#274966"))
    HL(im, 9, 96, W - 18, C("#050e18"))
    x = 9
    while x < W - 9:
        R(im, x, 94, 1, 3, C("#07121f"))
        x += 14
    # piso de madera (tablas horizontales de 6 px)
    floors = [C("#5a3a27"), C("#523422"), C("#5f3d29"), C("#4c3020"), C("#573825")]
    y = 97
    i = 0
    while y < H:
        base = floors[i % len(floors)]
        R(im, 0, y, W, 6, base)
        HL(im, 0, y, W, C("#7b5437"))
        HL(im, 0, y + 5, W, C("#33200f"))
        # vetas
        for _ in range(9):
            gx = rng.randint(10, W - 16)
            HL(im, gx, y + 2 + rng.randint(0, 2), rng.randint(4, 12), rng.choice([C("#6e492f"), C("#442a18")]))
        # juntas verticales alternadas
        off = 18 if i % 2 == 0 else 44
        x = off
        while x < W:
            VL(im, x, y, 6, C("#3a2415"))
            P(im, x, y + 1, C("#2a1a0e"))
            x += 58
        y += 6
        i += 1


def build_rug(im):
    # alfombra pixelada (elipse escalonada) x=26..184, y=110..125
    cx, cy, rx, ry = 100, 118, 76, 8
    for yy in range(cy - ry, cy + ry + 1):
        t = (yy - cy) / ry
        ww = int(rx * math.sqrt(max(0.0, 1 - t * t)))
        R(im, cx - ww, yy, ww * 2, 1, C("#6b3227"))
    for yy in range(cy - ry + 1, cy + ry):
        t = (yy - cy) / (ry - 1)
        ww = int((rx - 3) * math.sqrt(max(0.0, 1 - t * t)))
        R(im, cx - ww, yy, ww * 2, 1, C("#9b4735"))
    # borde crema discontinuo
    def ellipse_px(cx, cy, rx, ry):
        pts = []
        for a in range(0, 360, 3):
            rad = math.radians(a)
            pts.append((int(round(cx + rx * math.cos(rad))), int(round(cy + ry * math.sin(rad)))))
        return pts
    for i, (x, y) in enumerate(ellipse_px(100, 118, 67, 6)):
        if (i // 3) % 2 == 0:
            P(im, x, y, C("#e0bf8c"))
            P(im, x, y + (1 if (i % 6) < 3 else 0), C("#cda672"))
    for i, (x, y) in enumerate(ellipse_px(100, 118, 52, 4)):
        if (i // 4) % 2 == 0:
            P(im, x, y, C("#c98f57"))
    # centro geométrico
    for i in range(-18, 19, 6):
        P(im, 100 + i, 116, C("#d7ae78"))
        P(im, 100 + i, 120, C("#d7ae78"))
    L(im, [(84, 118), (94, 114), (100, 117), (106, 114), (116, 118)], C("#cf9c65"))


# ================================================================ WINDOW FRAME + SILL + SILL PLUSH

def build_window_frame(im):
    x, y, w, h = 8, 12, 46, 38        # marco exterior y=12..49
    vx, vy, vw, vh = WIN_VIEW
    # sombra en la pared
    R(im, x + 2, y + 2, w, h, C("#04101c"))
    # marco madera oscura
    R(im, x, y, w, h, WALNUT)
    HL(im, x, y, w, C("#7b5538"))
    VL(im, x, y, h, C("#5a3f2a"))
    HL(im, x, y + h - 1, w, C("#1b110a"))
    VL(im, x + w - 1, y, h, C("#1b110a"))
    # bisel interior
    R(im, x + 2, y + 2, w - 4, h - 4, C("#2a1b11"))
    # hueco transparente (la vista se dibuja en una capa detrás)
    R(im, vx, vy, vw, vh, (0, 0, 0, 0))
    # marco interior claro
    HL(im, vx - 1, vy - 1, vw + 2, C("#8d6646"))
    VL(im, vx - 1, vy, vh, C("#6d4e35"))
    # parteluz vertical y travesaño horizontal finos
    midx = vx + vw // 2
    VL(im, midx, vy, vh, C("#3a281b"))
    VL(im, midx - 1, vy, vh, C("#5f4530"))
    midy = vy + 12
    HL(im, vx, midy, vw, C("#3a281b"))
    HL(im, vx, midy - 1, vw, C("#5f4530"))
    # reflejos en el vidrio (esquinas)
    for i in range(4):
        P(im, vx + 1 + i, vy + 3 + i, C("#cfe8f566"))
        P(im, vx + 22 + i, vy + 3 + i, C("#cfe8f566"))
    # repisa / alféizar
    R(im, 4, 50, 54, 4, WALNUT_L)
    HL(im, 4, 50, 54, TRIM_HI)
    HL(im, 5, 53, 52, C("#2a1a10"))


def draw_rocket_plush(im, x, y):
    """Cohete de peluche (8×13 px) apoyado en el alféizar; x,y = esquina sup izq."""
    # cuerpo blanco-gris
    R(im, x + 2, y + 3, 4, 8, C("#e9edf2"))
    R(im, x + 3, y + 2, 2, 1, C("#e9edf2"))
    R(im, x + 1, y + 4, 1, 6, C("#cfd6de"))
    R(im, x + 6, y + 4, 1, 6, C("#b5bfca"))
    # punta roja
    R(im, x + 3, y, 2, 1, TERRA)
    R(im, x + 2, y + 1, 4, 2, TERRA_L)
    P(im, x + 3, y + 1, C("#f6b09a"))
    # ventanita
    R(im, x + 3, y + 4, 2, 2, C("#7fd4f0"))
    P(im, x + 3, y + 4, C("#d8f6ff"))
    L(im, [(x + 4, y + 4), (x + 5, y + 5)], C("#2e6f8f"))
    # aletas
    R(im, x, y + 8, 2, 3, TERRA)
    R(im, x + 6, y + 8, 2, 3, TERRA)
    P(im, x, y + 10, TERRA_D); P(im, x + 7, y + 10, TERRA_D)
    # pies
    R(im, x + 2, y + 11, 1, 2, GRAY_M)
    R(im, x + 5, y + 11, 1, 2, GRAY_M)
    # brillo de peluche
    P(im, x + 2, y + 5, C("#ffffff"))
    # estela cohete pixel
    P(im, x + 3, y + 10, OCHRE)
    P(im, x + 4, y + 11, OCHRE_D)


def draw_ufo_plush(im, x, y):
    """OVNI de peluche (19×10 px) con cúpula, luces y carita; x,y = esquina sup izq."""
    # sombra
    R(im, x + 2, y + 9, 15, 1, C("#05121c"))
    # cúpula
    R(im, x + 5, y + 1, 9, 1, C("#b8ecf7"))
    R(im, x + 4, y + 2, 11, 4, C("#8fd8ea"))
    R(im, x + 6, y + 1, 3, 1, C("#e6fbff"))
    P(im, x + 5, y + 2, C("#e6fbff"))
    # carita alien dormilona
    P(im, x + 7, y + 3, INK); P(im, x + 11, y + 3, INK)
    P(im, x + 9, y + 4, C("#2f6f8a"))
    # platillo
    R(im, x + 2, y + 6, 15, 2, C("#b9c4cf"))
    R(im, x + 4, y + 5, 11, 1, C("#e3e9ef"))
    R(im, x + 1, y + 7, 17, 1, C("#8994a1"))
    R(im, x + 4, y + 8, 11, 1, C("#5d6772"))
    # luces
    for i, c in enumerate([YELLOW, PINK, C("#7fd4f0"), YELLOW, PINK, C("#7fd4f0")]):
        P(im, x + 3 + i * 2, y + 6, c)
    # patitas de peluche
    P(im, x + 5, y + 9, C("#4c5560")); P(im, x + 13, y + 9, C("#4c5560"))


def build_plushies_static(im):
    # cohete de peluche en el alféizar (lado derecho de la ventana)
    draw_rocket_plush(im, 42, 37)
    # estrellitas bordadas cerca
    P(im, 39, 40, OCHRE_L); P(im, 40, 41, OCHRE); P(im, 38, 41, OCHRE)


# ================================================================ CENTER WALL DECOR

DIGITS = {
    "1": ["010", "110", "010", "010", "111"],
    "0": ["111", "101", "101", "101", "111"],
}


def draw_digit(im, x, y, ch, c):
    rows = DIGITS.get(ch, [])
    for j, row in enumerate(rows):
        for i, v in enumerate(row):
            if v == "1":
                P(im, x + i, y + j, c)


def build_center_decor(im):
    # ---------- cuadro fútbol: camiseta 10 (16×19)
    x, y, w, h = 58, 9, 16, 19
    R(im, x + 1, y + 1, w, h, C("#04101c"))
    R(im, x, y, w, h, WOOD_MID)
    HL(im, x, y, w, WOOD_HI); VL(im, x, y, h, WOOD_HI)
    HL(im, x, y + h - 1, w, C("#2a1a0f")); VL(im, x + w - 1, y, h, C("#2a1a0f"))
    R(im, x + 2, y + 2, w - 4, h - 4, C("#eadcc3"))
    R(im, x + 3, y + 3, w - 6, h - 6, C("#7fb6dc"))
    # franjas albiceleste
    R(im, x + 4, y + 3, 2, h - 6, C("#f4f0e4"))
    R(im, x + 9, y + 3, 2, h - 6, C("#f4f0e4"))
    # camiseta
    R(im, x + 6, y + 6, 5, 8, C("#f6f2e8"))
    R(im, x + 5, y + 7, 1, 3, C("#f6f2e8")); R(im, x + 11, y + 7, 1, 3, C("#f6f2e8"))
    draw_digit(im, x + 6, y + 8, "1", C("#16365c"))
    draw_digit(im, x + 9, y + 8, "0", C("#16365c"))
    P(im, x + 4, y + 5, GOLD); P(im, x + 11, y + 12, GOLD)
    # ---------- cuadro fútbol: jugada (14×16)
    x, y, w, h = 77, 12, 14, 16
    R(im, x + 1, y + 1, w, h, C("#04101c"))
    R(im, x, y, w, h, WALNUT_L)
    HL(im, x, y, w, WOOD_HI); VL(im, x, y, h, WOOD_HI)
    HL(im, x, y + h - 1, w, C("#2a1a0f")); VL(im, x + w - 1, y, h, C("#2a1a0f"))
    R(im, x + 2, y + 2, w - 4, h - 4, C("#eadcc3"))
    R(im, x + 3, y + 3, w - 6, h - 6, C("#2c5a48"))
    R(im, x + 3, y + 11, w - 6, 2, C("#3f7a5d"))
    # jugador
    R(im, x + 7, y + 4, 3, 3, SKIN)
    R(im, x + 7, y + 3, 3, 1, C("#2a1d14"))
    R(im, x + 6, y + 7, 5, 4, C("#8fc1e3"))
    R(im, x + 7, y + 7, 2, 4, C("#f5f1e6"))
    P(im, x + 8, y + 8, C("#16365c")); P(im, x + 9, y + 8, C("#16365c"))
    L(im, [(x + 9, y + 10), (x + 11, y + 12)], C("#e9c39a"))
    L(im, [(x + 11, y + 12), (x + 12, y + 12)], C("#e9c39a"))
    # pelota
    R(im, x + 10, y + 11, 2, 2, C("#f6f1e4")); P(im, x + 11, y + 12, INK)
    # confeti
    P(im, x + 4, y + 5, GOLD); P(im, x + 4, y + 9, C("#8fc1e3")); P(im, x + 11, y + 4, GOLD)
    # ---------- póster alien Nebu (15×19)
    x, y, w, h = 94, 9, 16, 19
    R(im, x + 1, y + 1, w, h, C("#04101c"))
    R(im, x, y, w, h, C("#9b7048"))
    HL(im, x, y, w, C("#c79a6b")); VL(im, x, y, h, C("#c79a6b"))
    HL(im, x, y + h - 1, w, C("#3e2a1c")); VL(im, x + w - 1, y, h, C("#3e2a1c"))
    R(im, x + 2, y + 2, w - 4, h - 4, C("#0b2035"))
    # estrellas
    for (sx, sy, c) in [(x + 4, y + 4, CREAM), (x + 12, y + 5, GOLD), (x + 11, y + 13, CREAM), (x + 4, y + 14, C("#8fd8ea"))]:
        P(im, sx, sy, c)
    # alien gris
    ax, ay = x + 5, y + 5
    R(im, ax + 2, ay, 2, 2, C("#8d9aac")); R(im, ax, ay + 2, 6, 5, C("#8d9aac"))
    R(im, ax - 1, ay + 3, 1, 2, C("#8d9aac")); R(im, ax + 6, ay + 3, 1, 2, C("#8d9aac"))
    R(im, ax + 1, ay + 7, 2, 2, C("#8d9aac")); R(im, ax + 3, ay + 7, 2, 2, C("#8d9aac"))
    P(im, ax, ay, GOLD); P(im, ax + 5, ay, GOLD)
    P(im, ax + 1, ay + 3, INK); P(im, ax + 4, ay + 3, INK)
    P(im, ax + 1, ay + 3, INK); P(im, ax + 2, ay + 4, C("#e5e9f0"))
    P(im, ax + 4, ay + 3, INK)
    P(im, ax + 2, ay + 5, PINK); P(im, ax + 3, ay + 5, PINK)
    # etiqueta NEBU (pixelitos)
    for i, px_ in enumerate([x + 5, x + 6, x + 8, x + 9, x + 11, x + 12]):
        P(im, px_, y + 15, CREAM if i % 2 == 0 else CREAM_D)

    # ---------- repisa central con libros, tornamesa y planta
    R(im, 57, 40, 55, 3, WALNUT_L)
    HL(im, 57, 40, 55, WOOD_HI)
    HL(im, 57, 42, 55, C("#24160d"))
    R(im, 60, 43, 2, 3, WALNUT); R(im, 107, 43, 2, 3, WALNUT)
    R(im, 61, 43, 1, 1, C("#5c3f2a")); R(im, 108, 43, 1, 1, C("#5c3f2a"))
    # libros (varios altos y colores apagados)
    books = [(59, 29, 4, C("#a9573f"), C("#d68a6d")), (63, 26, 4, C("#c7953f"), C("#edc36c")),
             (67, 30, 3, C("#3f6f6c"), C("#6ca6a0")), (70, 28, 4, C("#d9c6a5"), C("#f2e5cb")),
             (74, 31, 3, C("#6f5b86"), C("#9c85b5"))]
    for (bx, by, bw, bc, bl) in books:
        R(im, bx, by, bw, 40 - by, bc)
        HL(im, bx, by, bw, bl)
        VL(im, bx, by, 40 - by, C("#2a1a12"))
        P(im, bx + 1, by + 3, C("#f0e2c8")); P(im, bx + bw - 2, 38, C("#2a1a12"))
    # tornamesa
    R(im, 78, 34, 20, 6, WALNUT_L)
    HL(im, 78, 34, 20, WOOD_HI); HL(im, 78, 39, 20, C("#24160d"))
    VL(im, 78, 34, 6, C("#4b3322")); VL(im, 97, 34, 6, C("#24160d"))
    # disco
    R(im, 83, 32, 8, 1, C("#16161b")); R(im, 82, 33, 10, 1, C("#22222a")); R(im, 83, 34, 8, 1, C("#16161b"))
    P(im, 86, 33, TERRA_L); P(im, 87, 33, TERRA_L); P(im, 86, 33, C("#ffd9a8"))
    # brazo
    L(im, [(95, 32), (92, 34)], OCHRE_L)
    P(im, 95, 32, GOLD)
    # planta pequeña
    R(im, 101, 35, 8, 5, TERRA); HL(im, 101, 35, 8, TERRA_L); VL(im, 108, 35, 5, TERRA_D)
    P(im, 103, 34, GREEN); P(im, 106, 34, GREEN)
    R(im, 104, 30, 2, 5, GREEN_D); P(im, 102, 31, GREEN_M); P(im, 107, 32, GREEN_M)
    P(im, 103, 28, GREEN_L); P(im, 105, 29, GREEN_L); P(im, 101, 33, GREEN_L); P(im, 108, 34, GREEN)
    P(im, 104, 27, GREEN_HI); P(im, 106, 28, GREEN_M)


# ================================================================ TV FRAME + SHELF ITEMS

def build_tv_frame_and_shelf(im):
    # sombra de la tele en la pared
    R(im, 115, 10, 89, 53, C("#04101c"))
    # marco exterior (88×52) con esquinas pixeladas
    x, y, w, h = 114, 6, 88, 52
    R(im, x + 2, y, w - 4, h, C("#14171d"))
    R(im, x, y + 2, w, h - 4, C("#14171d"))
    R(im, x + 1, y + 1, w - 2, h - 2, C("#14171d"))
    HL(im, x + 2, y, w - 4, C("#3a414e"))
    HL(im, x + 1, y + 1, w - 2, C("#2b313c"))
    VL(im, x, y + 2, h - 4, C("#2b313c"))
    HL(im, x + 2, y + h - 1, w - 4, C("#05070a"))
    HL(im, x + 1, y + h - 2, w - 2, C("#0b0d12"))
    VL(im, x + w - 1, y + 2, h - 4, C("#05070a"))
    # bisel interior
    sx, sy, sw, sh = TV_SCREEN
    R(im, sx - 2, sy - 2, sw + 4, sh + 4, C("#06090e"))
    HL(im, sx - 2, sy - 2, sw + 4, C("#000000"))
    # pantalla de fondo (apagada)
    R(im, sx, sy, sw, sh, C("#0a1724"))
    # reflejo diagonal sutil en el vidrio
    for i in range(26):
        for j in range(2):
            xx = sx + 7 + i + j * 2
            yy = sy + 36 - i
            if sx <= xx < sx + sw and sy <= yy < sy + sh and (i % 3 != 0):
                P(im, xx, yy, C("#12293c"))
    # LED de encendido
    P(im, x + w - 6, y + h - 4, OCHRE_L)
    P(im, x + w - 7, y + h - 4, C("#8f6524"))
    # marca central minúscula
    rects = [(x + 40, y + h - 4), (x + 43, y + h - 4), (x + 46, y + h - 4)]
    for (px_, py_) in rects:
        R(im, px_, py_, 2, 1, C("#3a414e"))
    # repisa bajo la tele
    R(im, 117, 60, 84, 3, WALNUT_L)
    HL(im, 117, 60, 84, WOOD_HI)
    HL(im, 117, 62, 84, C("#24160d"))
    R(im, 125, 63, 2, 3, WALNUT); R(im, 192, 63, 2, 3, WALNUT)
    # Consola de videojuegos acostada (32×6) sobre la repisa
    px_, py_ = 125, 54
    R(im, px_ + 2, py_, 28, 1, C("#f4f1e8")); R(im, px_, py_ + 1, 32, 4, C("#ece8dc"))
    R(im, px_, py_ + 4, 32, 2, C("#c9c3b4"))
    HL(im, px_ + 2, py_, 28, C("#ffffff"))
    R(im, px_ + 4, py_ + 2, 24, 2, C("#1b2128"))
    P(im, px_ + 15, py_ + 2, C("#7fe0d2")); P(im, px_ + 16, py_ + 2, C("#b8fff4"))
    P(im, px_, py_ + 5, C("#8b8679")); P(im, px_ + 31, py_ + 5, C("#8b8679"))
    # OVNI de peluche en la repisa
    draw_ufo_plush(im, 166, 51)
    # jueguitos / libritos a la derecha
    for i, (bx, bh, c, cl) in enumerate([(187, 6, C("#b64f3c"), C("#e28a70")), (190, 5, C("#2f5e5e"), C("#5b9a95")), (193, 6, OCHRE, OCHRE_L), (196, 4, C("#6f5b86"), C("#9c85b5"))]):
        R(im, bx, 60 - bh, 2, bh, c)
        P(im, bx, 60 - bh, cl)


# ================================================================ LAMP, SIDE TABLE, CUP, PLANT

def build_right_side(im):
    # ---------- lámpara de pie (detrás de la mesita) x≈196
    # base
    R(im, 188, 114, 16, 4, C("#8a6a34"))
    HL(im, 188, 114, 16, GOLD)
    HL(im, 189, 117, 14, C("#4d3a1c"))
    VL(im, 195, 70, 44, C("#b38a48"))
    VL(im, 196, 70, 44, C("#6f5527"))
    P(im, 195, 78, C("#f0d48f"))
    # pantalla de lámpara
    R(im, 188, 60, 16, 2, C("#e7b56a"))
    R(im, 186, 62, 20, 6, C("#d99a4e"))
    R(im, 187, 68, 18, 2, C("#b57a38"))
    HL(im, 186, 63, 20, OCHRE_L)
    P(im, 190, 64, C("#ffe3a8")); P(im, 193, 65, C("#ffe3a8")); P(im, 198, 64, C("#ffd28a"))
    # bombilla cálida
    R(im, 191, 69, 5, 2, C("#ffe9b0"))
    # ---------- mesita redonda (x=176..200, y=95..122)
    R(im, 178, 95, 20, 4, WALNUT_L)
    HL(im, 178, 95, 20, WOOD_HI)
    HL(im, 178, 98, 20, C("#2a1a10"))
    R(im, 176, 96, 2, 2, WALNUT_L); R(im, 198, 96, 2, 2, WALNUT_L)
    R(im, 183, 99, 2, 19, C("#5c3f2a")); VL(im, 184, 99, 19, C("#2f1f13"))
    R(im, 176, 117, 20, 3, C("#6b4a31")); HL(im, 176, 117, 20, WOOD_LIGHT); HL(im, 177, 119, 18, C("#2a1a10"))
    # tacita blanca con franja terracota y plato
    R(im, 181, 92, 10, 2, C("#e9dcc6")); HL(im, 181, 92, 10, CREAM); HL(im, 182, 93, 8, C("#b39a78"))
    R(im, 183, 86, 6, 6, CREAM); HL(im, 183, 86, 6, WHITE); R(im, 183, 89, 6, 1, TERRA_L)
    P(im, 189, 88, CREAM); P(im, 189, 89, CREAM); P(im, 189, 90, C("#b39a78"))
    R(im, 182, 85, 8, 1, C("#f6ead4")); P(im, 184, 84, C("#c9b592")); P(im, 187, 84, C("#c9b592"))
    # vapor (pixelitos suaves)
    for (vx, vy) in [(184, 82), (185, 80), (187, 79), (186, 77), (188, 76)]:
        P(im, vx, vy, C("#e8e2d488"))


def build_left_plant(im):
    # matera
    R(im, 11, 104, 20, 4, TERRA)
    HL(im, 11, 104, 20, TERRA_L)
    R(im, 12, 108, 18, 14, TERRA)
    VL(im, 29, 108, 14, TERRA_D)
    HL(im, 12, 121, 18, TERRA_D)
    for i in range(3):
        VL(im, 16 + i * 5, 109, 11, C("#9d4a36"))
    P(im, 13, 106, C("#e9a58d")); P(im, 14, 109, C("#d98a70"))
    # tallos y hojas grandes pixeladas
    leaves = [
        # (cx, cy, rx, ry, base, light, dark, angle_sign)
        (16, 82, 9, 12, GREEN_D, GREEN_M, GREEN_D, 0),
        (24, 78, 8, 12, GREEN, GREEN_L, GREEN_D, 1),
        (11, 92, 8, 8, GREEN, GREEN_L, GREEN_D, -1),
        (27, 92, 7, 8, GREEN_M, GREEN_L, GREEN_D, 1),
        (18, 72, 7, 9, GREEN_M, GREEN_HI, GREEN, 0),
        (30, 84, 6, 7, GREEN, GREEN_L, GREEN_D, 1),
        (6, 100, 6, 5, GREEN_M, GREEN_L, GREEN_D, -1),
    ]
    # tallos
    L(im, [(20, 104), (20, 94), (18, 82)], GREEN_D)
    L(im, [(21, 104), (25, 92), (25, 82)], GREEN_D)
    L(im, [(19, 100), (10, 94), (8, 92)], GREEN_D)
    # hojas como elipses pixeladas con nervadura
    for (cx, cy, rx, ry, base, light, dark, sgn) in leaves:
        for yy in range(cy - ry, cy + ry + 1):
            for xx in range(cx - rx, cx + rx + 1):
                d = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2
                if d <= 1.0:
                    if d > 0.78 and (xx > cx or yy > cy):
                        col = dark
                    elif yy < cy - ry * 0.25 or (xx < cx - rx * 0.25 and yy < cy):
                        col = light
                    else:
                        col = base
                    P(im, xx, yy, col)
        L(im, [(cx - sgn * rx * 0.5, cy + ry * 0.6), (cx, cy - 1), (cx + sgn * 0.8, cy - ry * 0.6)], dark)
        for k in range(-2, 3):
            P(im, cx + k * 2, cy - 2 + abs(k) // 2, light)
    # alguna hoja clara
    P(im, 22, 74, GREEN_HI); P(im, 23, 76, GREEN_HI); P(im, 13, 84, GREEN_HI)


# ================================================================ SOFA BACK (respaldo, cojines, almohadas, ballena)

def draw_plump_cushion(im, x, y, w, h, base, light, hi, dark, rounded=3, seam_right=False):
    """Cojín mullido pixelado (rectángulo redondeado con luces y sombras)."""
    for yy in range(h):
        for xx in range(w):
            # esquinas redondeadas
            cut = False
            if xx < rounded and yy < rounded and (rounded - xx) + (rounded - yy) > rounded + 1: cut = True
            if xx >= w - rounded and yy < rounded and (rounded - (w - 1 - xx)) + (rounded - yy) > rounded + 1: cut = True
            if xx < rounded and yy >= h - rounded and (rounded - xx) + (rounded - (h - 1 - yy)) > rounded + 1: cut = True
            if xx >= w - rounded and yy >= h - rounded and (rounded - (w - 1 - xx)) + (rounded - (h - 1 - yy)) > rounded + 1: cut = True
            if cut:
                continue
            if yy == 0 or (xx == 0 and yy < h - rounded) or (yy == 0):
                col = light
            elif yy >= h - 2:
                col = dark
            elif xx == w - 1:
                col = dark
            elif xx == 0 and yy > 1:
                col = light
            else:
                col = base
            P(im, x + xx, y + yy, col)
    # brillo superior izquierdo y sombra inferior derecha
    if w > 6 and h > 4:
        HL(im, x + rounded + 1, y + 1, max(2, w - 2 * rounded - 3), hi)
        for k in range(3):
            P(im, x + 1, y + rounded + k, light)
    # hundimiento central sutil
    if w >= 20 and h >= 14:
        cx_, cy_ = x + w // 2, y + h // 2
        P(im, cx_ - 1, cy_, dark); P(im, cx_, cy_ + 1, dark)
        L(im, [(cx_ - 4, cy_ - 2), (cx_ - 2, cy_)], C("#2a303b"))
        L(im, [(cx_ + 2, cy_), (cx_ + 4, cy_ - 2)], C("#2a303b"))
        # pliegues suaves
        L(im, [(x + 3, y + h - 4), (x + 6, y + h - 2)], dark)
        L(im, [(x + w - 4, y + h - 4), (x + w - 7, y + h - 2)], dark)


def draw_tilted_pillow(im, cx, cy, half, rot_deg, base, light, hi, dark, r=3):
    """Almohada mullida inclinada (cuadrado redondeado rotado) con volumen y pliegues."""
    import math as _m
    ang = _m.radians(rot_deg)
    ca, sa = _m.cos(ang), _m.sin(ang)
    n = int(half + 3)
    for yy in range(-n, n + 1):
        for xx in range(-n, n + 1):
            # coordenadas locales rotadas (deshacer rotación)
            lx = xx * ca + yy * sa
            ly = -xx * sa + yy * ca
            # cuadrado redondeado de semilado half con radio r
            ax, ay = abs(lx), abs(ly)
            lim = half
            d = 0.0
            if ax > lim - r and ay > lim - r:
                d = ((ax - (lim - r)) ** 2 + (ay - (lim - r)) ** 2) ** 0.5
                inside = d <= r + 0.2
            else:
                inside = ax <= lim and ay <= lim
            if not inside:
                continue
            # iluminación desde arriba-izquierda (en coords de pantalla)
            s = (xx + yy) / (2.0 * half + 0.001)
            if s < -0.48 or (ax <= lim - r and ay <= lim - r and ly < -lim + 2.2 and lx < 1.5):
                col = light
            elif s > 0.52:
                col = dark
            else:
                col = base
            if s < -0.7:
                col = hi
            # borde de costura (piping) un poco más claro en el borde superior
            if inside and (half - 1.5 < max(ax, ay) <= half + 0.1) and s < 0.25:
                col = light if s > -0.5 else hi
            P(im, cx + xx, cy + yy, col)
    # hendidura central y pliegues (como almohada de verdad)
    kx, ky = cx + int(round(0.2 * half * sa)), cy + int(round(-0.2 * half * ca))
    P(im, kx, ky, dark); P(im, kx + 1, ky, dark); P(im, kx - 1, ky - 1, light)
    for k in range(3):
        P(im, kx - 2 - k, ky - 1 - k // 2, base)
        P(im, kx + 2 + k, ky - 1 - k // 2, base)
    # brillo puntual
    P(im, cx - half // 2, cy - half // 2 - 1, hi)
    P(im, cx - half // 2 + 1, cy - half // 2 - 2, light)


def build_sofa_back(im):
    # sombra del sofá en el piso/alfombra
    for i in range(4):
        R(im, 24 + i * 2, 113 + i, 162 - i * 4, 1, (5, 10, 16, 150 - i * 30))
    # cuerpo del respaldo (pana verde petróleo) x=34..170, y=68..101
    bx, by, bw, bh = 34, 68, 136, 34
    R(im, bx + 2, by, bw - 4, bh, TEAL)
    R(im, bx, by + 2, bw, bh - 2, TEAL)
    R(im, bx + 1, by + 1, bw - 2, bh - 2, TEAL)
    # biseles redondeados del respaldo
    for (px_, py_) in [(bx, by + 2), (bx + 1, by + 1), (bx + 2, by), (bx + 3, by), (bx + bw - 4, by), (bx + bw - 3, by), (bx + bw - 2, by + 1), (bx + bw - 1, by + 2)]:
        P(im, px_, py_, TEAL_D)
    R(im, bx + 4, by, bw - 8, 1, TEAL_L)
    R(im, bx, by + 3, 1, bh - 6, TEAL_L)
    R(im, bx + bw - 1, by + 3, 1, bh - 4, TEAL_D)
    R(im, bx + 2, by + bh - 2, bw - 4, 2, TEAL_D)
    # textura de pana: líneas verticales cada 3 px
    for xx in range(bx + 2, bx + bw - 2, 3):
        VL(im, xx, by + 3, bh - 6, C("#1a4143"))
        VL(im, xx + 1, by + 3, bh - 6, C("#285b5b"))
    # brillos suaves
    for xx in range(bx + 10, bx + 34, 4):
        P(im, xx, by + 2, TEAL_HI)
    for xx in range(bx + bw - 34, bx + bw - 10, 5):
        P(im, xx, by + 2, TEAL_L)

    # ---------- respaldo acolchado continuo gris oscuro (3 secciones unidas, sin huecos)
    cx0, cy0, cw, ch = 45, 72, 120, 26
    for yy in range(ch):
        for xx in range(cw):
            # esquinas redondeadas solo en el bloque exterior
            cut = False
            r = 4
            if xx < r and yy < r and (r - xx) + (r - yy) > r + 1: cut = True
            if xx >= cw - r and yy < r and (r - (cw - 1 - xx)) + (r - yy) > r + 1: cut = True
            if xx < r and yy >= ch - r and (r - xx) + (r - (ch - 1 - yy)) > r + 1: cut = True
            if xx >= cw - r and yy >= ch - r and (r - (cw - 1 - xx)) + (r - (ch - 1 - yy)) > r + 1: cut = True
            if cut:
                continue
            if yy == 0:
                col = GRAY_LL
            elif yy == 1:
                col = GRAY_L
            elif yy >= ch - 2:
                col = GRAY_D
            elif yy >= ch - 3:
                col = GRAY_M
            elif xx == 0:
                col = GRAY_L
            elif xx == cw - 1:
                col = GRAY_D
            else:
                col = GRAY_BASE
            P(im, cx0 + xx, cy0 + yy, col)
    # volumen mullido: brillos en los 3 sectores
    for sec in (20, 60, 100):
        cx = cx0 + sec
        HL(im, cx - 8, cy0 + 1, 16, GRAY_LL)
        HL(im, cx - 10, cy0 + 2, 20, GRAY_L)
        for k in range(4):
            P(im, cx - 11 + k, cy0 + 3 + k, GRAY_L)
            P(im, cx + 11 - k, cy0 + 3 + k, GRAY_L)
        # sombra inferior curva
        for k in range(6):
            P(im, cx - 12 + k, cy0 + ch - 3, GRAY_M)
            P(im, cx + 12 - k, cy0 + ch - 3, GRAY_M)
        # hendidura/pliegue suave en el centro de cada cojín
        P(im, cx, cy0 + 13, GRAY_DD); P(im, cx + 1, cy0 + 13, GRAY_D)
        P(im, cx - 1, cy0 + 12, GRAY_L); P(im, cx - 2, cy0 + 11, GRAY_L)
        L(im, [(cx - 5, cy0 + 9), (cx - 1, cy0 + 12)], GRAY_M)
        L(im, [(cx + 5, cy0 + 9), (cx + 2, cy0 + 12)], GRAY_M)
        L(im, [(cx - 4, cy0 + 16), (cx - 1, cy0 + 14)], GRAY_M)
        L(im, [(cx + 4, cy0 + 16), (cx + 2, cy0 + 14)], GRAY_M)
    # costuras hundidas entre cojines (unidos: valle oscuro + cresta clara, sin huecos)
    for sx in (cx0 + 40, cx0 + 80):
        VL(im, sx, cy0 + 2, ch - 4, GRAY_DD)
        VL(im, sx - 1, cy0 + 3, ch - 5, GRAY_L)
        VL(im, sx + 1, cy0 + 3, ch - 5, GRAY_M)
        for k in range(4):
            P(im, sx - 1 - k, cy0 + 2 + k, GRAY_D)
            P(im, sx + 1 + k, cy0 + 2 + k, GRAY_D)
            P(im, sx - k, cy0 + ch - 2 - k, GRAY_D)
            P(im, sx + 1 + k, cy0 + ch - 2 - k, GRAY_D)
    # sombra inferior de los respaldares sobre el asiento
    R(im, cx0 + 1, cy0 + ch - 2, cw - 2, 2, GRAY_DD)

    # ---------- asiento (superficie continua donde se sienta Nebu), gris oscuro
    sx0, sy0, sw, sh = 42, 92, 126, 9
    R(im, sx0, sy0, sw, sh, GRAY_BASE)
    HL(im, sx0, sy0, sw, GRAY_LL)
    HL(im, sx0 + 1, sy0 + 1, sw - 2, GRAY_L)
    HL(im, sx0, sy0 + sh - 1, sw, GRAY_D)
    HL(im, sx0 + 1, sy0 + 2, sw - 2, GRAY_BASE)
    for k in range(6):
        R(im, sx0 + k, sy0 + 1, 1, 1, GRAY_LL)
        R(im, sx0 + sw - 1 - k, sy0 + 1, 1, 1, GRAY_LL)
    for sx in (sx0 + 42, sx0 + 84):
        VL(im, sx, sy0 + 1, sh - 2, GRAY_D)
        VL(im, sx - 1, sy0 + 2, sh - 3, GRAY_M)
        VL(im, sx + 1, sy0 + 2, sh - 3, GRAY_L)
    for sx in range(sx0 + 6, sx0 + sw - 4, 11):
        P(im, sx, sy0 + 3, GRAY_L); P(im, sx + 4, sy0 + 5, GRAY_M); P(im, sx + 7, sy0 + 2, C("#3f4956"))

    # ---------- almohadas grises de verdad, juntas en un racimo a la derecha
    draw_tilted_pillow(im, 148, 81, 11, -8, C("#3d4653"), C("#566373"), C("#76859a"), C("#222831"), r=3)
    draw_tilted_pillow(im, 156, 91, 9, 14, C("#495464"), C("#637184"), C("#8797ac"), C("#2a323d"), r=3)
    draw_tilted_pillow(im, 132, 87, 9, 9, C("#353e4a"), C("#4c5969"), C("#6d7d92"), C("#1d232b"), r=3)
    # puntadas/pliegues de las almohadas
    for (px_, py_) in [(126, 79), (152, 74), (160, 85), (128, 91)]:
        P(im, px_, py_, GRAY_LL)

    # ---------- ballena azul de peluche (peluche) sentada a la izquierda
    draw_whale_plush(im, 47, 86)


def draw_whale_plush(im, x, y):
    """Peluche de ballena azul, 20×16 px aprox.; x,y = esquina sup izq."""
    # sombra en el asiento
    R(im, x + 3, y + 14, 16, 1, (20, 24, 30, 150))
    # cuerpo principal (redondeado, mirando a la derecha)
    body = C("#3f7fe0")
    light = C("#6aa5f5")
    hi = C("#a8cbff")
    dark = C("#2655a8")
    dd = C("#173a78")
    # cola a la izquierda
    R(im, x, y + 6, 3, 2, BLUE); R(im, x + 1, y + 4, 2, 2, BLUE_L); P(im, x, y + 4, BLUE_L)
    R(im, x, y + 9, 3, 2, BLUE); P(im, x + 1, y + 10, dark)
    # cuerpo: elipse ancha
    for yy in range(12):
        for xx in range(19):
            d = ((xx - 9) / 9.5) ** 2 + ((yy - 6.5) / 6.2) ** 2
            if d <= 1.0:
                if yy >= 9 and xx > 3 and xx < 17:
                    col = C("#bfe0ff") if yy >= 10 else C("#8fc0fb")
                elif yy <= 2 or (xx <= 4 and yy <= 5):
                    col = light
                elif (xx - 9) / 9.5 + (yy - 6.5) / 6.2 > 0.80:
                    col = dark
                else:
                    col = body
                P(im, x + 2 + xx, y + 2 + yy, col)
    # contorno suave inferior
    for xx in range(2, 8):
        P(im, x + 2 + xx, y + 13, dd if xx % 2 == 0 else dark)
    # aleta lateral
    L(im, [(x + 10, y + 9), (x + 7, y + 11), (x + 5, y + 12)], dark)
    R(im, x + 6, y + 9, 3, 2, BLUE_L); P(im, x + 6, y + 10, dark)
    # ojito y mejilla
    P(im, x + 16, y + 6, WHITE); P(im, x + 16, y + 7, INK); P(im, x + 17, y + 7, INK)
    P(im, x + 15, y + 9, PINK); P(im, x + 16, y + 9, PINK)
    # sonrisita
    P(im, x + 18, y + 9, dark); P(im, x + 18, y + 10, dark)
    # brillo superior
    P(im, x + 6, y + 4, hi); P(im, x + 7, y + 4, hi); P(im, x + 8, y + 3, hi); P(im, x + 10, y + 3, light)
    # chorrito / corazón de agua
    P(im, x + 11, y + 1, C("#8fd8ea")); P(im, x + 12, y, C("#b8ecf7")); P(im, x + 13, y + 1, C("#8fd8ea"))
    # brillo de la panza: dos puntitos claros
    P(im, x + 11, y + 11, WHITE); P(im, x + 13, y + 11, C("#d8ecff"))


# ================================================================ SOFA FRONT (primera fila, brazos, manta)

def build_sofa_front(im):
    # ---------- brazos (delante de todo) x=22..44 y x=160..184, y=82..113
    # brazo izquierdo
    ax, ay, aw, ah = 22, 82, 22, 31
    R(im, ax + 2, ay, aw - 4, ah, TEAL)
    R(im, ax, ay + 2, aw, ah - 2, TEAL)
    R(im, ax + 1, ay + 1, aw - 2, ah - 2, TEAL)
    # borde redondeado
    for (px_, py_) in [(ax, ay + 2), (ax + 1, ay + 1), (ax + 2, ay), (ax + aw - 3, ay), (ax + aw - 2, ay + 1), (ax + aw - 1, ay + 2)]:
        P(im, px_, py_, TEAL_DD)
    HL(im, ax + 3, ay, aw - 6, TEAL_L)
    VL(im, ax, ay + 3, ah - 8, TEAL_L)
    # frente acolchado del brazo (rollo)
    for yy in range(ay + 6, ay + ah - 2):
        for xx in range(ax + 2, ax + aw - 2):
            d = ((xx - (ax + aw / 2)) / (aw / 2 - 2)) ** 2 + ((yy - (ay + 9)) / 7.5) ** 2
            if d <= 1.3:
                P(im, xx, yy, TEAL_L if (xx - ax < aw / 2 and yy < ay + 10) else (TEAL if d < 1.0 else TEAL_M))
    # brillo del rollo
    for k in range(5):
        P(im, ax + 5 + k, ay + 7 + (1 if k > 2 else 0), TEAL_HI)
    # textura pana y sombra inferior
    for xx in range(ax + 2, ax + aw - 2, 3):
        VL(im, xx, ay + 3, 3, C("#1a4143"))
    HL(im, ax + 2, ay + ah - 3, aw - 4, TEAL_D)
    HL(im, ax + 3, ay + ah - 2, aw - 6, TEAL_DD)
    R(im, ax + 2, ay + ah - 2, aw - 4, 2, TEAL_DD)
    # brazo derecho (espejo-ish) x=158..184
    ax, ay, aw, ah = 160, 82, 24, 32
    R(im, ax + 2, ay, aw - 4, ah, TEAL)
    R(im, ax, ay + 2, aw, ah - 2, TEAL)
    R(im, ax + 1, ay + 1, aw - 2, ah - 2, TEAL)
    for (px_, py_) in [(ax, ay + 2), (ax + 1, ay + 1), (ax + 2, ay), (ax + aw - 3, ay), (ax + aw - 2, ay + 1), (ax + aw - 1, ay + 2)]:
        P(im, px_, py_, TEAL_DD)
    HL(im, ax + 3, ay, aw - 6, TEAL_L)
    VL(im, ax + aw - 1, ay + 3, ah - 8, TEAL_D)
    for yy in range(ay + 6, ay + ah - 2):
        for xx in range(ax + 2, ax + aw - 2):
            d = ((xx - (ax + aw / 2)) / (aw / 2 - 2)) ** 2 + ((yy - (ay + 9)) / 7.5) ** 2
            if d <= 1.3:
                P(im, xx, yy, TEAL_L if (xx - ax < aw / 2 and yy < ay + 10) else (TEAL if d < 1.0 else TEAL_M))
    for k in range(5):
        P(im, ax + 5 + k, ay + 7 + (1 if k > 2 else 0), TEAL_HI)
    for xx in range(ax + 2, ax + aw - 2, 3):
        VL(im, xx, ay + 3, 3, C("#1a4143"))
    R(im, ax + 2, ay + ah - 2, aw - 4, 2, TEAL_DD)

    # ---------- frente del cojín de asiento (primera fila): tapa las patitas de Nebu
    fx, fy, fw, fh = 40, 98, 124, 12   # y=98..109
    R(im, fx + 2, fy, fw - 4, fh, GRAY_BASE)
    R(im, fx, fy + 2, fw, fh - 2, GRAY_BASE)
    R(im, fx + 1, fy + 1, fw - 2, fh - 2, GRAY_BASE)
    # borde superior claro (rollo del cojín)
    HL(im, fx + 3, fy, fw - 6, GRAY_LL)
    HL(im, fx + 1, fy + 1, fw - 2, GRAY_L)
    HL(im, fx, fy + 2, fw, GRAY_L)
    # cuerpo con leve degradado
    R(im, fx + 2, fy + 3, fw - 4, 4, C("#4a5462"))
    R(im, fx + 2, fy + 7, fw - 4, 3, GRAY_M)
    HL(im, fx + 2, fy + fh - 2, fw - 4, GRAY_D)
    HL(im, fx + 3, fy + fh - 1, fw - 6, GRAY_DD)
    # costuras verticales de los 3 cojines (x≈82, 123)
    for sx in (82, 123):
        VL(im, sx, fy + 1, fh - 3, GRAY_DD)
        VL(im, sx - 1, fy + 2, fh - 4, GRAY_M)
        P(im, sx - 2, fy + 3, GRAY_L)
        L(im, [(sx - 5, fy + 4), (sx - 2, fy + 7)], GRAY_D)
        L(im, [(sx + 3, fy + 4), (sx + 1, fy + 7)], GRAY_D)
    # pliegues y tela
    for sx in range(fx + 8, fx + fw - 8, 13):
        P(im, sx, fy + 5, GRAY_L); P(im, sx + 3, fy + 8, GRAY_D); P(im, sx + 6, fy + 3, C("#586373"))
    # esquinas redondeadas del frente
    for (px_, py_) in [(fx, fy + 2), (fx + 1, fy + 1), (fx + 2, fy), (fx + fw - 3, fy), (fx + fw - 2, fy + 1), (fx + fw - 1, fy + 2)]:
        P(im, px_, py_, GRAY_DD if py_ > fy else GRAY_L)
    # base verde petróleo
    bx, by, bw, bh = 34, 109, 136, 6   # y=109..114
    R(im, bx + 2, by, bw - 4, bh, TEAL_D)
    R(im, bx, by + 2, bw, bh - 2, TEAL_D)
    R(im, bx + 1, by + 1, bw - 2, bh - 2, TEAL_D)
    for (px_, py_) in [(bx, by + 2), (bx + 1, by + 1), (bx + 2, by), (bx + bw - 3, by), (bx + bw - 2, by + 1), (bx + bw - 1, by + 2)]:
        P(im, px_, py_, TEAL_DD)
    HL(im, bx + 4, by, bw - 8, TEAL_M)
    HL(im, bx + 1, by + 1, bw - 2, TEAL)
    HL(im, bx, by + 2, bw, TEAL)
    R(im, bx + 2, by + 4, bw - 4, 2, TEAL_DD)
    for xx in range(bx + 4, bx + bw - 4, 6):
        P(im, xx, by + 3, C("#1b4446"))
    # patas de madera
    for lx in (45, 96, 154):
        R(im, lx, 114, 4, 4, C("#4b3322"))
        VL(im, lx, 114, 4, C("#6e4b31"))
        HL(im, lx, 117, 4, C("#24160d"))
        P(im, lx + 1, 115, C("#8a623e"))
        # sombra
        R(im, lx - 1, 118, 6, 1, (8, 10, 14, 150))

    # ---------- manta tejida mostaza/terracota sobre el brazo derecho (delante)
    mx, my, mw, mh = 157, 91, 24, 22   # y=91..112
    for yy in range(mh):
        for xx in range(mw):
            # forma con caída redondeada en el borde frontal
            edge = (xx < 2 and yy < 4) or (xx > mw - 3 and yy < 5)
            if edge:
                continue
            if yy >= mh - 3 and (xx < 5 or xx >= mw - 4):
                continue
            if yy >= mh - 5 and (xx < 3 or xx >= mw - 3):
                continue
            base_c = C("#c9933f") if ((xx // 3 + yy // 3) % 2 == 0) else C("#b57f32")
            if yy % 4 == 0:
                base_c = C("#d9aa5b")
            if (xx % 5 == 0 and yy % 5 == 0):
                base_c = C("#8f6524")
            P(im, mx + xx, my + yy, base_c)
    # líneas de punto/relieve de la manta
    for yy in range(my + 1, my + mh - 2, 4):
        HL(im, mx + 2, yy, mw - 4, C("#e2bd7e"))
    for xx in range(mx + 3, mx + mw - 2, 5):
        VL(im, xx, my + 1, mh - 4, C("#9c6d2f"))
    # flecos en la parte de abajo (caen sobre la base del sofá)
    for i in range(0, mw - 2, 2):
        P(im, mx + 2 + i, my + mh - 2, C("#e2bd7e"))
        P(im, mx + 2 + i, my + mh - 1, C("#c9933f"))
    # doblez superior
    HL(im, mx + 3, my, mw - 7, C("#e8c489"))
    P(im, mx + 4, my + 1, C("#f0d39d"))


# ================================================================ LAPTOP RESTING

def build_laptop_rest():
    im = new(24, 12)
    # tapa superior de aluminio (vista Cenital-esquinada): 24×9
    x, y, w, h = 0, 1, 24, 9
    R(im, x + 2, y, w - 4, 1, C("#e8eef4"))
    R(im, x + 1, y + 1, w - 2, h - 2, C("#cfd7e0"))
    R(im, x + 2, y + h - 1, w - 4, 1, C("#8e99a6"))
    R(im, x, y + 2, 1, h - 4, C("#aeb8c4")); R(im, x + w - 1, y + 2, 1, h - 4, C("#76818e"))
    HL(im, x + 3, y + 1, w - 6, C("#f4f7fa"))
    # logo hoja/manzana luminosa en el centro
    lx, ly = 11, 4
    R(im, lx, ly + 1, 3, 3, C("#8ad8ff"))
    P(im, lx + 1, ly, C("#b8ecff")); P(im, lx + 2, ly, C("#8ad8ff"))
    P(im, lx + 3, ly + 1, C("#5eb8ea")); P(im, lx + 1, ly + 2, C("#e6fbff"))
    # bisagra/base asomando
    R(im, x + 2, y + h, w - 4, 2, C("#9aa5b2"))
    HL(im, x + 3, y + h, w - 6, C("#d6dee7"))
    R(im, x + 3, y + h + 1, w - 6, 1, C("#5e6874"))
    P(im, x + 4, y + h + 1, C("#1b222b")); P(im, x + w - 5, y + h + 1, C("#1b222b"))
    # brillo especular
    P(im, x + 3, y + 2, WHITE); P(im, x + 4, y + 2, C("#f4f7fa"))
    return im


# ================================================================ WINDOW VIEWS (Rancagua)

WIN_W, WIN_H = WIN_VIEW[2], WIN_VIEW[3]
PHASES = ["dawn", "day", "dusk", "night"]
WEATHERS = ["clear", "partly", "cloudy", "rain", "storm", "fog", "snow"]


def gray(c, f):
    r, g, b, a = c
    v = int((r + g + b) / 3 * f)
    return (max(0, min(255, v)), max(0, min(255, v)), max(0, min(255, v)), a)


def draw_window_base(phase, weather):
    im = Image.new("RGB", (WIN_W, WIN_H), (0, 0, 0))
    d = ImageDraw.Draw(im)

    # cielos por fase (bandas horizontales con tramado)
    skies = {
        "dawn": ["#243561", "#394e7e", "#6f5f8f", "#b86e78", "#e59a72", "#f6c58b"],
        "day": ["#2f7fc4", "#3f96d6", "#59afe4", "#78c4ee", "#9bd8f4", "#c1e8f8"],
        "dusk": ["#1e2350", "#3a2f6e", "#6d3f82", "#a94f76", "#d96d68", "#f39a63", "#f9c27a"],
        "night": ["#030b1a", "#07142a", "#0b1e3a", "#102a4c", "#16345a", "#1c3e66"],
    }
    bands = skies[phase]
    bh = WIN_H / len(bands)
    for i, col in enumerate(bands):
        d.rectangle([0, int(i * bh), WIN_W, int((i + 1) * bh) - 1], fill=col)
    # tramado entre bandas (dither) para look pixel
    for i in range(len(bands) - 1):
        yy = int((i + 1) * bh)
        for x in range(WIN_W):
            if (x + yy) % 2 == 0:
                P(im, x, yy - 1, C(bands[i + 1])[:3] + (255,))
    # estrellas de noche / madrugada
    if phase in ("night", "dawn"):
        rng = random.Random(35 + (0 if phase == "night" else 5))
        for _ in range(18 if phase == "night" else 5):
            sx, sy = rng.randint(1, WIN_W - 2), rng.randint(0, 14)
            P(im, sx, sy, (240, 240, 220) if phase == "night" else (230, 220, 210))
    # sol / luna
    if phase == "day":
        d.ellipse([29, 3, 36, 10], fill="#fff3b0")
        d.ellipse([31, 5, 34, 8], fill="#ffffff")
    elif phase == "dawn":
        d.ellipse([27, 18, 33, 24], fill="#ffd27a")
    elif phase == "dusk":
        d.ellipse([6, 16, 13, 23], fill="#ffb35c")
        d.ellipse([8, 18, 11, 21], fill="#ffe1a0")
    else:  # night
        d.ellipse([27, 4, 35, 12], fill="#f2e8c8")
        d.ellipse([30, 5, 37, 12], fill="#0b1e3a")  # creciente
        # avioncito/estrella fugaz
        P(im, 8, 6, (255, 240, 200)); P(im, 9, 7, (220, 230, 245)); P(im, 10, 8, (180, 205, 235))

    # montañas lejanas (Andes al fondo) con nieve
    m_cols = {
        "dawn": ("#3a4266", "#4d567c", "#c7b6d1"),
        "day": ("#5a7fa6", "#6f92b6", "#eef4f8"),
        "dusk": ("#3a2f5e", "#554270", "#e0a3a8"),
        "night": ("#0e1d33", "#15283f", "#6b7f9e"),
    }
    far, near, snow = m_cols[phase]
    ridge = [(0, 24), (5, 20), (10, 22), (15, 16), (20, 20), (25, 14), (30, 21), (35, 19), (40, 24)]
    d.polygon(ridge + [(WIN_W, WIN_H), (0, WIN_H)], fill=far)
    # nieve en cumbres
    for (sx, sy) in [(15, 16), (25, 14), (35, 19)]:
        P(im, sx, sy, snow); P(im, sx - 1, sy + 1, snow); P(im, sx + 1, sy + 1, snow); P(im, sx, sy + 1, snow)
    # cerro/montaña cercana
    d.polygon([(0, 27), (7, 23), (14, 26), (23, 20), (31, 26), (38, 22), (40, 24), (40, WIN_H), (0, WIN_H)], fill=near)
    # casas de Rancagua (tejados) en primer plano
    roof = "#7a3f33" if phase in ("day", "dawn") else ("#4a2630" if phase == "dusk" else "#1c1a28")
    wall = "#c9b79c" if phase in ("day", "dawn") else ("#8d6f6c" if phase == "dusk" else "#2a2d40")
    win_lit = phase in ("dusk", "night", "dawn")
    # casas: x=0..14, x=15..29, x=30..40
    R(im, 0, 25, 14, 7, wall); d.polygon([(0, 25), (7, 21), (14, 25)], fill=roof)
    R(im, 5, 27, 2, 2, "#ffd57a" if win_lit else "#6f8ea4"); P(im, 6, 28, "#c8924c")
    R(im, 10, 27, 2, 4, "#3c2a22")
    R(im, 16, 27, 12, 5, wall); d.polygon([(15, 27), (22, 23), (29, 27)], fill=roof)
    R(im, 19, 28, 2, 2, "#ffd57a" if win_lit else "#6f8ea4"); R(im, 24, 28, 2, 2, "#ffcf8a" if win_lit else "#6f8ea4")
    R(im, 31, 26, 9, 6, wall); d.polygon([(30, 26), (36, 22), (42, 26)], fill=roof)
    R(im, 34, 28, 2, 2, "#ffd57a" if win_lit else "#6f8ea4")
    # árboles pixelados
    tree_d = "#183a2e" if phase in ("night", "dusk") else "#235c3f"
    tree_l = "#2a6b4b" if phase in ("day", "dawn") else "#1f4a3a"
    for (tx, ty, r) in [(3, 24, 2), (30, 24, 2), (38, 25, 2), (13, 25, 1)]:
        R(im, tx, ty + r, 1, 3, "#3a2a1c")
        d.ellipse([tx - r, ty - r + 1, tx + r, ty + r + 1], fill=tree_d)
        P(im, tx - 1, ty, tree_l)
    # luz interior de la ventana (si hay sol/luna)
    # ------- clima
    def cloud(cx, cy, scale=1.0, body="#e8eef4", shade="#aebdcc", dark=False):
        base = "#56657a" if dark else body
        sh = "#39475b" if dark else shade
        pts = []
        for dx, dy, r in [(-7, 0, 3), (-3, -2, 4), (2, -1, 4), (6, 1, 3), (0, 1, 3)]:
            rr = max(1, int(r * scale))
            pts.append((cx + int(dx * scale), cy + int(dy * scale), rr))
        for (px_, py_, rr) in pts:
            d.ellipse([px_ - rr, py_ - rr, px_ + rr, py_ + rr], fill=base)
        for (px_, py_, rr) in pts[:4]:
            d.ellipse([px_ - rr, py_ + 1, px_ + rr, py_ + rr + 1], fill=sh)
        # pixel extra
        P(im, cx - 2, cy - 3, "#ffffff" if not dark else "#7b8ba0")
    if weather in ("partly",):
        cloud(10, 8, 0.9)
        cloud(30, 14, 0.7)
    elif weather in ("cloudy", "rain", "storm", "snow"):
        dark = weather in ("rain", "storm")
        cloud(9, 7, 1.1, dark=dark)
        cloud(24, 5, 1.2, dark=dark)
        cloud(35, 9, 0.95, dark=dark)
        if weather in ("cloudy",):
            cloud(15, 15, 0.8)
        if weather in ("storm",):
            cloud(20, 11, 1.0, dark=True)
    elif weather == "fog":
        for y0 in (10, 16, 21, 25):
            R(im, 0, y0, WIN_W, 2, (196, 207, 216, 110))
            for x in range(0, WIN_W, 3):
                P(im, x + (y0 % 2), y0, (225, 232, 238, 150))
    if weather in ("cloudy", "rain", "storm", "snow"):
        # ambiente más oscuro
        for y in range(WIN_H):
            for x in range(WIN_W):
                r, g, b = im.getpixel((x, y))
                f = 0.72 if weather in ("rain", "storm") else 0.82
                im.putpixel((x, y), (int(r * f), int(g * f), int(b * f)))
        # redibujar nubes encima del oscurecido
        dark = weather in ("rain", "storm")
        cloud(9, 7, 1.1, dark=dark)
        cloud(24, 5, 1.2, dark=dark)
        cloud(35, 9, 0.95, dark=dark)
    # ventana: reflejo tenue
    for i in range(3):
        P(im, 2 + i, 2 + i, (255, 255, 255, 90) if False else (210, 225, 240))
    # marco interior oscuro en bordes (profundidad)
    for x in range(WIN_W):
        if x % 2 == 0 or True:
            pass
    return im


def build_window_views():
    for phase in PHASES:
        for weather in WEATHERS:
            im = draw_window_base(phase, weather)
            # viñeta pixelada en bordes (sombra del marco)
            for x in range(WIN_W):
                for y in range(WIN_H):
                    edge = x in (0, WIN_W - 1) or y in (0, WIN_H - 1)
                    if edge:
                        r, g, b = im.getpixel((x, y))
                        im.putpixel((x, y), (int(r * 0.72), int(g * 0.72), int(b * 0.72)))
                    elif x in (1, WIN_W - 2) or y in (1, WIN_H - 2):
                        r, g, b = im.getpixel((x, y))
                        im.putpixel((x, y), (int(r * 0.88), int(g * 0.88), int(b * 0.88)))
            im.save(OUT / f"window_{phase}_{weather}.png")
    # lluvia animada (4 frames, transparente)
    for f in range(4):
        im = new(WIN_W, WIN_H)
        rng = random.Random(77)
        for i in range(26):
            x = rng.randint(1, WIN_W - 2)
            y0 = (rng.randint(0, WIN_H + 8) + f * 3) % (WIN_H + 8) - 4
            for k in range(4):
                yy = y0 + k
                if 1 <= yy < WIN_H - 1:
                    P(im, x, yy, (176, 214, 245, 190 - k * 35))
            if rng.random() < 0.4:
                P(im, x - 1, y0 + 3, (176, 214, 245, 100))
        im.save(OUT / f"window_rain_{f}.png")
    # nieve animada (4 frames)
    for f in range(4):
        im = new(WIN_W, WIN_H)
        rng = random.Random(123)
        for i in range(24):
            x = (rng.randint(1, WIN_W - 2) + rng.choice([-1, 0, 1]) * f) % (WIN_W - 2) + 1
            y = (rng.randint(0, WIN_H - 2) + f * 2) % (WIN_H - 2) + 1
            P(im, x, y, (245, 250, 255, 230))
            if i % 4 == 0:
                P(im, x + 1, y, (220, 235, 250, 150))
        im.save(OUT / f"window_snow_{f}.png")
    # todas las fases/climas tienen versión con lluvia? el controller usa overlay, no hace falta


# ================================================================ LUCES (glows suaves) + store fx + sombra

def build_glows():
    # capas a 2× (420×252) para degradados suaves
    gw, gh = W * 2, H * 2
    scale = 2

    def radial(center_x, center_y_top, rx, ry, stops, base_size=(gw, gh)):
        ww, hh = base_size
        im = Image.new("RGBA", (ww, hh), (0, 0, 0, 0))
        px = im.load()
        for y in range(hh):
            for x in range(ww):
                dx = (x / scale - center_x) / rx
                dy = (y / scale - center_y_top) / ry
                d = (dx * dx + dy * dy) ** 0.5
                if d >= 1:
                    continue
                a = 0.0
                for (p, al) in stops:
                    pass
                # interpolación por paradas (posición, alpha)
                for i in range(len(stops) - 1):
                    p0, a0 = stops[i]; p1, a1 = stops[i + 1]
                    if p0 <= d <= p1:
                        t = (d - p0) / max(1e-6, p1 - p0)
                        a = a0 + (a1 - a0) * t
                        break
                if a > 0.002:
                    px[x, y] = (255, 255, 255, int(255 * min(1.0, a)))
        return im

    # lámpara cálida centrada en la pantalla de la lámpara (x≈196, y_top≈66) -> en 2×
    lamp = radial(194, 68, 90, 82, [(0.0, 0.55), (0.3, 0.26), (0.65, 0.08), (1.0, 0.0)])
    tint = Image.new("RGBA", (gw, gh), (255, 214, 150, 255))
    lamp = Image.composite(tint, Image.new("RGBA", (gw, gh), (0, 0, 0, 0)), lamp.split()[3])
    # conservar alpha del radial
    r, g, b, _ = lamp.split()
    a = radial(194, 68, 90, 82, [(0.0, 0.55), (0.3, 0.26), (0.65, 0.08), (1.0, 0.0)]).split()[3]
    lamp.putalpha(a)
    lamp.save(OUT / "lamp_glow.png")

    # penumbra nocturna (capa oscura azulada)
    nd = Image.new("RGBA", (gw, gh), (0, 0, 0, 0))
    pxn = nd.load()
    for y in range(gh):
        for x in range(gw):
            nx = (x / gw - 0.5) * 2
            ny = (y / gh - 0.5) * 2
            d = min(1.0, (nx * nx * 0.55 + ny * ny * 0.55) ** 0.5)
            a = int(255 * (0.34 + 0.22 * d))
            pxn[x, y] = (6, 12, 24, a)
    nd.save(OUT / "night_dim.png")

    # brillos de tele (centro tele: x=158, y_top=32)
    def tv_glow(name, rgb, peak=0.62):
        a = radial(158, 34, 96, 82, [(0.0, peak), (0.3, peak * 0.46), (0.65, peak * 0.16), (1.0, 0.0)])
        col = Image.new("RGBA", (gw, gh), rgb + (255,))
        out = Image.new("RGBA", (gw, gh), (0, 0, 0, 0))
        col.putalpha(a.split()[3])
        out.alpha_composite(col)
        out.save(OUT / f"tv_glow_{name}.png")

    tv_glow("warm", (255, 180, 110), 0.58)
    tv_glow("cool", (110, 180, 255), 0.58)
    tv_glow("game", (120, 235, 255), 0.7)
    tv_glow("music", (225, 140, 255), 0.66)
    tv_glow("code", (150, 180, 255), 0.64)

    # sombra suave para Nebu agarrado (elipse)
    sw, sh = 220, 80
    sh_im = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    px = sh_im.load()
    for y in range(sh):
        for x in range(sw):
            d = ((x - sw / 2) / (sw * 0.46)) ** 2 + ((y - sh / 2) / (sh * 0.42)) ** 2
            if d < 1:
                a = int(255 * (1 - d) ** 1.7 * 0.55)
                px[x, y] = (8, 10, 12, a)
    sh_im.save(OUT / "held_shadow.png")


def build_store_fx():
    # puntito blanco pixelado (16×16) -> se muestra a ~3.5 pt
    dot = new(16, 16)
    for y in range(16):
        for x in range(16):
            d = ((x - 7.5) / 5.2) ** 2 + ((y - 7.5) / 5.2) ** 2
            if d <= 1.0:
                col = (255, 255, 255, 255) if d < 0.55 else (255, 250, 235, 255)
                P(dot, x, y, col)
    # halo muy suave pixelado
    for y in range(16):
        for x in range(16):
            d = ((x - 7.5) / 7.4) ** 2 + ((y - 7.5) / 7.4) ** 2
            if 1.0 < d <= 1.8 and dot.getpixel((x, y))[3] == 0:
                P(dot, x, y, (255, 245, 220, 60))
    dot.save(OUT / "store_dot.png")

    # estrella de cuatro puntas (48×48) blanca/dorada, pixelada
    N = 48
    star = new(N, N)
    cx = cy = (N - 1) / 2
    for y in range(N):
        for x in range(N):
            dx, dy = abs(x - cx), abs(y - cy)
            # dos rombos cruzados: |dx|^0.55 + |dy|^0.55 <= R  (puntas finas)
            v = (dx / 21.0) ** 0.58 + (dy / 21.0) ** 0.58
            if v <= 1.0:
                t = max(dx, dy) / 21.0
                if t < 0.28:
                    col = (255, 255, 255, 255)
                elif t < 0.62:
                    col = (255, 246, 214, 255)
                else:
                    col = (255, 221, 140, 255)
                P(star, x, y, col)
            elif v <= 1.22:
                # halo pixelado tenue
                P(star, x, y, (255, 228, 160, 80))
    # brillo central
    for (x, y, a) in [(23, 23, 255), (24, 23, 255), (23, 24, 255), (24, 24, 255), (22, 23, 200), (25, 24, 200), (23, 22, 200), (24, 25, 200)]:
        P(star, x, y, (255, 255, 255, a))
    star.save(OUT / "store_star.png")


def build_zoom_hint():
    """Lupita pixel-art 16×16 que marca la esquina superior izquierda (agrandar la pieza al pasar el cursor)."""
    N = 16
    im = new(N, N)
    cream = (248, 232, 196, 255)
    hi = (255, 248, 226, 255)
    gold = (214, 178, 120, 255)
    soft = (255, 240, 206, 255)
    pts = {}
    # anillo de la lente (centro 6.5, 6.5)
    for y in range(N):
        for x in range(N):
            d = math.hypot(x - 6.5, y - 6.5)
            if 3.05 <= d <= 4.45:
                t = (x - 6.5) + (y - 6.5)
                pts[(x, y)] = hi if t < -2.0 else (gold if t > 2.2 else cream)
    # signo + dentro de la lente
    for (x, y) in [(6, 5), (6, 6), (6, 7), (5, 6), (7, 6)]:
        pts[(x, y)] = soft
    # mango en diagonal
    for k in range(5):
        pts[(9 + k, 9 + k)] = gold if k >= 3 else cream
        if k < 4:
            pts[(10 + k, 9 + k)] = cream if k < 2 else gold
    # sombra pixelada 1 px abajo-derecha
    for (x, y) in list(pts.keys()):
        if (x + 1, y + 1) not in pts:
            P(im, x + 1, y + 1, (4, 10, 20, 120))
    for (x, y), c in pts.items():
        if 0 <= x < N and 0 <= y < N:
            P(im, x, y, c)
    im.save(OUT / "zoom_hint.png")



# ================================================================ MAIN

def main():
    rng = random.Random(20261229)
    # ---- bg
    bg = new(W, H)
    build_wall(bg)
    build_rug(bg)
    build_window_frame(bg)
    build_plushies_static(bg)
    build_center_decor(bg)
    build_tv_frame_and_shelf(bg)
    build_right_side(bg)
    build_left_plant(bg)
    bg.save(OUT / "bg.png")

    # ---- sofá atrás
    sb = new(W, H)
    build_sofa_back(sb)
    sb.save(OUT / "sofa_back.png")

    # ---- sofá frente
    sf = new(W, H)
    build_sofa_front(sf)
    sf.save(OUT / "sofa_front.png")

    # ---- laptop descansando
    build_laptop_rest().save(OUT / "laptop_rest.png")

    build_window_views()
    build_glows()
    build_store_fx()
    build_zoom_hint()
    print("✓ room pixel art: bg, sofa_back, sofa_front, laptop_rest, window_* (28+8), glows, store fx")


if __name__ == "__main__":
    main()
