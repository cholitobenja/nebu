#!/usr/bin/env python3
"""Prueba del gesto de trackpad para el micrófono de Nebu (deslizar dos dedos ←).

Alcance GLOBAL (v0.47): el gesto funciona en cualquier momento y con cualquier app al frente
(Nebu en primer plano o en segundo plano, panel abierto o colapsado, cursor lejos de Nebu).

Usa eventos de scroll continuos reales (CGEvent) para recorrer el mismo camino que un trackpad:
CGEventTap en solo escucha → reconocedor → panel → micrófono (mismo camino que el botón del micrófono).

Comprueba:
  · observador activo en modo solo escucha (CGEventTap si hay permiso de Monitorización de entrada;
    si no, monitores de NSEvent global + local) y alcance global
  · Nebu en SEGUNDO PLANO (panel colapsado, otra app al frente, cursor lejos):
      - un deslizamiento simulado enciende el micrófono sin robar el foco y deja visible el estado
        («🎤 Escuchando…» en la píldora, píldora sin atenuar, ventana visible)
      - otro deslizamiento REAL (eventos de scroll continuos) lo cierra y envía, también en segundo plano
  · gestos que NO deben disparar: hacia la derecha, corto, vertical, rueda de ratón clásica
  · con el panel abierto y el cursor encima, dos deslizamientos reales encienden y cierran/envían
    (con CGEventTap: sobre el chat; con monitores de NSEvent: sobre la cabecera del panel)
  · enfriamiento: un segundo deslizamiento inmediato se ignora; pasada la espera, el siguiente cierra
  · interruptor desactivado: no hace nada
Al terminar deja el gesto activo, el panel colapsado y sin grabar.
"""
import json, os, subprocess, sys, time, urllib.request

PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
SWIPE_SWIFT = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let dir = a.count > 1 ? a[1] : "left"
let total = a.count > 2 ? Double(a[2])! : 160.0
let steps = a.count > 3 ? Int(a[3])! : 12
let cont = a.count > 4 ? Int(a[4])! : 1
let wheel2 = dir == "left" ? total : -total
let src = CGEventSource(stateID: .hidSystemState)
func post(_ phase: Int64, _ dx: Double) {
    guard let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return }
    if cont == 1 {
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: dx)
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
    }
    e.post(tap: .cghidEventTap)
}
post(1, 0); usleep(20000)
for _ in 0..<steps { post(2, wheel2 / Double(steps)); usleep(14000) }
usleep(15000); post(4, 0); usleep(120000)
'''
SWIPE_BIN = "/tmp/nebu_gesture_scrollswipe"
CURSOR_SWIFT = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
if a[1] == "move" {
    let p = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
    CGWarpMouseCursorPosition(p)
    if let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left) { e.post(tap: .cghidEventTap) }
    usleep(30000)
}
'''
CURSOR_BIN = "/tmp/nebu_gesture_cursor"


def compile_helpers():
    for src, binp, code in [("/tmp/nebu_gesture_scrollswipe.swift", SWIPE_BIN, SWIPE_SWIFT), ("/tmp/nebu_gesture_cursor.swift", CURSOR_BIN, CURSOR_SWIFT)]:
        open(src, "w").write(code)
        subprocess.run(["swiftc", "-O", src, "-o", binp], check=True, capture_output=True)


def req(path, data=None, timeout=8):
    r = urllib.request.Request(PANEL + path) if data is None else urllib.request.Request(
        PANEL + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f:
        return json.load(f)


def state():
    return req("/state")


def gesture():
    return req("/mic/gesture")


def post(path, data=None):
    return req(path, data or {})


def move(x, y):
    subprocess.run([CURSOR_BIN, "move", str(x), str(y)], capture_output=True)


def swipe(direction="left", total=160, steps=12, cont=1):
    subprocess.run([SWIPE_BIN, direction, str(total), str(steps), str(cont)], capture_output=True)


def wait_for(fn, timeout=3.0, step=0.04):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


def wait_idle(extra=0.3):
    wait_for(lambda: not state().get("transcribing"), 7.0)
    wait_for(lambda: not state().get("recording"), 2.0)
    time.sleep(extra)


def far_point():
    """Un punto de pantalla (CG) lejos de la ventana de Nebu."""
    f = state()["frame"]
    for pt in [(650, 300), (250, 280), (980, 700), (120, 690)]:
        cocoa_y = 800 - pt[1]
        if not (f["x"] - 10 <= pt[0] <= f["x"] + f["w"] + 10 and f["y"] - 10 <= cocoa_y <= f["y"] + f["h"] + 10):
            return pt
    return (650, 300)


results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail, flush=True)


def main():
    compile_helpers()
    # Para los deslizamientos REALES (scroll sintético) hace falta que la app de fondo no sea Nebu:
    # si el panel quedó como app activa tras otras pruebas, se activa Finder (el gesto es global igual).
    try:
        front = subprocess.run(["osascript", "-e", 'tell application "System Events" to get name of first application process whose frontmost is true'], capture_output=True, text=True, timeout=8).stdout.strip()
        if front.lower() in ("nebu", "nebu-panel"):
            subprocess.run(["osascript", "-e", 'tell application "Finder" to activate'], capture_output=True, timeout=8)
            time.sleep(0.6)
    except Exception:
        pass
    # limpieza inicial (el gesto es global: si quedó grabando algo, un deslizamiento lo cierra)
    if state().get("recording"):
        time.sleep(1.05)
        post("/mic/gesture", {"simulate": "left"})
        wait_for(lambda: not state().get("recording"), 2.5)
        wait_idle()
    post("/mic/gesture", {"enabled": True})
    post("/collapse")
    time.sleep(0.5)
    move(*far_point())
    time.sleep(0.45)
    wait_idle()

    g0 = gesture(); s0 = state()
    mode = g0.get("monitoring_kind") or ("cg_tap" if g0.get("cg_tap") else "nsevent_monitors")
    mode_txt = "CGEventTap solo escucha" if g0.get("cg_tap") else ("monitores NSEvent global+local (sin permiso de Monitorización de entrada)" if g0.get("monitoring") else "ningún monitor")
    check("observador de gesto activo en modo solo escucha (no consume eventos)", g0.get("enabled") and g0.get("monitoring") and (g0.get("cg_tap") or g0.get("global_monitor") or g0.get("local_monitor")), f"modo: {mode_txt} ({mode}) · enabled={g0.get('enabled')} · global={g0.get('global')} · scope={g0.get('scope')} · permiso_monitorización={g0.get('input_monitoring_permission')}")
    sysinfo = g0.get("system", {})
    check("alcance global activo y ajustes del sistema leídos (informativo)", g0.get("global") is True and "spaces_swipe_enabled" in sysinfo, f"global={g0.get('global')} · spaces={sysinfo.get('spaces_swipe_enabled')} · notif_borde_derecho={sysinfo.get('notification_center_right_edge')} · páginas_2dedos={sysinfo.get('swipe_between_pages_two_fingers')}")

    # ------------------------------------------------------------------ 1) Nebu en segundo plano: enciende con simulación y se ve el estado
    post("/collapse"); time.sleep(0.5)
    move(*far_point()); time.sleep(0.45)
    s_bg = state()
    # «en segundo plano» = panel colapsado y cursor fuera de Nebu (no depende de qué app tenga el foco)
    bg_ok = s_bg.get("collapsed") is True and s_bg.get("visible") is True
    d0 = gesture().get("detections", 0)
    r = post("/mic/gesture", {"simulate": "left"})
    ok_rec = wait_for(lambda: state().get("recording") is True, 2.0)
    time.sleep(0.25)
    s = state(); g = gesture()
    bg_rec = ok_rec and g.get("detections", 0) == d0 + 1 and g.get("last", {}).get("decision") == "mic"
    bg_feedback = (s.get("voice_overlay") == "🎤 Escuchando…" and (s.get("pill_text") or "").startswith("🎤 Escuchando…") and float(s.get("panel_alpha") or 0) >= 0.95 and s.get("visible") is True and s.get("collapsed") is True)
    check("en segundo plano (panel colapsado y cursor lejos) → enciende el micrófono", bg_ok and bg_rec, f"contexto: collapsed={s_bg.get('collapsed')} visible={s_bg.get('visible')} app_active={s_bg.get('app_active')} cursor={far_point()} · recording={s.get('recording')} · decisión={g.get('last', {}).get('decision')} · detecciones {d0}→{g.get('detections')}")
    check("se ve el estado de grabación (píldora visible, sin atenuar, «🎤 Escuchando…»)", bg_feedback, f"overlay={s.get('voice_overlay')!r} pill={s.get('pill_text')!r} alpha={s.get('panel_alpha')} visible={s.get('visible')} collapsed={s.get('collapsed')}")

    # ------------------------------------------------------------------ 2) cierre con un deslizamiento REAL, también en segundo plano
    time.sleep(1.05)  # enfriamiento
    d1 = gesture().get("detections", 0)
    swipe("left", 170, 12, 1)
    ok_stop = wait_for(lambda: state().get("recording") is False, 2.5)
    g = gesture(); s = state()
    check("otro deslizamiento ← real (scroll continuo) cierra y envía en segundo plano", ok_stop and g.get("detections", 0) == d1 + 1 and g.get("last", {}).get("decision") == "mic" and g.get("last", {}).get("dx", 0) < -55 and g.get("last", {}).get("events", 0) >= 3, f"recording={s.get('recording')} · detecciones {d1}→{g.get('detections')} · dx={g.get('last', {}).get('dx')} · eventos={g.get('last', {}).get('events')} · decisión={g.get('last', {}).get('decision')}")
    wait_idle(0.4)

    # ------------------------------------------------------------------ 3) negativos (global, en segundo plano)
    post("/collapse"); time.sleep(0.3); move(*far_point()); time.sleep(0.4)
    d2 = gesture().get("detections", 0)
    r_right = post("/mic/gesture", {"simulate": "left", "dx": 160, "dy": 0}); time.sleep(0.2)
    r_short = post("/mic/gesture", {"simulate": "left", "dx": -20, "dy": 0}); time.sleep(0.2)
    r_vert = post("/mic/gesture", {"simulate": "left", "dx": -160, "dy": -150}); time.sleep(0.2)
    swipe("left", 160, 8, 0)       # rueda de ratón clásica (no continua): no debe ni contar
    time.sleep(0.35)
    swipe("left", 30, 8, 1)        # trackpad pero muy corto: no debe disparar
    time.sleep(0.35)
    if not state().get("transcribing"):
        s = state(); g = gesture()
        ok_neg = (not r_right["simulated"].get("recognized")) and (not r_short["simulated"].get("recognized")) and (not r_vert["simulated"].get("recognized")) and (not s.get("recording")) and g.get("detections", 0) == d2
        check("no disparan: derecha, corto, vertical ni rueda de ratón clásica", ok_neg, f"derecha={r_right['simulated'].get('recognized')} corto={r_short['simulated'].get('recognized')} vertical={r_vert['simulated'].get('recognized')} · recording={s.get('recording')} · detecciones {d2}→{g.get('detections')}")
    else:
        check("no disparan: derecha, corto, vertical ni rueda de ratón clásica", False, "quedó transcribiendo de un paso anterior")

    # ------------------------------------------------------------------ 4) panel abierto + cursor encima: dos deslizamientos reales
    post("/expand"); time.sleep(0.65)
    f = state()["frame"]
    if g0.get("cg_tap"):
        px, py = f["x"] + f["w"] / 2, 800 - (f["y"] + f["h"] / 2)          # sobre el chat (el tap ve todo)
    else:
        px, py = f["x"] + f["w"] / 2, 800 - (f["y"] + f["h"] - 14)         # sobre la cabecera (monitor local)
    move(px, py); time.sleep(0.35)
    time.sleep(1.05)
    d3 = gesture().get("detections", 0)
    swipe("left", 170, 12, 1)
    ok_a = wait_for(lambda: state().get("recording") is True, 2.0)
    g = gesture()
    check("panel abierto y cursor encima: deslizar ← enciende el micrófono", ok_a and g.get("detections", 0) == d3 + 1 and g.get("last", {}).get("decision") == "mic", f"zona={'chat' if g0.get('cg_tap') else 'cabecera'} · recording={state().get('recording')} · dx={g.get('last', {}).get('dx')} · overlay={state().get('voice_overlay')!r}")
    time.sleep(1.05)
    d4 = gesture().get("detections", 0)
    swipe("left", 175, 12, 1)
    ok_b = wait_for(lambda: state().get("recording") is False, 2.5)
    g = gesture()
    check("otro deslizamiento ← cierra y envía", ok_b and g.get("detections", 0) == d4 + 1 and g.get("last", {}).get("decision") == "mic", f"recording={state().get('recording')} · detecciones {d4}→{g.get('detections')}")
    wait_idle(0.4)

    # ------------------------------------------------------------------ 5) enfriamiento: doble deslizamiento inmediato
    post("/collapse"); time.sleep(0.45); move(*far_point()); time.sleep(0.4)
    time.sleep(1.05)
    d5 = gesture().get("detections", 0)
    post("/mic/gesture", {"simulate": "left"})
    ok_g1 = wait_for(lambda: state().get("recording") is True, 2.0)
    time.sleep(0.15)
    r2 = post("/mic/gesture", {"simulate": "left"})   # dentro del enfriamiento (0.9 s): no debe disparar
    time.sleep(0.3)
    still = state().get("recording") is True
    g_b = gesture()
    time.sleep(1.0)
    post("/mic/gesture", {"simulate": "left"})
    ok_g2 = wait_for(lambda: state().get("recording") is False, 2.5)
    g_c = gesture()
    check("enfriamiento: un segundo deslizamiento inmediato se ignora y el siguiente (tras 0.9 s) cierra", ok_g1 and ok_g2 and r2.get("simulated", {}).get("debounced") is True and still and g_b.get("detections", 0) == d5 + 1 and g_c.get("detections", 0) == d5 + 2, f"grabando={ok_g1} · rebote={r2.get('simulated', {}).get('debounced')} · detecciones tras el 2.º inmediato={g_b.get('detections', 0) - d5} · cierre={ok_g2} · detecciones {d5}→{g_c.get('detections')}")
    wait_idle(0.4)

    # ------------------------------------------------------------------ 6) interruptor desactivado
    post("/mic/gesture", {"enabled": False})
    time.sleep(1.05)
    d6 = gesture().get("detections", 0)
    r_off = post("/mic/gesture", {"simulate": "left"})
    time.sleep(0.2)
    swipe("left", 170, 12, 1)      # tampoco con eventos reales
    time.sleep(0.45)
    g = gesture(); s = state()
    check("interruptor desactivado: ni simulación ni deslizamiento real hacen nada", r_off.get("simulated", {}).get("ok") is False and not s.get("recording") and g.get("detections", 0) == d6, f"respuesta={r_off.get('simulated')} · recording={s.get('recording')} · detecciones {d6}→{g.get('detections')}")
    post("/mic/gesture", {"enabled": True})
    post("/collapse"); time.sleep(0.3); move(*far_point())
    g = gesture()
    check("estado final: activo, global, panel colapsado, sin grabar", g.get("enabled") and g.get("global") is True and g.get("monitoring") and not state().get("recording"), f"enabled={g.get('enabled')} · global={g.get('global')} · monitoring={g.get('monitoring')} · recording={state().get('recording')} · detecciones totales={g.get('detections')}")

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
