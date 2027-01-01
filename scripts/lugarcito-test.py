#!/usr/bin/env python3
"""Prueba real del lugarcito de Nebu (Rinconera Rincón).

Usa eventos de mouse reales (CGEvent) para probar:
  · click corto en Nebu (sin agarrar) y click en la píldora
  · click sostenido → modo agarrado, arrastre fluido y elástico
  · soltar cerca del lugarcito → imán + rebote + anidado en el sillón
  · soltar lejos → regreso suave al panel
  · agarrar a Nebu anidado y sacarlo al escritorio
  · click en Nebu anidado → saludo + panel expandido sobre el lugarcito
  · actividades (jugar, tele, dormir, descansar, música, once, snack), luz (apagar/prender)
  · MacBook: vibecoding (agarrar → trabajar → dejar) y que la música no lo interrumpa
  · ventana con clima de Rancagua (override manual y vuelta a auto)
  · «guarda tu pieza» (encoge → puntito → estrella → desaparece) y «abre tu pieza»
  · agrandar la pieza ×2 con el cursor en la esquina superior izquierda (y volver al achicar)
  · decisión autónoma y arrastre de la píldora suelta
Al terminar deja a Nebu anidado, con la luz prendida y descansando.
"""
import json, os, subprocess, sys, time, urllib.request, pathlib, threading
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
SHOTS = ROOT / "screenshots"
SHOTS.mkdir(exist_ok=True)


def req(url, data=None, timeout=8):
    r = urllib.request.Request(url) if data is None else urllib.request.Request(url, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f:
        return json.load(f)


def state():
    return req(PANEL + "/state")


def lugar():
    return req(PANEL + "/lugarcito")


def post(path, data=None):
    return req(PANEL + path, data or {})


def inp(*args):
    subprocess.run([CUR, *[str(a) for a in args]], check=False, capture_output=True)


def snap(name):
    full = "/tmp/_lugar_test_shot.png"
    subprocess.run(["screencapture", "-x", full], check=True)
    im = Image.open(full).convert("RGB")
    # Recorte del rincón (pantalla 2560×1600 @2x) y captura completa reducida
    im.save(SHOTS / f"{name}.png")
    im.crop((2000, 1000, 2560, 1500)).save(SHOTS / f"{name}-rincon.jpg", quality=93)
    return im


def wait_for(fn, timeout=3.0, step=0.045):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail)


CUR = "/tmp/nebu_lugar_test_cur"
CUR_SWIFT = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
func post(_ src: CGEventSource?, _ type: CGEventType, _ p: CGPoint) {
    if let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left) { e.post(tap: .cghidEventTap) }
}
func d(_ i: Int) -> Double { Double(a[i])! }
let src = CGEventSource(stateID: .hidSystemState)
if a[1] == "move" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); post(src, .mouseMoved, p); usleep(25000)
} else if a[1] == "down" {
    let p = CGPoint(x: d(2), y: d(3)); CGAssociateMouseAndMouseCursorPosition(1); CGWarpMouseCursorPosition(p); post(src, .mouseMoved, p); usleep(70000); post(src, .leftMouseDown, p); usleep(25000)
} else if a[1] == "drag" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); post(src, .leftMouseDragged, p); usleep(18000)
} else if a[1] == "up" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); usleep(20000); post(src, .leftMouseUp, p); usleep(25000)
} else if a[1] == "tap" {
    let p = CGPoint(x: d(2), y: d(3)); CGAssociateMouseAndMouseCursorPosition(1); CGWarpMouseCursorPosition(p); post(src, .mouseMoved, p); usleep(90000); post(src, .leftMouseDown, p); usleep(65000); post(src, .leftMouseUp, p); usleep(25000)
}
'''


def compile_helper():
    src = "/tmp/nebu_lugar_test_cur.swift"
    open(src, "w").write(CUR_SWIFT)
    subprocess.run(["swiftc", "-O", src, "-o", CUR], check=True, capture_output=True)


def screen_h():
    try:
        return float(lugar()["boxes"][0]["screen_frame"][3])
    except Exception:
        return 800.0


def main():
    compile_helper()
    H = screen_h()

    def cg(cocoa):
        return (cocoa[0], H - cocoa[1])

    def panel_pet_cg():
        st = state()
        f = st["frame"]
        sx, sy = st["hit_pet_sample"]
        return cg((f["x"] + sx, f["y"] + sy)), st

    def docked_box(l=None):
        l = l or lugar()
        return next((b for b in l["boxes"] if b["docked"]), l["boxes"][0])

    def lug_pet_cg(box=None):
        b = box or docked_box()
        x, y, w, h = b["pet_hit"]
        return cg((x + w / 2, y + h / 2))

    def pill_cg():
        st = state()
        f = st["frame"]
        px, py, pw, ph = st["hit_pill"]
        return cg((f["x"] + px + pw / 2, f["y"] + py + ph / 2)), st

    # ------------------------------------------------------------------ preparación
    post("/collapse")
    post("/lugarcito/call")
    time.sleep(0.45)
    if lugar()["docked"]:
        post("/lugarcito/call")
        time.sleep(0.45)
    post("/collapse")
    time.sleep(0.35)
    l0 = lugar()
    st0 = state()
    check("arranque flotante", (not l0["docked"]) and st0["collapsed"] and not st0["docked_at_home"], f"panel {st0['frame']} · cajas {len(l0['boxes'])}")

    # ------------------------------------------------------------------ click corto en Nebu flotante
    (px, py), st_before = panel_pet_cg()
    eff0 = st_before["nebu_effort"]
    inp("move", px, py)
    time.sleep(0.12)
    inp("tap", px, py)
    time.sleep(0.55)
    st_after = state(); l_after = lugar()
    check("click corto cicla esfuerzo (no agarra)", st_after["nebu_effort"] != eff0 and l_after["grab_state"] == "idle" and not l_after["docked"], f"{eff0} → {st_after['nebu_effort']} · grab {l_after['grab_state']}")

    # click en la píldora abre el panel y colapsar lo cierra
    (pcx, pcy), _ = pill_cg()
    inp("tap", pcx, pcy)
    time.sleep(0.45)
    opened = not state()["collapsed"]
    post("/collapse")
    time.sleep(0.35)
    closed = state()["collapsed"]
    check("click en píldora abre/cierra panel", opened and closed, f"abrió={opened} cerró={closed}")

    # ------------------------------------------------------------------ click sostenido + arrastre fluido + imán
    post("/lugarcito/call"); time.sleep(0.35)  # por si acaso
    (px, py), st_before = panel_pet_cg()
    f_before = st_before["frame"]
    inp("move", px, py); time.sleep(0.12)
    inp("down", px, py)
    time.sleep(0.06)
    early = lugar()["grab_state"]
    time.sleep(0.29)
    l_held = lugar(); st_held = state()
    check("agarre con click sostenido (~190 ms)", early in ("pressing", "held") and l_held["grab_state"] == "held" and l_held["held_source"] == "panel", f"estado {early}→{l_held['grab_state']} · centro {[round(v,1) for v in l_held['held_center']]}")

    box = l0["boxes"][0]
    card = box["card_frame"]; seat = box["seat"]
    # Punto de destino: cerca del borde izquierdo de la tarjeta, 18 pt FUERA de ella (dentro del margen imán de 36)
    near_cocoa = (card[0] - 18, card[1] + card[3] * 0.55)
    target_cg = cg(near_cocoa)
    start = (px, py)
    steps = 26
    samples = []
    lags = []
    for i in range(1, steps + 1):
        t = i / steps
        e = t * t * (3 - 2 * t)
        x = start[0] + (target_cg[0] - start[0]) * e
        y = start[1] + (target_cg[1] - start[1]) * e
        inp("drag", round(x, 1), round(y, 1))
        time.sleep(0.028)
        if i in (8, 14, 20, 24):
            ll = lugar()
            hx, hy = ll["held_center"]
            # el cursor está en CG (x, y); en Cocoa es (x, H - y); Nebu va 12 pt más arriba
            exp = (x, H - y + 12)
            lags.append(((hx - exp[0]) ** 2 + (hy - exp[1]) ** 2) ** 0.5)
            samples.append((i, tuple(round(v, 1) for v in ll["held_center"]), ll["grab_state"]))
            if i == 14:
                snap("lugar-02-agarrándolo")
    time.sleep(0.36)
    l_near = lugar()
    hx, hy = l_near["held_center"]
    moved_ok = all(s[2] == "held" for s in samples) and len({s[1] for s in samples}) >= 3
    max_lag = max(lags) if lags else 999
    check("arrastre fluido acompaña al cursor", moved_ok and max_lag < 30, f"muestras {[s[1] for s in samples]} · retraso máx {max_lag:.1f} pt")
    # imán: el cursor está 18 pt fuera de la tarjeta y aun así resalta y atrae hacia el sillón
    seat_cocoa = (seat[0], seat[1])
    check("imán y resaltado cerca del lugarcito", l_near["drop_hint"] and l_near["drop_hint_display"] == box["display_id"], f"hint={l_near['drop_hint']} · held {[round(v,1) for v in (hx,hy)]} · seat {[round(v,1) for v in seat_cocoa]}")
    snap("lugar-03-iman")
    inp("up", round(target_cg[0], 1), round(target_cg[1], 1))
    ok_dock = wait_for(lambda: lugar()["grab_state"] == "idle" and lugar()["docked"], 2.2)
    time.sleep(0.45)
    l_dock = lugar(); st_dock = state()
    check("soltar cerca → se acomoda anidado", ok_dock and l_dock["docked"] and st_dock["docked_at_home"] and st_dock["frame"]["h"] <= 48, f"docked={l_dock['docked']} · panel {st_dock['frame']} · actividad {l_dock['activity']}")
    check("queda en pose de descanso", l_dock["activity"] == "descansar" and l_dock["pet_anim"] == "nebu_lugarcito_descanso", f"{l_dock['activity']} · {l_dock['pet_anim']}")
    snap("lugar-04-anidado")

    # ------------------------------------------------------------------ click corto en Nebu anidado: saluda y abre panel encima
    cx, cy = lug_pet_cg()
    inp("move", cx, cy); time.sleep(0.2)
    l_hover = lugar()
    check("hover sobre Nebu anidado activa la cajita", l_hover["boxes"][0]["ignores_mouse"] == False, f"ignores={l_hover['boxes'][0]['ignores_mouse']}")
    inp("tap", cx, cy)
    time.sleep(0.28)
    st_open = state(); l_greet = lugar()
    check("click corto en Nebu anidado abre panel y saluda", (not st_open["collapsed"]) and l_greet["docked"] and l_greet["pet_anim"] == "nebu_lugarcito_saludo", f"collapsed={st_open['collapsed']} · anim={l_greet['pet_anim']} · panel {st_open['frame']}")
    snap("lugar-05-panel-desde-rincon")
    post("/collapse"); time.sleep(0.4)
    st_after = state()
    check("al colapsar, la píldora queda sobre el lugarcito", st_after["collapsed"] and st_after["frame"]["h"] <= 48 and st_after["frame"]["w"] < 340 and abs((st_after["frame"]["x"] + st_after["frame"]["w"] / 2) - (card[0] + card[2] / 2)) < 40, f"pill frame {st_after['frame']}")

    # ------------------------------------------------------------------ agrandar la pieza: cursor en la esquina superior izquierda
    bz0 = lugar()["boxes"][0]
    hx, hy, hw, hh = bz0["zoom_hot"]
    hot_cg = cg((hx + hw - 8, hy + hh - 12))
    f_pill0 = state()["frame"]
    inp("move", hot_cg[0], hot_cg[1])
    ok_z = wait_for(lambda: lugar()["zoomed"] and lugar()["zoom_scale"] > 1.9, 1.4, 0.04)
    time.sleep(0.4)
    lz = lugar(); sz = state(); bz = lz["boxes"][0]
    vf = bz["visual_card_frame"]; cf = bz["card_frame"]
    zoom_shape = abs(vf[2] - cf[2] * 2) < 0.6 and abs(vf[3] - cf[3] * 2) < 0.6 and abs((vf[0] + vf[2]) - (cf[0] + cf[2])) < 0.6 and abs(vf[1] - cf[1]) < 0.6
    check("cursor en la esquina superior izquierda → pieza agrandada ×2", ok_z and lz["zoomed"] and zoom_shape and bz["zoomed"] and abs(bz["pet_hit"][2] - 128) < 0.6, f"zoom={lz['zoom_scale']} · visible {vf} · base {cf} · pet_hit {bz['pet_hit']}")
    check("la píldora se aparta encima de la pieza grande", sz["collapsed"] and sz["frame"]["y"] >= vf[1] + vf[3] + 2, f"pill {sz['frame']} · pieza hasta y={vf[1] + vf[3]:.0f}")
    snap("lugar-16-agrandada")
    # alejarse del cuadro grande (a la izquierda, fuera del área agrandada) → vuelve al tamaño normal y la píldora a su sitio
    inp("move", round(cf[0] - 260), round(H - (cf[1] + 40)))
    ok_u = wait_for(lambda: (not lugar()["zoomed"]) and lugar()["zoom_scale"] < 1.01, 1.5, 0.04)
    time.sleep(0.55)
    lu = lugar(); su = state()
    check("al sacar el cursor vuelve al tamaño normal", ok_u and not lu["zoomed"] and su["frame"]["y"] == f_pill0["y"] and su["frame"]["x"] == f_pill0["x"], f"pill {f_pill0['x']},{f_pill0['y']} → {su['frame']['x']},{su['frame']['y']}")
    # con la pieza grande, Nebu sigue siendo clickeable (su zona de agarre se duplica)
    inp("move", hot_cg[0], hot_cg[1])
    ok_z2 = wait_for(lambda: lugar()["zoomed"], 1.4, 0.04); time.sleep(0.4)
    hit_z = lugar()["boxes"][0]["pet_hit"]
    zx = hit_z[0] + hit_z[2] / 2; zy_cg = H - (hit_z[1] + hit_z[3] / 2)
    inp("move", zx, zy_cg); time.sleep(0.25)
    lz_hover = lugar()
    inp("tap", zx, zy_cg); time.sleep(0.6)
    lzc = lugar(); szc = state()
    check("click en Nebu agrandado → saluda, se achica y abre el panel", ok_z2 and lz_hover["boxes"][0]["ignores_mouse"] == False and (not lzc["zoomed"]) and (not szc["collapsed"]) and szc["docked_at_home"], f"ignores={lz_hover['boxes'][0]['ignores_mouse']} · zoom={lzc['zoomed']} · panel {szc['frame']}")
    post("/collapse"); time.sleep(0.5)

    # ------------------------------------------------------------------ sacar a Nebu del lugarcito (drop fuera)
    time.sleep(0.3)
    cx, cy = lug_pet_cg()
    inp("move", cx, cy); time.sleep(0.2)
    inp("down", cx, cy)
    time.sleep(0.31)
    l_h2 = lugar()
    check("se puede volver a agarrar desde el lugarcito", l_h2["grab_state"] == "held" and l_h2["held_source"] == "lugarcito", f"{l_h2['grab_state']} · {l_h2['held_source']}")
    drop_cg = (560, 380)
    for i in range(1, 21):
        t = i / 20
        inp("drag", round(cx + (drop_cg[0] - cx) * t, 1), round(cy + (drop_cg[1] - cy) * t, 1))
        time.sleep(0.022)
    time.sleep(0.18)
    l_mid = lugar()
    check("al llevarlo lejos se apaga el imán", not l_mid["drop_hint"], f"hint={l_mid['drop_hint']} · centro {[round(v,1) for v in l_mid['held_center']]}")
    inp("up", drop_cg[0], drop_cg[1])
    ok_und = wait_for(lambda: lugar()["grab_state"] == "idle" and not lugar()["docked"], 2.0)
    time.sleep(0.3)
    st_u = state(); l_u = lugar()
    drop_cocoa = (drop_cg[0], H - drop_cg[1])
    pet_screen = (st_u["frame"]["x"] + st_u["hit_orb"][0] + st_u["hit_orb"][2] / 2, st_u["frame"]["y"] + st_u["hit_orb"][1] + st_u["hit_orb"][3] / 2)
    dist = ((pet_screen[0] - drop_cocoa[0]) ** 2 + (pet_screen[1] - drop_cocoa[1]) ** 2) ** 0.5
    check("soltar fuera del lugarcito → queda flotando donde lo soltaron", ok_und and not st_u["docked_at_home"] and st_u["collapsed"] and dist < 26, f"docked={l_u['docked']} · pet {tuple(round(v,1) for v in pet_screen)} vs drop {tuple(round(v,1) for v in drop_cocoa)} · dist {dist:.1f}")
    snap("lugar-06-soltado-fuera")

    # ------------------------------------------------------------------ agarrar desde el panel y soltar lejos → vuelve suave a su posición
    (px, py), st_f = panel_pet_cg()
    f_before = st_f["frame"]
    inp("move", px, py); time.sleep(0.15)
    inp("down", px, py); time.sleep(0.31)
    far_cg = (420, 360)
    for i in range(1, 16):
        t = i / 15
        inp("drag", round(px + (far_cg[0] - px) * t, 1), round(py + (far_cg[1] - py) * t, 1))
        time.sleep(0.02)
    time.sleep(0.2)
    inp("up", far_cg[0], far_cg[1])
    ok_ret = wait_for(lambda: lugar()["grab_state"] == "idle" and not lugar()["docked"], 2.2)
    time.sleep(0.45)
    st_r = state(); l_r = lugar()
    df = abs(st_r["frame"]["x"] - f_before["x"]) + abs(st_r["frame"]["y"] - f_before["y"])
    check("soltar fuera → regresa suave a su posición anterior", ok_ret and not l_r["docked"] and not st_r["docked_at_home"] and df < 2, f"frame antes {f_before} · después {st_r['frame']}")
    snap("lugar-07-regreso")

    # ------------------------------------------------------------------ enviar al lugarcito y actividades
    post("/lugarcito/dock"); time.sleep(0.7)
    l_d = lugar()
    check("enviar a su lugarcito (menú/HTTP)", l_d["docked"] and l_d["activity"] == "descansar", f"{l_d['activity']} · {l_d['pet_anim']}")
    # luz: si está apagada, prender sin cambiar actividad
    if not lugar()["lamp_on"]:
        r = post("/lugarcito/lamp", {"on": True})
        check("animación prender luz", r["one_shot"] and r["pet_anim"] == "nebu_lugarcito_prender", f"{r['pet_anim']} · one_shot={r['one_shot']}")
        time.sleep(1.45)
        check("la luz quedó prendida", lugar()["lamp_on"] and not lugar()["one_shot"], f"lamp={lugar()['lamp_on']} · anim={lugar()['pet_anim']}")
    # dormir: debe apagar la luz si está prendida, con animación
    post("/lugarcito/action", {"activity": "descansar"}); time.sleep(0.25)
    r = post("/lugarcito/action", {"activity": "dormir"})
    if r["lamp_on"]:
        check("dormir → animación apagar luz", r["one_shot"] and r["pet_anim"] == "nebu_lugarcito_apagar" and r["pending_activity"] == "dormir", f"{r['pet_anim']} → {r['pending_activity']}")
        time.sleep(0.7)
        r2 = lugar()
        check("la luz se apagó a mitad de la animación", not r2["lamp_on"] and r2["one_shot"], f"lamp={r2['lamp_on']} one_shot={r2['one_shot']}")
        time.sleep(0.95)
    else:
        check("dormir ya con luz apagada", True, "luz ya estaba apagada")
    time.sleep(0.2)
    l_sleep = lugar()
    check("dormir → gorro y Zzz, tele apagada", l_sleep["activity"] == "dormir" and l_sleep["pet_anim"] == "nebu_lugarcito_dormir" and l_sleep["tv_mode"] == "off", f"{l_sleep['activity']} · {l_sleep['pet_anim']} · tv={l_sleep['tv_mode']}")
    snap("lugar-08-durmiendo")
    # jugar a la Play
    post("/lugarcito/action", {"activity": "jugar"}); time.sleep(1.5)
    l_game = lugar()
    check("jugar a la Play → control + tele de juego", l_game["activity"] == "jugar" and l_game["pet_anim"] == "nebu_lugarcito_jugar" and l_game["tv_mode"] == "game", f"{l_game['activity']} · {l_game['pet_anim']} · tv={l_game['tv_mode']}")
    snap("lugar-09-jugando-play")
    # prender luz para ver la tele
    r = post("/lugarcito/lamp", {"on": True}); time.sleep(0.2)
    check("animación prender luz", r["one_shot"] and r["pet_anim"] == "nebu_lugarcito_prender", f"{r['pet_anim']}")
    time.sleep(1.25)
    l_on = lugar()
    check("luz prendida y vuelve a jugar", l_on["lamp_on"] and not l_on["one_shot"] and l_on["pet_anim"] == "nebu_lugarcito_jugar", f"lamp={l_on['lamp_on']} anim={l_on['pet_anim']}")
    post("/lugarcito/action", {"activity": "tele"}); time.sleep(1.3)
    l_tv = lugar()
    check("mirar tele → control remoto + tele encendida", l_tv["activity"] == "tele" and l_tv["pet_anim"] == "nebu_lugarcito_tele" and l_tv["tv_mode"] == "tele", f"{l_tv['pet_anim']} · tv={l_tv['tv_mode']}")
    snap("lugar-10-mirando-tele")
    for act, anim, tv in [("musica", "nebu_lugarcito_baila", "music"), ("once", "nebu_lugarcito_once", "cozy"), ("snack", "nebu_lugarcito_comiendo", "cozy")]:
        post("/lugarcito/action", {"activity": act})
        time.sleep(0.25)
        ll = lugar()
        if ll["one_shot"]:
            time.sleep(1.3); ll = lugar()
        check(f"actividad {act}", ll["activity"] == act and ll["pet_anim"] == anim and ll["tv_mode"] == tv, f"{ll['pet_anim']} · tv={ll['tv_mode']}")
    if not lugar()["lamp_on"]:
        post("/lugarcito/lamp", {"on": True}); time.sleep(1.4)

    # ------------------------------------------------------------------ música ambiente: no reacciona en su lugarcito
    l_prev = lugar()
    post("/react", {"kind": "music_on"}); time.sleep(0.75)
    l_mus = lugar(); st_mus = state()
    check("música sonando → Nebu sigue en lo suyo", st_mus.get("nebu_music") is True and not st_mus.get("nebu_reaction") and l_mus["activity"] == l_prev["activity"] and l_mus["pet_anim"] == l_prev["pet_anim"] and not l_mus["one_shot"], f"reaction={st_mus.get('nebu_reaction')!r} · {l_mus['activity']}/{l_mus['pet_anim']}")
    post("/react", {"kind": "music_off"}); time.sleep(0.35)

    # ------------------------------------------------------------------ MacBook: vibecoding (agarrar → trabajar → dejar)
    post("/lugarcito/action", {"activity": "descansar"}); time.sleep(0.35)
    r_v = post("/lugarcito/action", {"activity": "vibecoding"})
    check("vibecoding → agarra el MacBook", r_v["one_shot"] and r_v["pet_anim"] == "nebu_lugarcito_compu_tomar" and not r_v["laptop_resting"] and r_v["tv_mode"] == "code", f"{r_v['pet_anim']} · laptop_resting={r_v['laptop_resting']} · tv={r_v['tv_mode']}")
    ok_v = wait_for(lambda: lugar()["activity"] == "vibecoding" and not lugar()["one_shot"], 2.6)
    l_v = lugar()
    check("vibecoding → trabaja con el MacBook abierto", ok_v and l_v["pet_anim"] == "nebu_lugarcito_vibecoding" and l_v["tv_mode"] == "code" and not l_v["laptop_resting"] and l_v["auto_in"] > 0, f"{l_v['pet_anim']} · tv={l_v['tv_mode']} · laptop_resting={l_v['laptop_resting']} · auto_in={l_v['auto_in']:.0f}s")
    snap("lugar-12-vibecoding")
    r_l = post("/lugarcito/action", {"activity": "descansar"})
    check("vibecoding → cierra y deja el MacBook", r_l["one_shot"] and r_l["pet_anim"] == "nebu_lugarcito_compu_dejar", f"{r_l['pet_anim']} · pending={r_l['pending_activity']}")
    ok_l = wait_for(lambda: lugar()["activity"] == "descansar" and not lugar()["one_shot"], 2.8)
    l_l = lugar()
    check("vuelve a descansar con el MacBook guardado", ok_l and l_l["pet_anim"] == "nebu_lugarcito_descanso" and l_l["laptop_resting"], f"{l_l['pet_anim']} · laptop_resting={l_l['laptop_resting']}")

    # ------------------------------------------------------------------ píldora suelta arrastrable
    (pcx, pcy), st_p = pill_cg()
    f0 = st_p["frame"]
    inp("move", pcx, pcy); time.sleep(0.15)
    inp("down", pcx, pcy); time.sleep(0.05)
    # arrastrar hacia donde haya espacio (evita quedar pegado a un borde si la píldora ya está ahí)
    dxp = -140 if f0["x"] > 170 else 140
    dyp = -60 if f0["y"] + f0["h"] + 70 < (H - 30) else 60
    ncx, ncy = pcx + dxp, pcy + dyp
    for i in range(1, 13):
        t = i / 12
        inp("drag", round(pcx + (ncx - pcx) * t, 1), round(pcy + (ncy - pcy) * t, 1))
        time.sleep(0.025)
    inp("up", ncx, ncy)
    time.sleep(0.35)
    st_p2 = state(); l_p2 = lugar()
    moved = abs(st_p2["frame"]["x"] - f0["x"]) > 60 and abs(st_p2["frame"]["y"] - f0["y"]) > 20
    check("arrastrar la píldora suelta no rompe el anidado", moved and st_p2["collapsed"] and st_p2["docked_at_home"] and l_p2["docked"], f"pill {f0} → {st_p2['frame']} · docked={l_p2['docked']}")

    # ------------------------------------------------------------------ decisión autónoma
    post("/lugarcito/action", {"activity": "descansar"}); time.sleep(0.3)
    # forzar dos decisiones del cerebro (mismo camino que usa el timer)
    d0 = lugar()["decisions"]
    r1 = post("/lugarcito/next"); time.sleep(0.3)
    # esperar a que termine cualquier transición (luz y/o MacBook) y quede agendada la siguiente decisión
    wait_for(lambda: not lugar()["one_shot"] and lugar()["auto_in"] > 0, 5.5)
    time.sleep(0.25)
    r2 = post("/lugarcito/next"); wait_for(lambda: not lugar()["one_shot"] and lugar()["auto_in"] > 0, 5.5); time.sleep(0.25)
    l_auto = lugar()
    check("el cerebro autónomo decide y registra actividades", l_auto["decisions"] == d0 + 2 and len(l_auto["history"]) >= 2, f"decisiones {d0}→{l_auto['decisions']} · historial {l_auto['history']} · auto_in {l_auto['auto_in']:.0f}s")
    # además, reiniciar el ciclo: descansar debe agendar una decisión futura
    check("queda una decisión automática agendada", l_auto["auto_in"] > 0, f"auto_in={l_auto['auto_in']:.1f}s · actividad={l_auto['activity']}")

    # ------------------------------------------------------------------ ventana: clima de Rancagua (override manual y vuelta a auto)
    w = post("/lugarcito/weather", {"phase": "day", "weather": "rain"})
    time.sleep(0.25); lw = lugar()
    check("ventana manual → día de lluvia", w.get("accepted") and lw["outside_phase"] == "day" and lw["outside_weather"] == "rain" and lw["weather_override_phase"] == "day", f"{lw['outside_phase']}/{lw['outside_weather']}")
    snap("lugar-13-ventana-lluvia")
    post("/lugarcito/weather", {"phase": "night", "weather": "snow"})
    time.sleep(0.25); lw2 = lugar()
    check("ventana manual → noche de nieve", lw2["outside_phase"] == "night" and lw2["outside_weather"] == "snow", f"{lw2['outside_phase']}/{lw2['outside_weather']}")
    post("/lugarcito/weather", {"auto": True}); time.sleep(0.4); lwa = lugar()
    check("ventana vuelve a Rancagua en vivo", lwa["weather_override_phase"] == "" and lwa["weather_override_weather"] == "" and lwa["outside_phase"] in ("dawn", "day", "dusk", "night") and lwa["outside_weather"] in ("clear", "partly", "cloudy", "fog", "rain", "snow", "storm"), f"{lwa['outside_phase']}/{lwa['outside_weather']} · temp {lwa['outside_temp']} · fetched={lwa['outside_fetched']}")

    # ------------------------------------------------------------------ «guarda tu pieza»: se encoge → puntito → estrella → desaparece
    post("/lugarcito/action", {"activity": "descansar"}); time.sleep(0.3)
    post("/transcript", {"text": "Guarda tu pieza"})
    ok_s = wait_for(lambda: lugar()["storing"], 1.0, 0.03)
    l_s0 = lugar(); ph0 = l_s0["store_phase"]
    check("«guarda tu pieza» → empieza la animación", ok_s and ph0 in ("anticipacion", "encogiendo"), f"fase {ph0} · frames {l_s0['store_frames']}")
    threading.Timer(1.05, lambda: snap("lugar-14-guardando-estrella")).start()
    seen = set(); frames_mid = 0
    t0 = time.time()
    while time.time() - t0 < 3.2:
        ll = lugar()
        if ll["storing"]:
            seen.add(ll["store_phase"]); frames_mid = max(frames_mid, ll["store_frames"])
        elif ll["stored"]:
            break
        time.sleep(0.03)
    l_end = lugar(); st_end = state()
    check("animación foto por foto (encoge → punto → estrella → desaparece)", {"encogiendo", "punto", "estrella", "desvaneciendo"} <= seen and l_end["store_frames"] >= 100, f"fases vistas {sorted(seen)} · frames {l_end['store_frames']}")
    check("al terminar la pieza desaparece", l_end["stored"] and not l_end["storing"] and not l_end["docked"] and l_end["store_phase"] == "guardada", f"stored={l_end['stored']} docked={l_end['docked']} fase={l_end['store_phase']}")
    check("la pieza guardada libera el rincón (Nebu vuelve a flotar)", st_end["collapsed"] and not st_end["docked_at_home"] and st_end["frame"]["h"] >= 120, f"panel {st_end['frame']}")
    snap("lugar-15-guardada")
    # ------------------------------------------------------------------ click en Nebu flotante con la pieza guardada: el esfuerzo debe cambiar igual
    (px_s, py_s), st_s0 = panel_pet_cg()
    eff_s0 = st_s0["nebu_effort"]
    inp("tap", px_s, py_s)
    ok_eff = wait_for(lambda: state()["nebu_effort"] != eff_s0, 1.3)
    time.sleep(0.25); st_s1 = state()
    check("click en Nebu flotante con la pieza guardada cicla el esfuerzo",
          ok_eff and st_s1["nebu_effort"] != eff_s0 and st_s1["collapsed"] and not st_s1["docked_at_home"],
          f"{eff_s0} → {st_s1['nebu_effort']} · anim={st_s1['nebu_displayed']} · panel {st_s1['frame']}")
    post("/transcript", {"text": "abre tu pieza"})
    ok_rs = wait_for(lambda: lugar()["docked"] and not lugar()["stored"], 3.0)
    time.sleep(0.5); l_rs = lugar(); st_rs = state()
    check("«abre tu pieza» → vuelve el lugarcito", ok_rs and st_rs["docked_at_home"] and l_rs["laptop_resting"] and l_rs["activity"] == "descansar", f"docked={l_rs['docked']} stored={l_rs['stored']} · panel {st_rs['frame']}")

    # ------------------------------------------------------------------ estado final bonito: anidado, luz prendida, descansando, píldora sobre el rincón
    if not lugar()["lamp_on"]:
        post("/lugarcito/lamp", {"on": True}); time.sleep(1.4)
    post("/lugarcito/action", {"activity": "descansar"}); time.sleep(0.35)
    # abrir desde el rincón y colapsar para que la píldora quede sobre el lugarcito
    cx, cy = lug_pet_cg(); inp("tap", cx, cy); time.sleep(0.3); post("/collapse"); time.sleep(0.4)
    post("/lugarcito/action", {"activity": "descansar"}); time.sleep(0.35)
    snap("lugar-11-final")

    ok = sum(1 for _, o, _ in results if o)
    print(f"\n{ok}/{len(results)} pruebas OK")
    return 0 if ok == len(results) else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        import traceback
        traceback.print_exc()
        print("❌ prueba interrumpida:", e)
        sys.exit(2)
