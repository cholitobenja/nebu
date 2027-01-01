#!/usr/bin/env python3
"""Genera las animaciones propias del lugarcito de Nebu (rejilla 36×36, 396×396, fondo transparente).

Salen en ~/skydive/nebu/:
  nebu_lugarcito_agarrado.gif  (loop)   Nebu agarrado en la mano: carita sorprendida, patitas colgando
  nebu_lugarcito_jugar.gif     (loop)   Nebu jugando a la Play con control
  nebu_lugarcito_tele.gif      (loop)   Nebu mirando tele con control remoto
  nebu_lugarcito_descanso.gif  (loop)   Nebu descansando con ojitos cerrados y suspiro
  nebu_lugarcito_apagar.gif    (once)   Nebu estira la mano y apaga la luz (bombilla on→off)
  nebu_lugarcito_prender.gif   (once)   Nebu estira la mano y prende la luz (bombilla off→on)
  nebu_lugarcito_saludo.gif    (once)   Nebu despierta y saluda con la manito

Reutiliza el alien gris real y el escritor GIF de extract-nebu-extras.py.
"""
import importlib.util
import math
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
NEBU = ROOT / "nebu"

SPEC = importlib.util.spec_from_file_location("nebu_gen", ROOT / "scripts" / "extract-nebu-extras.py")
GEN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GEN)

CELL = GEN.CELL
blank, put, rect, draw_map, draw_alien, write_gif = GEN.blank, GEN.put, GEN.rect, GEN.draw_map, GEN.draw_alien, GEN.write_gif
ALIEN_CELLS = GEN.ALIEN_CELLS
G, GD, INK, W, SOFTW = GEN.G, GEN.GD, GEN.INK, GEN.W, GEN.SOFTW
PINK, LPINK, RED, ORANGE, AMBER, YELLOW, GOLD = GEN.PINK, GEN.LPINK, GEN.RED, GEN.ORANGE, GEN.AMBER, GEN.YELLOW, GEN.GOLD
GREEN, TEAL, CYAN, LCYAN, BLUE, DBLUE, PURPLE, DPURPLE, LILAC = GEN.GREEN, GEN.TEAL, GEN.CYAN, GEN.LCYAN, GEN.BLUE, GEN.DBLUE, GEN.PURPLE, GEN.DPURPLE, GEN.LILAC
SLATE, CREAM, PEACH, BROWN = GEN.SLATE, GEN.CREAM, GEN.PEACH, GEN.BROWN
ZCHAR, ZCHAR_S, SPARK, SPARK_S, STAR4 = GEN.ZCHAR, GEN.ZCHAR_S, GEN.SPARK, GEN.SPARK_S, GEN.STAR4

# colores propios del lugarcito
PAD = (43, 49, 56)       # control gris oscuro
PAD_INK = (24, 28, 33)
PAD_LIGHT = (154, 166, 176)
BISCUIT = (232, 200, 150)
ROSE = (226, 128, 106)

PAL = {"G": G, "d": GD, "K": INK, "W": W, "s": SOFTW, "P": PINK, "P2": ROSE}

# Filas 22-24 del rostro (se pintan encima del alien base). x=13..22 / 12..23 / 12..23.
FACES = {
    "open":      ("GsWKGGWKsG", "GGsKKGGKKsGG", "GGGGGKKGGGGG"),
    "closed":    ("GKKGGGGKKG", "GPGGGGGGGGPG", "GGGGGKKGGGGG"),
    "sleep":     ("GKKGGGGKKG", "GPGGGGGGGGPG", "GGGGGGGGGGGG"),
    "surprised": ("GWWKGGKWWG", "GPWWGGGGWWPG", "GGGGGKKGGGGG"),
    "happy":     ("GGKGGGGKGG", "GPKGKGGKGKPG", "GGGGGKKGGGGG"),
    "focus":     ("GWKKGGKKWG", "GGWKKGGKKWGG", "GGGGGKKGGGGG"),
}


def paint_face(g, dx, dy, kind):
    r22, r23, r24 = FACES[kind]
    for i, ch in enumerate(r22):
        put(g, 13 + i + dx, 22 + dy, PAL[ch])
    for i, ch in enumerate(r23):
        put(g, 12 + i + dx, 23 + dy, PAL[ch])
    for i, ch in enumerate(r24):
        put(g, 12 + i + dx, 24 + dy, PAL[ch])


def draw_body(g, dx=0, dy=0, frame=0, face="open", legs=True, top_rows=99):
    """Dibuja el alien base; si legs=False omite las patitas (26-28) para dibujarlas aparte."""
    for (x, y, c) in ALIEN_CELLS[frame % len(ALIEN_CELLS)]:
        if not legs and y >= 26:
            continue
        if y > top_rows:
            continue
        put(g, x + dx, y + dy, c)
    paint_face(g, dx, dy, face)


def draw_legs_base(g, dx=0, dy=0):
    # patitas cortas estándar (por si se omite el cuerpo inferior)
    for (lx0, lx1, bottom) in [(15, 16, 28), (19, 20, 28)]:
        for y in range(26, bottom + 1):
            put(g, lx0 + dx, y + dy, G)
            put(g, lx1 + dx, y + dy, G)


def draw_arm(g, side, dx, dy, length=2, up=0):
    """Bracito gris de cuadritos. side=-1 izquierda, +1 derecha."""
    if side < 0:
        for k in range(length):
            put(g, 11 - k + dx, 24 - up + dy, G)
            put(g, 11 - k + dx, 25 - up + dy, GD if k == 0 else G)
    else:
        for k in range(length):
            put(g, 24 + k + dx, 24 - up + dy, G)
            put(g, 24 + k + dx, 25 - up + dy, GD if k == 0 else G)


# ================================================================ 1. agarrado
def anim_agarrado():
    frames, durs = [], []
    n = 12
    for i in range(n):
        g = blank()
        dx = [0, 0, 1, 1, 0, 0, -1, -1][i % 8]
        dy = -1 if i in (3, 7, 11) else 0
        draw_body(g, dx, dy, 0, face="surprised", legs=False)
        # bracitos abiertos / remando
        wig = [0, 1, 0, -1][i % 4]
        for side in (-1, 1):
            ex = (11 if side < 0 else 24) + dx
            ey = 22 - (1 if (i + (0 if side < 0 else 2)) % 4 < 2 else 0) + dy
            put(g, ex - 1 if side < 0 else ex + 1, ey, G)
            put(g, ex - 2 if side < 0 else ex + 2, ey + (1 if wig >= 0 else 0), G)
            put(g, ex - 2 if side < 0 else ex + 2, ey + 1 + (1 if wig >= 0 else 0), GD)
        # patitas colgando y balanceándose
        swing = [0, 1, 1, 0, -1, -1][i % 6]
        ll = 3 if (i % 4) < 2 else 2
        rl = 2 if (i % 4) < 2 else 3
        for (lx, ln, sw) in [(15, ll, swing), (19, rl, -swing)]:
            for k in range(ln):
                put(g, lx + dx + (sw if k >= 1 else 0), 26 + k + dy, G if k < ln - 1 else GD)
                put(g, lx + 1 + dx + (sw if k >= 1 else 0), 26 + k + dy, G if k == 0 else GD)
        # gotita de sudor y signo de exclamación
        sx = 8 + (i % 2)
        put(g, sx, 14 + (i % 3), LCYAN)
        put(g, sx + 1, 15 + (i % 3), CYAN)
        if i % 4 in (0, 1, 2):
            draw_map(g, 27, 11 + (i % 2), GEN.BANG, {"Y": YELLOW})
        frames.append(g)
        durs.append(80)
    return frames, durs


# ================================================================ 2. jugar a la Play
def draw_controller(g, dx, dy, press=None, lift=0):
    """Control estilo DualSense en bloques, centrado bajo la carita de Nebu."""
    x0, y0 = 14 + dx, 25 + dy - lift
    # cuerpo
    for x in range(15, 21):
        put(g, x + dx, y0, PAD)
    for x in range(14, 22):
        put(g, x + dx, y0 + 1, PAD)
    for x in range(13, 23):
        put(g, x + dx, y0 + 2, PAD)
    put(g, 13 + dx, y0 + 3, PAD); put(g, 14 + dx, y0 + 3, PAD); put(g, 21 + dx, y0 + 3, PAD); put(g, 22 + dx, y0 + 3, PAD)
    put(g, 13 + dx, y0 + 4, PAD_INK); put(g, 14 + dx, y0 + 4, PAD); put(g, 21 + dx, y0 + 4, PAD); put(g, 22 + dx, y0 + 4, PAD_INK)
    # cruceta y botones
    dpad = PAD_LIGHT if press in ("left", "up") else (110, 122, 133)
    put(g, 15 + dx, y0 + 1, dpad); put(g, 16 + dx, y0 + 1, PAD_LIGHT); put(g, 15 + dx, y0 + 2, PAD_LIGHT)
    c_red = RED if press == "red" else (150, 70, 78)
    c_yel = YELLOW if press == "yellow" else (160, 130, 70)
    c_grn = GREEN if press == "green" else (70, 140, 95)
    c_blu = CYAN if press == "blue" else (70, 120, 150)
    put(g, 19 + dx, y0 + 1, c_red); put(g, 20 + dx, y0 + 2, c_yel)
    put(g, 19 + dx, y0 + 2, c_grn); put(g, 18 + dx, y0 + 2, c_blu)
    put(g, 17 + dx, y0 + 1, PAD_INK); put(g, 18 + dx, y0 + 1, PAD_INK)  # touchpad oscuro
    # manitos grises agarrando el control
    put(g, 12 + dx, y0 + 1, G); put(g, 12 + dx, y0 + 2, GD)
    put(g, 23 + dx, y0 + 1, G); put(g, 23 + dx, y0 + 2, GD)


def anim_jugar():
    frames, durs = [], []
    n = 24
    presses = ["left", "red", "blue", "green", "yellow", "left", "blue", "red"]
    for i in range(n):
        g = blank()
        if 16 <= i <= 21:
            # mini celebración: saltito con control en alto
            k = i - 16
            dy = [-2, -2, -1, 0, 0, 0][k]
            dx = [0, 1, 0, -1, 0, 0][k]
            draw_body(g, dx, dy, 1, face="happy", legs=False)
            draw_controller(g, dx, dy, press=None, lift=1 if k < 3 else 0)
            if k in (0, 1, 2):
                draw_map(g, 26, 13 - k, STAR4, {"Y": YELLOW})
                draw_map(g, 6, 16 - k, SPARK_S, {"W": AMBER, "Y": GOLD})
            if k in (1, 2, 3):
                draw_map(g, 9, 10, GEN.HEART_SMALL, {"R": RED})
        else:
            ph = i % 8
            press = presses[ph % len(presses)]
            dy = -1 if ph in (2, 5) else 0
            dx = 1 if ph in (3, 4) else (-1 if ph == 7 else 0)
            draw_body(g, dx, dy, 0 if ph % 2 == 0 else 1, face="focus", legs=False)
            draw_controller(g, dx, dy, press=press, lift=0)
            # destello del botón pulsado
            if press == "red":
                put(g, 19 + dx, 25 + dy, YELLOW)
            elif press == "yellow":
                put(g, 20 + dx, 26 + dy, GOLD)
            elif press == "green":
                put(g, 19 + dx, 26 + dy, YELLOW)
            elif press == "blue":
                put(g, 18 + dx, 26 + dy, CYAN)
            elif press == "left":
                put(g, 15 + dx, 25 + dy, AMBER)
            # brillo de pantalla en los cachetes
            if ph in (1, 6):
                put(g, 12 + dx, 23 + dy, LCYAN)
                put(g, 23 + dx, 23 + dy, LCYAN)
            # notita musical ocasional
            if ph == 4:
                put(g, 27, 16, CYAN); put(g, 27, 15, CYAN); put(g, 28, 14, CYAN); put(g, 28, 13, CYAN)
        frames.append(g)
        durs.append(100)
    return frames, durs


# ================================================================ 3. mirando tele
def anim_tele():
    frames, durs = [], []
    n = 24
    for i in range(n):
        g = blank()
        ph = i % 12
        dy = 1 if (i // 6) % 2 else 0
        dx = [0, 0, 1, 1, 0, 0, -1, 0][i % 8] if ph not in (8, 9) else 0
        blink = ph in (5, 6) or i in (19, 20)
        laugh = 15 <= i <= 17
        face = "happy" if laugh else ("closed" if blink else "open")
        draw_body(g, dx, dy, 1 if ph in (0, 1, 2) else 0, face=face)
        # control remoto en la manito derecha
        draw_arm(g, 1, dx, dy, length=2, up=1)
        rx, ry = 25 + dx, 22 + dy
        put(g, rx, ry, PAD); put(g, rx, ry + 1, PAD); put(g, rx, ry + 2, PAD_INK)
        put(g, rx + 1, ry, PAD); put(g, rx + 1, ry + 1, PAD_INK)
        put(g, rx, ry, RED if ph in (2, 3) else PAD_LIGHT)
        # reflejito azul de la tele
        if ph in (1, 2, 3, 4):
            put(g, 12 + dx, 21 + dy, LCYAN)
        # risita
        if laugh and ph in (3, 4):
            put(g, 8, 15, LCYAN); put(g, 7, 14, LCYAN)
        frames.append(g)
        durs.append(110)
    return frames, durs


# ================================================================ 4. descansando
def anim_descanso():
    frames, durs = [], []
    n = 24
    for i in range(n):
        g = blank()
        breath = 1 if (i // 8) % 2 else 0
        dy = breath
        # se acomoda bajito, ojitos cerrados, carita feliz
        draw_body(g, 0, dy, 1 if (i // 8) % 2 else 0, face="sleep")
        # manitos relajadas
        put(g, 11, 24 + dy, GD); put(g, 24, 24 + dy, GD)
        # suspiro de contento cada 24 frames
        if 6 <= i <= 13:
            k = i - 6
            sx = 25 + k // 2
            sy = 20 - k
            put(g, sx, sy, SOFTW if k < 3 else LCYAN)
            if k < 4:
                put(g, sx + 1, sy, SOFTW)
        # chispita de calma
        if i in (2, 3, 4):
            draw_map(g, 8, 13, SPARK_S, {"W": LCYAN, "Y": GOLD})
        frames.append(g)
        durs.append(130)
    return frames, durs


# ================================================================ 5-6. apagar / prender luz
BULB_ON = [
    "..YYY..",
    ".YGGGY.",
    "YGWGWGY",
    "YGGGGGY",
    "YGWGWGY",
    ".YGGGY.",
    "..YYY..",
    "..ddd..",
    "..dDd..",
]
BULB_OFF = [
    "..sss..",
    ".sgggs.",
    "sgWgWgs",
    "sgggggs",
    "sgWgWgs",
    ".sgggs.",
    "..sss..",
    "..ddd..",
    "..dDd..",
]
RAYS = [(0, 3, 1), (0, 3, 5), (1, 3, 0), (1, 3, 6), (6, 3, 1), (6, 3, 5), (7, 3, 0), (7, 3, 6)]


def draw_bulb(g, on, dx=0, dy=0):
    rows = BULB_ON if on else BULB_OFF
    pal = {"Y": YELLOW, "G": GOLD, "s": SLATE, "g": (203, 213, 225), "W": CREAM if on else GD, "d": GD, "D": INK}
    draw_map(g, 27 + dx, 5 + dy, rows, pal)
    if on:
        for (rx, ry, c) in [(27, 5, AMBER), (33, 5, AMBER), (26, 7, YELLOW), (34, 7, YELLOW), (28, 2, YELLOW), (31, 2, YELLOW), (30, 1, GOLD)]:
            put(g, rx + dx, ry + dy, c)


def anim_luz(turn_on):
    frames, durs = [], []
    n = 16
    for i in range(n):
        g = blank()
        # 0-2 anticipa, 3-6 estira el brazo, 6 clic, 7-10 recoge, 11-15 se acomoda
        if i <= 2:
            dx = 0
            reach = 1 + i
            face = "focus"
        elif i <= 6:
            dx = 1
            reach = 4 + (i - 3)
            face = "focus"
        elif i <= 10:
            dx = 1
            reach = max(2, 7 - (i - 7))
            face = "focus" if i <= 8 else "happy"
        else:
            dx = 0
            reach = 1
            face = "happy" if i >= 12 else "open"
        dy = 0
        draw_body(g, dx, dy, 1 if i >= 9 else 0, face=face)
        # brazo derecho estirado hacia el interruptor
        for k in range(reach):
            y = 23 - (1 if k >= 3 else 0)
            put(g, 24 + dx + k, y, G)
            if k < 2:
                put(g, 24 + dx + k, y + 1, GD)
        # mano/dedo
        tipx, tipy = 24 + dx + reach - 1, 23 - (1 if reach > 3 else 0)
        put(g, tipx, tipy - (1 if reach >= 5 else 0), G)
        # bombilla: cambia en el clic (i == 6)
        lit_now = (not turn_on) if i < 6 else turn_on
        draw_bulb(g, on=lit_now)
        # chispita del clic
        if i in (5, 6, 7):
            draw_map(g, min(31, tipx + 1), 9 if i == 6 else 10, SPARK_S, {"W": AMBER, "Y": YELLOW})
            put(g, tipx + 2, tipy, YELLOW)
            put(g, tipx + 1, tipy - 1, AMBER)
        # al final, carita de contento con chispita
        if i in (13, 14) and turn_on:
            draw_map(g, 7, 14, SPARK_S, {"W": LCYAN, "Y": GOLD})
        frames.append(g)
        durs.append(80)
    return frames, durs


# ================================================================ 7. saludo al despertar
def anim_saludo():
    frames, durs = [], []
    n = 12
    for i in range(n):
        g = blank()
        if i <= 1:
            dy = 1
            face = "sleep"
            wave = 0
        elif i <= 8:
            dy = -1 if i in (4, 5) else 0
            face = "happy"
            wave = [0, 1, 2, 1, 0, -1][(i - 2) % 6]
        else:
            dy = 0
            face = "happy"
            wave = 0
        draw_body(g, 0, dy, 1 if i in (2, 3) else 0, face=face)
        # manito derecha levantada saludando
        if 2 <= i <= 9:
            ax = 24
            ay = 18 + (1 if wave < 0 else 0) + dy
            for k in range(3):
                put(g, ax + (1 if k == 0 else 0) + (1 if (wave > 0 and k == 2) else 0), ay + k, G if k < 2 else GD)
            put(g, ax + (wave if wave >= 0 else 0), ay - 1, G)
            put(g, ax + 1 + (wave if wave > 0 else 0), ay - 1, G)
        if i in (3, 4, 5):
            draw_map(g, 28, 11, SPARK_S, {"W": AMBER, "Y": YELLOW})
            put(g, 7, 14, LCYAN)
        if 5 <= i <= 8:
            draw_map(g, 6, 12, GEN.HEART_SMALL, {"R": RED})
        frames.append(g)
        durs.append(80)
    return frames, durs



# ================================================================ 8-10. MacBook: agarrar, vibecoding, dejar
SILVER_L = (238, 243, 248)
SILVER = (196, 206, 218)
SILVER_D = (138, 150, 164)
SILVER_DD = (84, 94, 108)
BEZEL = (22, 28, 38)
SCREEN_BG = (10, 22, 38)
C_CYAN = (110, 225, 255)
C_PURP = (196, 146, 255)
C_GREEN = (146, 236, 156)
C_YEL = (255, 224, 120)
C_PINK = (255, 156, 206)
C_GLOW = (150, 230, 255)


def draw_closed_laptop(g, x, y):
    """MacBook cerrado en la mano: 7×4 celdas."""
    for i in range(7):
        put(g, x + i, y, SILVER_L)
    for yy in range(1, 3):
        for i in range(7):
            put(g, x + i, y + yy, SILVER if i in (0, 6) else (214, 222, 232))
    for i in range(7):
        put(g, x + i, y + 3, SILVER_DD if i in (0, 6) else SILVER_D)
    put(g, x + 1, y, (255, 255, 255))
    put(g, x + 3, y + 1, (140, 216, 255)); put(g, x + 4, y + 1, C_GLOW)
    put(g, x + 3, y + 2, SILVER_D)


def draw_open_laptop(g, dx, dy, f):
    """MacBook abierto sobre las piernas de Nebu (pantalla hacia nosotros con código)."""
    x0, x1 = 11 + dx, 25 + dx
    y0 = 23 + dy
    # bisel / tapa
    for yy in range(y0, y0 + 5):
        for xx in range(x0, x1 + 1):
            put(g, xx, yy, BEZEL if (xx not in (x0, x1) and yy not in (y0,)) else SILVER)
    # esquinas plateadas
    put(g, x0, y0, SILVER_L); put(g, x1, y0, SILVER_L)
    # pantalla
    for yy in range(y0 + 1, y0 + 5):
        for xx in range(x0 + 1, x1):
            put(g, xx, yy, SCREEN_BG)
    # lineas de código animadas (3 filas)
    rows = [y0 + 1, y0 + 2, y0 + 3, y0 + 4]
    patterns = [
        [(0, 2, C_CYAN), (4, 6, C_PURP), (8, 10, C_GLOW), (12, 12, C_YEL)],
        [(1, 3, C_YEL), (5, 8, C_GREEN), (10, 11, C_PURP)],
        [(0, 1, C_PURP), (3, 6, C_CYAN), (8, 11, C_PINK)],
        [(2, 4, C_GLOW), (6, 7, C_YEL), (10, 12, C_GREEN)],
    ]
    for r, yy in enumerate(rows):
        shift = (f // 2 + r) % 3
        pat = patterns[(r + f // 4) % len(patterns)]
        for (a, b, c) in pat:
            for col in range(a, b + 1):
                xx = x0 + 1 + ((col + shift) % 12)
                put(g, xx, yy, c)
        # margen de números de línea
        put(g, x0 + 1, yy, (84, 110, 144))
    # cursor parpadeante
    if (f // 2) % 2 == 0:
        put(g, x1 - 2, y0 + 4, (255, 255, 255)); put(g, x1 - 2, y0 + 3, C_GLOW)
    # bisagra / base plateada
    for xx in range(x0 - 1, x1 + 2):
        put(g, xx, y0 + 5, SILVER_L if xx % 2 == 0 else SILVER)
    for xx in range(x0 - 1, x1 + 2):
        put(g, xx, y0 + 6, SILVER_D)
    # teclas insinuadas
    for xx in range(x0 + 1, x1, 2):
        put(g, xx, y0 + 5, SILVER_D)
    # resplandor de pantalla en los bordes
    put(g, x0 - 1, y0 + 2, C_GLOW) if ((f // 3) % 2 == 0) else None
    put(g, x1 + 1, y0 + 3, C_PINK) if ((f // 3) % 2 == 1) else None
    # manitos/brazos en el teclado
    tap = 1 if (f // 2) % 2 == 0 else 0
    put(g, x0 - 2, y0 + 5 - tap, G); put(g, x0 - 1, y0 + 5, G); put(g, x0 - 2, y0 + 6 - tap, GD)
    put(g, x1 + 2, y0 + 5 - (1 - tap), G); put(g, x1 + 1, y0 + 5, G); put(g, x1 + 2, y0 + 6 - (1 - tap), GD)


def draw_vibe_pose(g, f):
    dy = 1 if (f // 6) % 2 else 0
    draw_body(g, 0, dy, 1 if (f // 6) % 2 else 0, face="focus", legs=True)
    # reflejito azul de la pantalla en las mejillas
    put(g, 12, 23 + dy, C_GLOW)
    put(g, 23, 23 + dy, C_GLOW)
    if (f // 4) % 2 == 0:
        put(g, 14, 22 + dy, (210, 240, 255))
    # chispitas de código/IA
    if f % 6 in (0, 1, 2):
        put(g, 8, 17 + dy, C_GLOW); put(g, 7, 16 + dy, C_YEL)
    if f % 8 in (3, 4):
        put(g, 27, 20 + dy, C_PURP); put(g, 28, 19 + dy, C_GLOW)
    draw_open_laptop(g, 0, dy, f)


def anim_compu_tomar():
    frames, durs = [], []
    n = 16
    for i in range(n):
        g = blank()
        if i <= 2:
            # mira a la derecha y estira el brazo
            dx = -1 if i == 2 else 0
            draw_body(g, dx, 0, 0 if i % 2 == 0 else 1, face="focus", legs=True)
            put(g, 12, 23, C_GLOW); put(g, 23, 23, C_GLOW)
            reach = 1 + i * 2
            for k in range(reach):
                put(g, 24 + dx + k, 24, G)
                put(g, 24 + dx + k, 25, GD if k == 0 else G)
            put(g, 24 + dx + reach, 23, G)
        elif i <= 6:
            # agarra el MacBook cerrado y lo atrae
            k = i - 3
            dx = 1 if k >= 1 else 0
            draw_body(g, dx, 0, 1, face="focus", legs=True)
            put(g, 12 + dx, 23, C_GLOW); put(g, 23 + dx, 23, C_GLOW)
            lx = 28 - k * 2
            ly = 24
            draw_closed_laptop(g, lx, ly)
            # brazo conectando
            for xx in range(23 + dx, lx):
                put(g, xx, 25, G); put(g, xx, 26, GD)
            if k in (2, 3):
                draw_map(g, 30, 17, SPARK_S, {"W": AMBER, "Y": YELLOW})
        elif i <= 10:
            # lo lleva al centro y lo abre
            k = i - 7
            dx = 1 if k == 0 else 0
            dy = 0
            draw_body(g, dx, dy, 1, face="focus", legs=True)
            put(g, 12 + dx, 23, C_GLOW); put(g, 23 + dx, 23, C_GLOW)
            if k <= 1:
                lx = 22 - k * 3
                if k == 0:
                    draw_closed_laptop(g, 22, 24)
                else:
                    # entreabierto: tapa de pie
                    for yy in range(22, 25):
                        for xx in range(17, 24):
                            put(g, xx, yy, BEZEL if yy > 22 else SILVER)
                    for xx in range(15, 25):
                        put(g, xx, 26, SILVER_L if xx % 2 else SILVER)
                        put(g, xx, 27, SILVER_D)
                    put(g, 18, 23, C_GLOW); put(g, 20, 23, C_PURP); put(g, 22, 23, C_CYAN)
            else:
                draw_open_laptop(g, 0, 0, k)
            if k in (2, 3):
                draw_map(g, 27, 16, SPARK_S, {"W": AMBER, "Y": YELLOW})
                put(g, 8, 19, C_GLOW)
        else:
            # ya trabajando (misma pose que el loop)
            wf = 0 if i == 15 else (i - 11)
            draw_vibe_pose(g, wf)
            if i == 11:
                draw_map(g, 28, 16, STAR4, {"Y": YELLOW})
                draw_map(g, 7, 17, SPARK_S, {"W": AMBER, "Y": GOLD})
        frames.append(g)
        durs.append(80)
    return frames, durs


def anim_vibecoding():
    frames, durs = [], []
    n = 24
    for i in range(n):
        g = blank()
        # mini celebración/idea a mitad del ciclo (guardado listo)
        if 16 <= i <= 19:
            k = i - 16
            dy = -1 if k in (0, 1) else 0
            draw_body(g, 0, dy, 1, face="happy", legs=True)
            put(g, 12, 23 + dy, C_GLOW); put(g, 23, 23 + dy, C_GLOW)
            draw_open_laptop(g, 0, dy, i)
            if k in (0, 1, 2):
                draw_map(g, 26, 15 - k // 2, SPARK_S, {"W": AMBER, "Y": GOLD})
                put(g, 8, 18 - k, C_GLOW); put(g, 7, 17 - k, C_YEL)
            if k in (1, 2):
                draw_map(g, 8, 14, GEN.HEART_SMALL, {"R": RED})
        else:
            draw_vibe_pose(g, i)
        frames.append(g)
        durs.append(100)
    return frames, durs


def anim_compu_dejar():
    frames, durs = [], []
    n = 12
    for i in range(n):
        g = blank()
        if i <= 1:
            draw_vibe_pose(g, 20 + i)
        elif i <= 4:
            # cierra la tapa
            k = i - 2
            draw_body(g, 0, 0, 0, face="focus", legs=True)
            put(g, 12, 23, C_GLOW); put(g, 23, 23, C_GLOW)
            draw_closed_laptop(g, 15 + k * 3, 24)
            for xx in range(23, 15 + k * 3):
                put(g, xx, 25, G); put(g, xx, 26, GD)
        elif i <= 8:
            # lo deja a la derecha
            k = i - 5
            draw_body(g, 1, 0, 1, face="focus", legs=True)
            lx = 24 + k * 2
            if lx <= 29:
                draw_closed_laptop(g, lx, 24)
                for xx in range(24, lx):
                    put(g, xx, 25, G); put(g, xx, 26, GD)
        else:
            # brazo de vuelta, tranquilo
            dx = 1 if i == 9 else 0
            draw_body(g, dx, 0, 0, face="open" if i < 11 else "happy", legs=True)
            if i >= 10:
                put(g, 12, 23, C_GLOW); put(g, 23, 23, C_GLOW)
            if i == 10:
                draw_map(g, 27, 17, SPARK_S, {"W": AMBER, "Y": GOLD})
        frames.append(g)
        durs.append(80)
    return frames, durs



# ================================================================ 11. dormir en el sillón (sin almohada que tape la ballena)
def anim_dormir_lugar():
    frames, durs = [], []
    n = 24
    cap = ["..WWW..", ".BBBB..", "BBBBB..", ".BB....", "..BB...", "...W..."]
    for i in range(n):
        g = blank()
        dy = 1 if (i // 6) % 2 else 0
        yawn = 4 <= i % 12 <= 7
        draw_body(g, 0, dy, 1 if (yawn or i % 8 < 3) else 0, face="open" if yawn else "sleep")
        # gorro de dormir con pompón
        draw_map(g, 15, 13 + dy, cap, {"W": LCYAN, "B": BLUE})
        put(g, 18, 12 + dy, LILAC)
        # pijama: cuello y botones
        rect(g, 13, 25 + dy, 22, 26 + dy, DBLUE)
        put(g, 16, 25 + dy, YELLOW); put(g, 19, 25 + dy, YELLOW)
        # manitos relax
        put(g, 11, 24 + dy, GD); put(g, 24, 24 + dy, GD)
        # Zzz subiendo a la derecha
        if i >= 4:
            for k, (zx, zy) in enumerate([(28, 17), (30, 11), (31, 5)]):
                if ((i + k * 5) % 12) < 9:
                    draw_map(g, zx, zy - (i // 4) % 2, ZCHAR_S if k == 0 else ZCHAR, {"Z": LCYAN})
        if i in (2, 3, 4):
            draw_map(g, 7, 16, SPARK_S, {"W": LCYAN, "Y": GOLD})
        frames.append(g)
        durs.append(110)
    return frames, durs


ANIMS = [
    ("nebu_lugarcito_agarrado.gif", anim_agarrado, "agarrado: carita sorprendida, patitas colgando"),
    ("nebu_lugarcito_jugar.gif", anim_jugar, "jugando a la Play con control"),
    ("nebu_lugarcito_tele.gif", anim_tele, "mirando tele con control remoto"),
    ("nebu_lugarcito_descanso.gif", anim_descanso, "descansando con ojitos cerrados"),
    ("nebu_lugarcito_apagar.gif", lambda: anim_luz(False), "apaga la luz (bombilla on→off)"),
    ("nebu_lugarcito_prender.gif", lambda: anim_luz(True), "prende la luz (bombilla off→on)"),
    ("nebu_lugarcito_saludo.gif", anim_saludo, "despierta y saluda"),
    ("nebu_lugarcito_compu_tomar.gif", anim_compu_tomar, "agarra el MacBook cerrado y lo abre"),
    ("nebu_lugarcito_vibecoding.gif", anim_vibecoding, "vibecoding con el MacBook abierto"),
    ("nebu_lugarcito_compu_dejar.gif", anim_compu_dejar, "cierra el MacBook y lo deja al lado"),
    ("nebu_lugarcito_dormir.gif", anim_dormir_lugar, "duerme en el sillón con gorro y Zzz"),
]


def main():
    for name, fn, desc in ANIMS:
        frames, durs = fn()
        assert len(frames) == len(durs), (name, len(frames), len(durs))
        for i, g in enumerate(frames):
            assert len(g) == CELL and all(len(r) == CELL for r in g)
            visible = sum(1 for row in g for c in row if c is not None)
            assert visible >= 40, (name, i, visible)
        write_gif(str(NEBU / name), frames, durs)
        ms = sum(durs)
        print(f"✓ {name:<32} {desc:<46} {len(frames):2d}f · {ms/1000:.2f}s")
    print(f"\n{len(ANIMS)} animaciones del lugarcito escritas en {NEBU}")


if __name__ == "__main__":
    main()
