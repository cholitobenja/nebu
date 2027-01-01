#!/usr/bin/env python3
"""Verifica los GIFs de animaciones de Nebu en nebu/ (generados por scripts/extract-nebu-animations.py).

Comprueba para cada esfuerzo: reposo, pensando y listo; las 6 evoluciones + max→default.
- 396×396, GIF animado con transparencia real (al menos 25 % de la celda transparente en cada frame)
- duraciones esperadas (reposo 2.88 s, pensando refinado 2.40 s, listo refinado 2.16 s,
  evolución 1.46 s, música 2.64 s)
- sin fondos opacos: ningún frame es un rectángulo opaco completo
- frames con contenido (salvo el frame blanco de flash de las evoluciones)
- sin píxeles residuales de fondo/línea de suelo: (226,232,240), (248,250,252), (11,16,38)
"""
import os, pathlib, sys
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
NEBU = ROOT / "nebu"
EFFORTS = ["default", "minimal", "low", "medium", "high", "xhigh", "max"]
EVOS = ["default_minimal", "minimal_low", "low_medium", "medium_high", "high_xhigh", "xhigh_max", "max_default"]
# Animaciones extra de reacciones e interacciones (scripts/extract-nebu-extras.py)
# Colores que NO deben quedar opacos en ningún GIF: línea de suelo de las hojas originales
# y colores de fondo de las hojas (off-white y azul marino).
FORBIDDEN_COLORS = {(226, 232, 240), (248, 250, 252), (11, 16, 38)}
EXTRAS = [
    ("nebu_copia_feliz", 1400), ("nebu_copia_larga", 4800), ("nebu_atrapa", 2400),
    ("nebu_detective", 2200), ("nebu_hambre", 2000), ("nebu_fiesta", 1600),
    ("nebu_dormir", 2800), ("nebu_cafe", 1800), ("nebu_baila", 2640),
    ("nebu_ninja", 1600), ("nebu_pijama", 2400), ("nebu_bateria_baja", 2800),
    ("nebu_corre", 1200), ("nebu_vuela", 1600), ("nebu_rey", 2200),
    ("nebu_mortal", 960),
    # Animaciones propias del lugarcito (v3 pixel-art fino: scripts/build-nebu-lugarcito-v3.py)
    ("nebu_lugarcito_agarrado", 960), ("nebu_lugarcito_jugar", 2880),
    ("nebu_lugarcito_tele", 9600), ("nebu_lugarcito_descanso", 4800),
    ("nebu_lugarcito_apagar", 1200), ("nebu_lugarcito_prender", 1200),
    ("nebu_lugarcito_saludo", 960),
    ("nebu_lugarcito_compu_tomar", 1030), ("nebu_lugarcito_vibecoding", 3360),
    ("nebu_lugarcito_compu_dejar", 1030), ("nebu_lugarcito_dormir", 3840),
    ("nebu_lugarcito_comiendo", 5700), ("nebu_lugarcito_once", 2640),
    ("nebu_lugarcito_baila", 2640), ("nebu_lugarcito_fiesta", 1600),
]
# La laptop de las animaciones v3 usa (226,232,240) como gris claro legítimo de su pantalla:
# solo para esos archivos se excluye ese color de la lista de residuos de fondo.
LAPTOP_226_OK = {"nebu_lugarcito_vibecoding", "nebu_lugarcito_compu_tomar", "nebu_lugarcito_compu_dejar"}

def expected_files():
    out = []
    for e in EFFORTS:
        out.append((f"nebu_esfuerzo_{e}.gif", 2880, False))
        out.append((f"nebu_pensando_{e}.gif", 2400, False))
        out.append((f"nebu_listo_{e}.gif", 2160, False))
    for ev in EVOS:
        out.append((f"nebu_evo_{ev}.gif", 1460, True))
    for name, ms in EXTRAS:
        out.append((f"{name}.gif", ms, False))
    return out

def main():
    errors = []
    total = 0
    for name, want_ms, is_evo in expected_files():
        path = NEBU / name
        if not path.exists():
            errors.append(f"{name}: falta"); continue
        total += 1
        try:
            im = Image.open(path)
            if im.size != (396, 396):
                errors.append(f"{name}: tamaño {im.size} != (396, 396)")
            n = im.n_frames
            if n < 2:
                errors.append(f"{name}: solo {n} frame(s)")
            sum_ms = 0
            blank = 0
            forbidden = FORBIDDEN_COLORS - ({(226, 232, 240)} if name.removesuffix(".gif") in LAPTOP_226_OK else set())
            for i in range(n):
                im.seek(i)
                sum_ms += int(im.info.get("duration", 0))
                px = im.convert("RGBA").load()
                opaque = 0
                bad = 0
                for by in range(36):
                    for bx in range(36):
                        p = px[bx * 11 + 5, by * 11 + 5]
                        if p[3] != 0:
                            opaque += 1
                            if tuple(p[:3]) in forbidden:
                                bad += 1
                if bad:
                    errors.append(f"{name} f{i}: {bad} píxel(es) residuales de fondo/línea de suelo")
                if opaque == 0:
                    blank += 1
                # el fondo debe ser transparente: al menos un 25 % de la celda vacía
                if opaque > int(36 * 36 * 0.75):
                    errors.append(f"{name} f{i}: posible fondo opaco ({opaque}/1296 bloques)")
            if abs(sum_ms - want_ms) > 40:
                errors.append(f"{name}: duración {sum_ms} ms != {want_ms} ms")
            if blank and not is_evo:
                errors.append(f"{name}: {blank} frame(s) vacío(s)")
            if is_evo and blank > 1:
                errors.append(f"{name}: demasiados frames vacíos ({blank})")
        except Exception as e:
            errors.append(f"{name}: error leyendo GIF: {e}")
    if errors:
        print("✗ Animaciones de Nebu")
        for e in errors[:30]:
            print("  -", e)
        return 1
    print(f"✓ Animaciones de Nebu        {total}/{total} GIFs · 7 esfuerzos (reposo/pensando/listo) + 7 evoluciones + {len(EXTRAS)} extra · fondo transparente")
    return 0

if __name__ == "__main__":
    sys.exit(main())
