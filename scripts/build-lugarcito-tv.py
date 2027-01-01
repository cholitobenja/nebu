#!/usr/bin/env python3
"""Frames pixel-art de la tele grande del lugarcito (156×84 px = 0.5 pt por píxel).

La tele es el objeto con más píxeles por milímetro de la pieza: se pinta al doble de
densidad que la habitación (210×126 px) y se muestra en 78×42 pt (156×84 px @2x = 1:1).

Modos: game (16), tele (16), music (12), cozy (12), code (12).
Salida: nebu/lugarcito/tv_<modo>_<nn>.png
"""
import math
import pathlib
import random
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "nebu" / "lugarcito"
OUT.mkdir(parents=True, exist_ok=True)

W, H = 156, 84


def C(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


def new(w=W, h=H):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def R(im, x, y, w, h, c):
    if w <= 0 or h <= 0:
        return
    ImageDraw.Draw(im).rectangle([int(x), int(y), int(x + w - 1), int(y + h - 1)], fill=c)


def P(im, x, y, c):
    x, y = int(x), int(y)
    if 0 <= x < im.width and 0 <= y < im.height:
        im.putpixel((x, y), c)


def HL(im, x, y, w, c):
    R(im, x, y, w, 1, c)


def VL(im, x, y, h, c):
    R(im, x, y, 1, h, c)


def L(im, pts, c):
    ImageDraw.Draw(im).line([(int(a), int(b)) for a, b in pts], fill=c, width=1)


def disc(im, cx, cy, r, c):
    for y in range(int(cy - r) - 1, int(cy + r) + 2):
        for x in range(int(cx - r) - 1, int(cx + r) + 2):
            if (x - cx) ** 2 + (y - cy) ** 2 <= r * r:
                P(im, x, y, c)


def ellipse(im, cx, cy, rx, ry, c):
    for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
        for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
                P(im, x, y, c)


def vgrad(im, y0, y1, top, bot, dither=0):
    top = C(top) if isinstance(top, str) else top
    bot = C(bot) if isinstance(bot, str) else bot
    for y in range(y0, y1 + 1):
        t = (y - y0) / max(1, y1 - y0)
        c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,)
        R(im, 0, y, W, 1, c)
        if dither and y < y1:
            c2 = tuple(int(top[i] + (bot[i] - top[i]) * ((y + 1 - y0) / max(1, y1 - y0))) for i in range(3)) + (255,)
            for x in range((y % 2), W, 2):
                P(im, x, y, c2)


def sprite(im, rows, pal, x0, y0, flip=False):
    for j, row in enumerate(rows):
        rr = row[::-1] if flip else row
        for i, ch in enumerate(rr):
            if ch in pal:
                P(im, x0 + i, y0 + j, pal[ch])


# ================================================================= GAME
STARS = [(5, 8, .3), (14, 4, .8), (22, 11, .1), (31, 6, .6), (38, 13, .9), (47, 9, .2), (55, 14, .7), (63, 5, .4),
         (72, 10, .95), (81, 7, .25), (89, 12, .55), (97, 4, .8), (106, 9, .15), (114, 13, .65), (121, 6, .45),
         (130, 11, .85), (138, 5, .3), (146, 12, .7), (150, 8, .2), (42, 17, .5), (68, 19, .35), (104, 17, .75)]

HERO_IDLE = [
    "....CCC....",
    "...CYYYC...",
    "..CYYYYYC..",
    "..CYWWYC...",
    "..CYWKWYC..",
    "..CYYYYYC..",
    "...CYYYC...",
    ".CCCYYYCCC.",
    "CC.YYYYY.CC",
    "C..CYYYC..C",
    "...CYCYC...",
    "...GG.GG...",
    "..GGG.GGG..",
]
HERO_RUN = [
    "....CCC....",
    "...CYYYC...",
    "..CYYYYYC..",
    "..CYWWYC...",
    "..CYWKWYC..",
    "..CYYYYYC..",
    "...CYYYC...",
    ".CCCYYYCCC.",
    "CC.YYYYY.CC",
    "C..CYYYC..C",
    "...CYCYC...",
    "..GG..GG...",
    ".GG....GG..",
]
HERO_JUMP = [
    "....CCC....",
    "...CYYYC...",
    "..CYYYYYC..",
    "..CYWWYC...",
    "..CYWKWYC..",
    "..CYYYYYC..",
    "CC.CYYYC.CC",
    "CC.CYYYC.CC",
    ".CCYYYYYCC.",
    "...CYYYC...",
    "...CYCYC...",
    "..GG...GG..",
    ".GG.....GG.",
]
SLIME = [
    "..GGGG..",
    ".GGGGGG.",
    "GGWGGWGG",
    "GGKGGKGG",
    "GGGGGGGG",
    ".GDDDDG.",
]


def game_frame(f, n=16):
    im = new()
    vgrad(im, 0, 63, "#07102c", "#2a2f7a", dither=1)
    # estrellas titilantes
    for i, (sx, sy, ph) in enumerate(STARS):
        on = ((f / n + ph) % 1.0) < 0.72
        P(im, sx, sy, C("#f2f7ff") if on else C("#5f6fa6"))
        if on and i % 5 == 0:
            P(im, sx + 1, sy, C("#c7d8ff"))
    # planetón con anillo
    cx, cy = 128, 20
    disc(im, cx, cy, 11, C("#ffd27a"))
    disc(im, cx, cy, 9, C("#ffe6a6"))
    disc(im, cx - 4, cy - 4, 4, C("#fff3c8"))
    for ang in range(0, 360, 6):
        a = math.radians(ang)
        x = int(cx + 17 * math.cos(a))
        y = int(cy + 5 * math.sin(a) + 5 * math.sin(a) * math.cos(a))
        P(im, x, y, C("#f4a261") if math.sin(a) < 0 else C("#c77d4a"))
    disc(im, cx, cy, 11, C("#ffd27a")) if False else None
    # luna chiquita
    disc(im, 28, 16, 4, C("#e8eefc"))
    disc(im, 30, 15, 3, C("#1a2350"))
    # montañas lejanas en 3 capas con nieve
    for layer, (base, col, amp) in enumerate([(54, "#2b2f6c", 12), (60, "#3a3f88", 9), (67, "#1f2d63", 6)]):
        for x in range(W):
            h = int(amp * (0.55 + 0.45 * math.sin(x * 0.045 + layer * 1.7)))
            for y in range(base - h, base + 1):
                P(im, x, y, C(col))
            if layer == 0 and x % 7 in (0, 1) and h > amp * 0.7:
                P(im, x, base - h + 1, C("#a9b6e8"))
    # nubes pixeladas que se mueven
    for i, (cx0, cy0, sc) in enumerate([(24, 26, 1.0), (82, 18, 0.8), (58, 34, 0.7)]):
        bx = int((cx0 + f * 0.8) % (W + 30)) - 15
        for dx, dy, ww, hh in [(-10, 0, 22, 3), (-16, -2, 12, 3), (-5, -3, 14, 4), (4, -1, 12, 3), (-4, 2, 18, 2)]:
            R(im, bx + dx * sc, cy0 + dy * sc, ww * sc, hh, C("#4f68ad"))
        HL(im, bx - 6 * sc, cy0 - 4 * sc, 12 * sc, C("#7b95d4"))
    # castillo/edificio lejano
    for (bx, bw, bh, col) in [(18, 14, 22, "#1b2a5c"), (23, 4, 10, "#243672"), (30, 6, 16, "#162352"), (110, 10, 20, "#1b2a5c"), (114, 3, 9, "#243672")]:
        R(im, bx, 72 - bh, bw, bh, C(col))
        for wy in range(72 - bh + 3, 70, 5):
            for wx in range(bx + 2, bx + bw - 2, 4):
                if (wx + wy + f // 4) % 3 == 0:
                    P(im, wx, wy, C("#ffd27a"))
                else:
                    P(im, wx, wy, C("#0d1736"))
    # suelo
    R(im, 0, 70, W, 14, C("#102b36"))
    HL(im, 0, 70, W, C("#5fe0c0"))
    HL(im, 0, 71, W, C("#2c8a82"))
    for x in range(0, W, 8):
        P(im, x + 2, 74, C("#1c4a52")); P(im, x + 5, 78, C("#0b2028")); P(im, x + 3, 80, C("#1c4a52"))
    # plataformas flotantes
    plats = [(10, 56, 30), (50, 48, 26), (88, 40, 22), (118, 55, 26), (59, 64, 18)]
    for (px_, py_, pw) in plats:
        R(im, px_, py_, pw, 4, C("#2c6660"))
        HL(im, px_, py_, pw, C("#8ef0cf"))
        HL(im, px_, py_ + 3, pw, C("#173b3b"))
        for k in range(2, pw - 2, 5):
            P(im, px_ + k, py_ + 1, C("#4ba08f"))
            P(im, px_ + k + 1, py_ + 2, C("#3a847a"))
    # monedas
    coins = [(16, 50), (26, 50), (36, 50), (56, 42), (66, 42), (94, 34), (102, 34), (124, 49), (134, 49), (64, 58)]
    for i, (cx, cy) in enumerate(coins):
        bob = int(round(math.sin((f + i * 2) * math.pi / 8) * 2))
        if (f + i * 3) % 16 == 15:
            continue
        yy = cy + bob
        col = C("#ffe07a") if ((f + i) % 8) < 5 else C("#c99a3c")
        R(im, cx, yy, 5, 6, col)
        R(im, cx + 1, yy - 1, 3, 8, col)
        HL(im, cx + 1, yy, 2, C("#fff6c8")); VL(im, cx + 4, yy + 1, 4, C("#9c6f24"))
        P(im, cx + 2, yy + 2, C("#fff3b0"))
    # enemigo slime
    sx = 92 + int(8 * math.sin(f * 0.4))
    sprite(im, SLIME, {"G": C("#6ee07a"), "W": C("#ffffff"), "K": C("#10221a"), "D": C("#2f9a52")}, sx, 61, flip=(int(f / 4) % 2 == 0))
    # héroe saltando entre plataformas (ciclo de 16)
    t = (f % n) / n
    if t < 0.2:
        k = t / 0.2; hx, hy, rows = int(12 + k * 14), 43, HERO_RUN
    elif t < 0.4:
        k = (t - 0.2) / 0.2; hx, hy, rows = int(26 + k * 24), int(43 - math.sin(k * math.pi) * 10), HERO_JUMP
    elif t < 0.6:
        k = (t - 0.4) / 0.2; hx, hy, rows = int(50 + k * 26), int(35 - math.sin(k * math.pi) * 6), HERO_JUMP
    elif t < 0.8:
        k = (t - 0.6) / 0.2; hx, hy, rows = int(76 + k * 28), int(35 - math.sin(k * math.pi) * 8), HERO_JUMP
    else:
        k = (t - 0.8) / 0.2; hx, hy, rows = int(104 + k * 22), int(45 - math.sin(k * math.pi) * 5), HERO_JUMP
    pal = {"C": C("#66e0ff"), "Y": C("#ffd24a"), "W": C("#fffaf0"), "K": C("#122031"), "G": C("#2c5a78")}
    # sombra en plataforma
    if t >= 0.4 and t < 0.8:
        ellipse(im, hx + 5, hy + 14, 5, 2, C("#14343a"))
    sprite(im, rows, pal, hx, hy)
    # polvillo
    if (f % 4) in (1, 2):
        for d in range(3):
            P(im, hx - 2 - d * 3, hy + 13 - d % 2, C("#bfefff"))
    # partículas / destellos
    if f % 5 == 0:
        P(im, 60, 30, C("#fff3b0")); P(im, 142, 44, C("#fff3b0"))
    # HUD
    for i in range(4):
        c = C("#ff5c70") if i < 3 or (f % 8) < 4 else C("#5a3040")
        R(im, 5 + i * 9, 4, 6, 2, c); R(im, 4 + i * 9, 5, 8, 3, c); R(im, 5 + i * 9, 8, 6, 1, c); P(im, 2 + i * 9, 5, c)
        P(im, 5 + i * 9 + 1, 4, C("#ff9aa8"))
    # barra de energía
    R(im, 5, 12, 46, 5, C("#0a1a30")); R(im, 6, 13, 44, 3, C("#163a5a"))
    fill = 12 + int(30 * (0.5 + 0.45 * math.sin(f * math.pi / 8)))
    R(im, 6, 13, fill, 3, C("#5fe0c0")); HL(im, 6, 13, fill, C("#b8fff0"))
    # contador de monedas
    R(im, 136, 5, 7, 7, C("#ffe07a")); P(im, 138, 7, C("#fff8cf")); P(im, 140, 9, C("#9c6f24"))
    for i in range(4):
        R(im, 146 + i * 2, 6 + (i % 2), 1, 5, C("#e8eefc") if i < 3 else C("#5f6fa6"))
    return im


# ================================================================= TELE (home de consola)
TILES = [
    ("#1f8a84", "ball"), ("#c85a42", "car"), ("#7a56b8", "music"), ("#d99a3c", "alien"), ("#3b78c4", "pad"),
]


def draw_ball(im, x, y):
    disc(im, x + 7, y + 7, 5, C("#f6f2e6"))
    P(im, x + 7, y + 5, C("#1a2430")); P(im, x + 6, y + 6, C("#1a2430")); P(im, x + 8, y + 6, C("#1a2430"))
    P(im, x + 4, y + 8, C("#1a2430")); P(im, x + 10, y + 8, C("#1a2430")); P(im, x + 7, y + 10, C("#1a2430"))
    P(im, x + 5, y + 4, C("#ffffff"))


def draw_car(im, x, y):
    R(im, x + 2, y + 7, 2, 2, C("#ffd76a")); R(im, x + 10, y + 7, 2, 2, C("#ffd76a"))
    R(im, x + 3, y + 5, 8, 4, C("#ffe9b8")); R(im, x + 1, y + 6, 12, 4, C("#f3d8a0"))
    R(im, x + 4, y + 6, 3, 2, C("#7fb6dc")); R(im, x + 8, y + 6, 2, 2, C("#7fb6dc"))
    P(im, x + 2, y + 10, C("#231a16")); P(im, x + 3, y + 10, C("#231a16")); P(im, x + 10, y + 10, C("#231a16")); P(im, x + 11, y + 10, C("#231a16"))


def draw_note(im, x, y, c):
    R(im, x + 3, y, 2, 8, c); R(im, x, y + 7, 4, 3, c); P(im, x + 5, y + 1, c); P(im, x + 6, y + 2, c)


def draw_alien(im, x, y):
    R(im, x + 4, y + 2, 6, 8, C("#eef2f6")); R(im, x + 3, y + 4, 8, 5, C("#eef2f6"))
    R(im, x + 4, y + 4, 2, 3, C("#16202a")); R(im, x + 8, y + 4, 2, 3, C("#16202a"))
    P(im, x + 5, y + 4, C("#ffffff")); P(im, x + 9, y + 4, C("#ffffff"))
    P(im, x + 4, y + 1, C("#eef2f6")); P(im, x + 9, y + 1, C("#eef2f6")); P(im, x + 3, y, C("#ffd76a")); P(im, x + 10, y, C("#ffd76a"))
    P(im, x + 4, y + 8, C("#f4a6b8")); P(im, x + 9, y + 8, C("#f4a6b8"))


def draw_pad(im, x, y):
    R(im, x + 2, y + 4, 10, 5, C("#2b3138")); R(im, x + 1, y + 6, 12, 4, C("#2b3138"))
    R(im, x + 1, y + 9, 2, 3, C("#2b3138")); R(im, x + 11, y + 9, 2, 3, C("#2b3138"))
    P(im, x + 4, y + 7, C("#9aa6b0")); P(im, x + 5, y + 6, C("#9aa6b0"))
    P(im, x + 9, y + 6, C("#e66a5a")); P(im, x + 10, y + 7, C("#e9b84a")); P(im, x + 9, y + 8, C("#6fbf8a")); P(im, x + 8, y + 7, C("#65a9d8"))


def tele_frame(f, n=16):
    im = new()
    # fondo degradado azul profundo
    vgrad(im, 0, H - 1, "#0b1528", "#1b2f52", dither=1)
    # patrón de puntitos tenue
    for y in range(2, 36, 3):
        for x in range((y // 3) % 2 * 4, W, 8):
            P(im, x, y, C("#1d3558"))
    # barra superior de estado
    R(im, 0, 0, W, 9, C("#0b1322")); HL(im, 0, 8, W, C("#1f3454"))
    for i in range(3):
        R(im, 6 + i * 5, 4, 3, 3, C("#5f88c4") if i == 0 else C("#2f466b"))
    # reloj/estado a la derecha
    R(im, 130, 4, 18, 2, C("#6e8fc4")); R(im, 150, 3, 2, 4, C("#5fe0c0"))
    # ---------- banner destacado (x=6..150, y=12..38) con paisaje pixelado
    bx, by, bw, bh = 6, 12, 144, 27
    for y in range(by, by + bh):
        t = (y - by) / bh
        c = (int(255), int(156 + 60 * t), int(96 + 70 * t), 255)
        R(im, bx, y, bw, 1, c)
    # sol y montañas en el banner
    disc(im, bx + 112, by + 8, 6, C("#fff0b8")); disc(im, bx + 112, by + 8, 4, C("#fffbe6"))
    for x in range(bx, bx + bw):
        h = int(5 + 3 * math.sin((x - bx) * 0.09) + 2 * math.sin((x - bx) * 0.21 + 1))
        for y in range(by + bh - h, by + bh):
            P(im, x, y, C("#4a3b7a"))
        h2 = int(2 + 2 * math.sin((x - bx) * 0.16 + 2))
        for y in range(by + bh - h2, by + bh):
            P(im, x, y, C("#2c2556"))
    # brillo que recorre el banner
    gx = bx + int((f * 11) % (bw + 30)) - 30
    for y in range(by, by + bh):
        xx = gx + (y - by) * 2
        for k in range(7):
            if bx <= xx + k < bx + bw:
                P(im, xx + k, y, C("#fff0d0"))
    # etiqueta del banner
    R(im, bx + 6, by + bh - 8, 46, 5, C("#241d38")); R(im, bx + 8, by + bh - 6, 32, 1, C("#ffe9c8")); R(im, bx + 8, by + bh - 5, 22, 1, C("#b9a6d8"))
    P(im, bx + 46, by + bh - 7, C("#ffd76a"))
    # borde fino del banner
    HL(im, bx, by, bw, C("#ffe3b8")); HL(im, bx, by + bh - 1, bw, C("#52351f"))
    VL(im, bx, by, bh, C("#ffd7a8")); VL(im, bx + bw - 1, by, bh, C("#6a4226"))
    # ---------- fila de 5 tiles (20×20) y=44..66
    sel = (f // 3) % len(TILES)
    for i, (col, kind) in enumerate(TILES):
        tx = 6 + i * 29
        ty = 44
        if i == sel:
            R(im, tx - 2, ty - 2, 24, 24, C("#ffffff"))
            R(im, tx - 1, ty - 1, 22, 22, C("#d7e6ff"))
            R(im, tx, ty, 20, 20, C(col))
            HL(im, tx, ty, 20, tuple(min(255, int(col[j:j+2], 16) + 60) for j in (1, 3, 5)) + (255,))
        else:
            R(im, tx, ty, 20, 20, C(col))
        R(im, tx, ty, 20, 2, C("#ffffff33")); R(im, tx, ty + 18, 20, 2, C("#00000033"))
        # sombra diagonal
        for k in range(8):
            P(im, tx + 19 - k, ty + 19 - k, C("#00000033"))
        if kind == "ball": draw_ball(im, tx, ty)
        elif kind == "car": draw_car(im, tx, ty)
        elif kind == "music":
            draw_note(im, tx + 4, ty + 3, C("#ffe9ff")); draw_note(im, tx + 10, ty + 6, C("#ffd0f4"))
            P(im, tx + 3, ty + 3, C("#ffffff"))
        elif kind == "alien": draw_alien(im, tx, ty)
        else: draw_pad(im, tx, ty)
        # etiqueta pequeña debajo
        R(im, tx + 3, ty + 21, 14, 2, C("#ffffff" if i == sel else "#7d96bd"))
        if i == sel and (f % 6) < 4:
            P(im, tx + 17, ty + 1, C("#ffe07a")); P(im, tx + 18, ty + 1, C("#ffffff"))
    # fila inferior de iconos
    for i in range(11):
        c = C("#ffffff") if i == (f // 2) % 11 else C("#5f7ba8")
        R(im, 8 + i * 11, 71, 6, 2, c)
        if i in (2, 6, 9):
            R(im, 9 + i * 11, 68, 4, 3, c)
    # esquinas / marco
    for (px_, py_) in [(1, 1), (W - 2, 1), (1, H - 2), (W - 2, H - 2)]:
        P(im, px_, py_, C("#b9d4ff"))
    HL(im, 4, 1, W - 8, C("#3b5b8c")); HL(im, 4, H - 2, W - 8, C("#0a1220"))
    return im


# ================================================================= MÚSICA
def music_frame(f, n=12):
    im = new()
    vgrad(im, 0, H - 1, "#1b0f35", "#2d1550", dither=1)
    # halo rosado
    for y in range(H):
        for x in range(W):
            d = ((x - 38) ** 2 + (y - 44) ** 2) / (44 ** 2)
            if d < 1:
                r, g, b, a = im.getpixel((x, y))
                k = (1 - d) * 0.55
                P(im, x, y, (min(255, int(r + 90 * k)), min(255, int(g + 30 * k)), min(255, int(b + 110 * k)), 255))
    # tocadiscos / vinilo grande a la izquierda (centro 38,45, radio 27)
    cx, cy, Rr = 38, 45, 27
    lower = "moon" if False else None
    for y in range(cy - Rr - 3, cy + Rr + 4):
        for x in range(cx - Rr - 3, cx + Rr + 4):
            d = math.hypot(x - cx, y - cy)
            if d <= Rr:
                if d > Rr - 3:
                    P(im, x, y, C("#e9d8ff") if (x - cx) + (y - cy) < 0 else C("#5b3a86"))
                elif d > Rr - 9:
                    P(im, x, y, C("#15101f"))
                elif d > Rr - 12:
                    P(im, x, y, C("#231a33"))
                elif d > Rr - 16:
                    P(im, x, y, C("#16101f"))
                else:
                    P(im, x, y, C("#120d1a"))
            elif d <= Rr + 2:
                # surco exterior
                if (x + y) % 2 == 0:
                    P(im, x, y, C("#2a1c3e"))
    # surcos concéntricos
    for rad in (16, 19, 22, 25):
        for ang in range(0, 360, 4):
            a = math.radians(ang + (0 if rad < 24 else 2))
            P(im, int(round(cx + rad * math.cos(a))), int(round(cy + rad * math.sin(a))), C("#3d2c58") if (ang // 4) % 2 == 0 else C("#241a33"))
    # etiqueta central
    disc(im, cx, cy, 8, C("#ff8fbc")); disc(im, cx, cy, 6, C("#ffd0e2")); disc(im, cx, cy, 2, C("#fff8fc"))
    P(im, cx - 3, cy - 2, C("#ffffff"))
    # marcas que giran con el frame
    ang0 = f / n * math.tau
    for k in range(3):
        a = ang0 + k * 2.1
        for rr in (18, 20, 23):
            x = int(round(cx + rr * math.cos(a)))
            y = int(round(cy + rr * math.sin(a)))
            P(im, x, y, C("#c9b3ef") if k == 0 else C("#7e63b0"))
    # brazo del tocadiscos
    L(im, [(66, 20), (57, 28), (55, 34)], C("#cfd7e6")); P(im, 55, 35, C("#ffd76a")); R(im, 65, 17, 4, 5, C("#8f98aa"))
    # ecualizador de 18 barras a la derecha (x=76..146, y=26..72)
    cols = ["#ff6ebe", "#ff9edb", "#b7a6ff", "#7fd8ff", "#65f0d0", "#8ff0a2", "#ffe07a", "#ffb067", "#ff8c74", "#ff6ebe"]
    bars = 15
    base_y = 73
    for i in range(bars):
        bx = 78 + i * 4
        amp = 0.5 + 0.5 * math.sin(f * 0.9 + i * 0.78) * math.cos(f * 0.37 + i * 0.31)
        h = int(9 + 30 * amp)
        h = max(6, min(40, h))
        col = C(cols[(i + f // 3) % len(cols)])
        R(im, bx, base_y - h, 3, h, col)
        # segmentos
        for yy in range(base_y - h, base_y, 3):
            P(im, bx, yy, tuple(min(255, v + 60) for v in col[:3]) + (255,))
            P(im, bx + 1, yy + 1, tuple(int(v * 0.6) for v in col[:3]) + (255,))
        # tope iluminado
        HL(im, bx, base_y - h, 3, C("#ffffff"))
        P(im, bx + 1, base_y - h - 1, col)
    # línea base
    HL(im, 76, 74, 62, C("#7a5bb0")); HL(im, 76, 75, 62, C("#2e1b50"))
    # notas flotando
    for k, (nx, base) in enumerate([(86, 8), (104, 14), (124, 5), (142, 18)]):
        ny = base + ((f * 2 + k * 5) % 22)
        c = C(cols[(k * 3 + f // 2) % len(cols)])
        R(im, nx, ny, 2, 7, c); R(im, nx - 2, ny + 6, 4, 3, c); P(im, nx + 2, ny, c); P(im, nx + 3, ny + 1, c)
        P(im, nx - 2, ny + 6, tuple(min(255, v + 60) for v in c[:3]) + (255,))
    # corazoncito pulsante arriba derecha
    if (f // 2) % 3 != 0:
        hc = C("#ff5c86")
        for (dx, dy, ww) in [(0, 0, 3), (4, 0, 3), (0, 1, 7), (1, 2, 5), (2, 3, 3), (3, 4, 1)]:
            R(im, 134 + dx, 8 + dy, ww, 1, hc)
        P(im, 135, 9, C("#ffd0de"))
    # ondas de sonido arriba izquierda
    for k in range(3):
        if (f + k * 2) % 6 < 4:
            L(im, [(10 + k * 3, 8), (13 + k * 3, 11), (10 + k * 3, 14)], C("#b7a6ff"))
    # marco
    for (px_, py_) in [(1, 1), (W - 2, 1), (1, H - 2), (W - 2, H - 2)]:
        P(im, px_, py_, C("#e1c8ff"))
    HL(im, 4, 1, W - 8, C("#4b2f78")); HL(im, 4, H - 2, W - 8, C("#150b24"))
    return im


# ================================================================= COZY
def cozy_frame(f, n=12):
    im = new()
    # cielo atardecer con bandas
    vgrad(im, 0, 50, "#252a63", "#e38664", dither=1)
    vgrad(im, 50, 64, "#e38664", "#f6c98a", dither=1)
    # sol grande y halo
    disc(im, 104, 36, 15, C("#ffd58a")); disc(im, 104, 36, 11, C("#ffe7b0")); disc(im, 104, 36, 7, C("#fff6d8"))
    # estrellas tenues arriba
    rng = random.Random(5)
    for _ in range(22):
        x, y = rng.randint(2, W - 3), rng.randint(1, 22)
        if (x + y + f) % 5 != 0:
            P(im, x, y, C("#cfd6ff") if (x + y) % 3 else C("#ffffff"))
    # nubes pixeladas en varias capas
    for i, (cx0, cy0, sc) in enumerate([(18, 16, 1.0), (72, 12, 0.9), (128, 22, 0.8), (46, 30, 0.7)]):
        bx = int((cx0 + f * 1.3) % (W + 40)) - 20
        col = C("#f6c39e") if i % 2 == 0 else C("#ffe0b8")
        sh = C("#c77e86") if i % 2 == 0 else C("#e0a07e")
        for dx, dy, ww, hh in [(-12, 0, 26, 3), (-18, -2, 14, 3), (-6, -3, 16, 4), (4, -1, 14, 3), (-4, 2, 20, 2)]:
            R(im, bx + dx * sc, cy0 + dy * sc, ww * sc, hh, col)
        HL(im, bx - 4 * sc, cy0 + 3 * sc, 16 * sc, sh)
    # montañas lejanas
    for x in range(W):
        h = int(13 + 6 * math.sin(x * 0.045 + 0.4) + 3 * math.sin(x * 0.11))
        for y in range(54 - h, 55):
            P(im, x, y, C("#5d4a86"))
        h2 = int(8 + 4 * math.sin(x * 0.07 + 2.1))
        for y in range(58 - h2, 59):
            P(im, x, y, C("#3d356b"))
    # lago
    R(im, 0, 58, W, 20, C("#27305c"))
    for y in range(58, 76, 2):
        for x in range(0, W, 3):
            if (x + y + f) % 7 < 2:
                P(im, x, y, C("#3b4d82"))
    # reflejo del sol
    for k in range(8):
        ww = max(1, 7 - k // 2)
        R(im, 104 - ww + int(math.sin(f * 0.6 + k) * 1.2), 60 + k * 2, ww * 2, 1, C("#ffd58a") if k % 2 == 0 else C("#ffe9bd"))
    # orilla / prado
    for x in range(W):
        h = 2 + int(1.5 * math.sin(x * 0.12))
        for y in range(75 - h, H):
            P(im, x, y, C("#1c2c3a") if (x + y) % 2 else C("#182632"))
    HL(im, 0, 74, W, C("#3c665a"))
    # casita acogedora a la izquierda (x=24..58, y=48..74)
    hx, hy = 26, 48
    R(im, hx, hy + 10, 32, 18, C("#4a2f3a")); VL(im, hx, hy + 10, 18, C("#6e4a4a")); HL(im, hx + 1, hy + 10, 30, C("#7d5357"))
    # techo
    for k in range(9):
        R(im, hx + 16 - (k * 2), hy + 10 - k, (k + 1) * 4, 1, C("#a8553c") if k < 7 else C("#c96b4a"))
    HL(im, hx + 14, hy + 3, 4, C("#3b2a2a")); R(im, hx + 13, hy + 1, 5, 3, C("#6e4a4a"))
    # ventanas iluminadas
    for wx in (hx + 5, hx + 22):
        R(im, wx, hy + 15, 7, 7, C("#ffd27a")); R(im, wx + 1, hy + 16, 5, 5, C("#fff0b8"))
        P(im, wx + 3, hy + 15, C("#7a4a2a")); P(im, wx + 3, hy + 21, C("#7a4a2a")); P(im, wx + 5, hy + 18, C("#e8a24a"))
    # puerta
    R(im, hx + 14, hy + 18, 6, 10, C("#2a1c24")); P(im, hx + 18, hy + 23, C("#ffd27a"))
    # humo de chimenea
    for k in range(5):
        sy = hy + 1 - k * 3 - (f // 4) % 3
        sx = hx + 15 + int(round(math.sin((f + k) * 0.55) * 2)) + (k // 2)
        if sy > 2:
            P(im, sx, sy, C("#d9c7d6")); P(im, sx + 1, sy, C("#bfa9c0")); P(im, sx, sy - 1, C("#eadbe6"))
    # árboles pixelados alrededor
    for (tx, ty, sc) in [(8, 66, 1.0), (66, 68, 0.9), (140, 64, 1.1), (72, 60, 0.75)]:
        VL(im, tx, ty, int(8 * sc), C("#2b1e2c"))
        disc(im, tx, ty - int(4 * sc), int(6 * sc), C("#223e3f"))
        disc(im, tx - int(2 * sc), ty - int(6 * sc), int(4 * sc), C("#35625a"))
        P(im, tx - int(2 * sc), ty - int(8 * sc), C("#5b8f7a"))
    # pajaritos
    for i, bx in enumerate([(48 + f * 3) % 140, (86 + f * 3 + 24) % 140]):
        by = 16 + i * 9 + int(math.sin(f * 0.6 + i * 2))
        P(im, int(bx), by, C("#2a1c34")); P(im, int(bx) - 1, by - 1, C("#2a1c34")); P(im, int(bx) + 1, by - 1, C("#2a1c34"))
    # luciérnagas
    for k in range(5):
        fx = 12 + (k * 31 + f * 2) % 130
        fy = 58 + int(math.sin(f * 0.7 + k) * 4) + k % 3 * 3
        if (f + k) % 4 < 3:
            P(im, fx, fy, C("#fff0a0")); P(im, fx + 1, fy, C("#ffe07a"))
    # borde / marco
    HL(im, 0, 0, W, C("#3a2b52")); HL(im, 0, H - 1, W, C("#221726")); VL(im, 0, 0, H, C("#2e2246")); VL(im, W - 1, 0, H, C("#221726"))
    return im


# ================================================================= CODE (vibecoding)
CODE_COLORS = ["#7fb6ff", "#c792ea", "#c3e88d", "#f78c6c", "#89ddff", "#ffcb6b", "#d6deeb", "#82aaff"]


def code_line(im, x, y, seed, length, indent=0):
    rng = random.Random(seed)
    x += indent
    i = 0
    while i < length:
        w = rng.randint(2, 9)
        col = C(CODE_COLORS[rng.randint(0, len(CODE_COLORS) - 1)])
        if i + w > length:
            w = length - i
        R(im, x + i, y, w, 2, col)
        if w >= 5:
            P(im, x + i + 1, y + 1, tuple(min(255, v + 40) for v in col[:3]) + (255,))
        i += w + rng.randint(1, 2)


def code_frame(f, n=12):
    im = new()
    vgrad(im, 0, H - 1, "#0d1424", "#121d33", dither=0)
    # barra de título / pestañas
    R(im, 0, 0, W, 8, C("#0a111e")); HL(im, 0, 8, W, C("#1e3050"))
    for i, c in enumerate(["#ff6b6b", "#ffd166", "#65d98b"]):
        disc(im, 6 + i * 6, 4, 1.8, C(c))
    # pestañas
    R(im, 26, 1, 34, 7, C("#18263e")); R(im, 28, 3, 18, 2, C("#7fb6ff")); P(im, 50, 3, C("#c3e88d"))
    R(im, 62, 1, 28, 7, C("#111c30")); R(im, 64, 3, 16, 2, C("#8ba0c4"))
    R(im, 92, 1, 22, 7, C("#111c30")); R(im, 94, 3, 12, 2, C("#53657f"))
    # botón run a la derecha
    R(im, 134, 1, 19, 6, C("#1c5a48")); R(im, 137, 3, 5, 2, C("#8ff0b0")); P(im, 144, 3, C("#d7ffe6")); P(im, 144, 4, C("#d7ffe6"))
    # panel editor x=0..108, y=9..66
    R(im, 0, 9, 108, 58, C("#0e1728"))
    R(im, 0, 9, 17, 58, C("#0a111e"))
    # línea activa
    R(im, 0, 25 + (f // 3) % 5, 108, 5, C("#15243d"))
    # números de línea
    for i in range(11):
        y = 12 + i * 5
        R(im, 5, y, 8 if i < 9 else 5, 1, C("#3a4e6e") if i != (f // 3) % 9 else C("#7fb6ff"))
        P(im, 12, y, C("#3a4e6e"))
    # código con scroll suave: líneas se desplazan 1px según frame
    scroll_lines = 12
    for i in range(scroll_lines):
        seed = 100 + i * 7
        rng = random.Random(seed)
        base_y = 12 + i * 5 - (f % 5) // 2
        if base_y < 10 or base_y > 63:
            continue
        indent = rng.choice([0, 0, 3, 3, 6, 9])
        length = rng.choice([18, 24, 30, 36, 42, 48, 54, 26, 38])
        code_line(im, 18, base_y, seed + (f // 6), length, indent)
        # llaves / puntos destacados
        if rng.random() < 0.35:
            P(im, 18 + indent + length + 2, base_y, C("#c792ea"))
    # línea siendo escrita (cursor parpadeante)
    cy = 12 + ((f // 3) % 8) * 5
    typed = 6 + (f % 6) * 4
    code_line(im, 18, cy, 500 + (f // 3), min(typed, 46), 6)
    if f % 2 == 0:
        VL(im, 18 + 6 + min(typed, 46) + 1, cy - 1, 4, C("#ffffff"))
    # minimapa a la derecha del editor
    for i in range(12):
        yy = 12 + i * 4
        rng = random.Random(300 + i)
        ww = rng.randint(3, 12)
        R(im, 99, yy, ww, 1, C(CODE_COLORS[i % len(CODE_COLORS)]))
    # ---------- panel de vista previa x=112..155, y=11..50
    px_, py_, pw, ph = 112, 12, 40, 32
    R(im, px_ - 1, py_ - 1, pw + 2, ph + 2, C("#25395c"))
    R(im, px_, py_, pw, ph, C("#203150"))
    # mini escena: cielo, luna, casita, colina
    vgrad_w = pw
    for y in range(ph):
        t = y / ph
        col = (int(40 + 50 * t), int(60 + 30 * t), int(120 + 30 * t), 255)
        R(im, px_, py_ + y, pw, 1, col)
    disc(im, px_ + 30, py_ + 8, 5, C("#ffe7a8")); disc(im, px_ + 31, py_ + 7, 4, C("#203150"))
    for k in range(10):
        P(im, px_ + 3 + k * 4, py_ + 4 + (k * 7) % 11, C("#e8f0ff"))
    R(im, px_ + 6, py_ + 21, 14, 8, C("#e8d8c0")); L(im, [(px_ + 4, 21), (px_ + 13, 15), (px_ + 22, 21)], C("#c96b4a"))
    R(im, px_ + 11, py_ + 23, 3, 3, C("#ffd27a")); R(im, px_ + 16, py_ + 23, 3, 3, C("#ffd27a"))
    R(im, px_ + 0, py_ + 28, pw, 4, C("#1e4a3f"))
    # lluvia de estrellitas de la IA sobre el preview
    for k in range(3):
        sx = px_ + 5 + ((f * 3 + k * 13) % 30)
        sy = py_ + 2 + (k * 10 + f) % 12
        if (f + k) % 3 == 0:
            P(im, sx, sy, C("#fff3b0")); P(im, sx + 1, sy, C("#ffe07a")); P(im, sx, sy + 1, C("#ffe07a")); P(im, sx - 1, sy, C("#ffe07a")); P(im, sx, sy - 1, C("#ffe07a"))
    # barra de estado debajo del preview
    R(im, px_, py_ + ph + 3, pw, 4, C("#122036"))
    R(im, px_ + 2, py_ + ph + 4, 12 + (f * 2) % 20, 2, C("#5fe0c0"))
    # ---------- terminal x=0..155, y=66..84
    R(im, 0, 66, W, 18, C("#080f1b")); HL(im, 0, 66, W, C("#1b2c49"))
    R(im, 16, 67, 26, 6, C("#0d1728")); R(im, 19, 69, 14, 2, C("#8ba0c4"))  # pestaña terminal
    # salida de terminal
    R(im, 4, 72, 6, 2, C("#5fe0c0")); R(im, 12, 72, 26 + (f % 5) * 4, 2, C("#b7c7e2"))
    R(im, 4, 76, 5, 2, C("#ffd166")); R(im, 11, 76, 18 + (f % 4) * 5, 2, C("#7fb6ff"))
    R(im, 4, 80, 8, 2, C("#65d98b")); R(im, 14, 80, 20, 2, C("#3d5a44")); P(im, 36, 80, C("#8ff0b0"))
    # cursor de terminal parpadeante
    if f % 2 == 0:
        R(im, 128, 79, 4, 3, C("#c3e88d"))
    # mini icono de sincronización
    P(im, 148, 5, C("#5fe0c0")); P(im, 149, 5, C("#5fe0c0")); P(im, 147, 6, C("#5fe0c0")); P(im, 150, 6, C("#5fe0c0")); P(im, 148, 7, C("#5fe0c0")); P(im, 149, 7, C("#5fe0c0"))
    # marco
    for (px2, py2) in [(1, 1), (W - 2, 1), (1, H - 2), (W - 2, H - 2)]:
        P(im, px2, py2, C("#6f9be0"))
    HL(im, 4, 1, W - 8, C("#1c2c4a")); HL(im, 4, H - 2, W - 8, C("#060a12"))
    return im


MODES = [("game", game_frame, 16), ("tele", tele_frame, 16), ("music", music_frame, 12), ("cozy", cozy_frame, 12), ("code", code_frame, 12)]


def main():
    for mode, fn, n in MODES:
        for f in range(n):
            fn(f, n).convert("RGB").save(OUT / f"tv_{mode}_{f:02d}.png")
        print(f"✓ tv_{mode}_00..{n - 1:02d}.png  ({W}×{H} px = 78×42 pt a 0.5 pt/px)")
    print("TV pixel-art lista")


if __name__ == "__main__":
    main()
