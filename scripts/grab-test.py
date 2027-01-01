#!/usr/bin/env python3
"""Prueba de agarre / arrastre / lugarcito de Nebu (regresión del bug «pegado entre la habitación y la pantalla»).

Reproduce el caso reportado y los bordes peligrosos con eventos REALES de mouse (CGEvent):
  1) sacar a Nebu del lugarcito MUY rápido (flick antes del click sostenido) → nunca queda pegado (5 veces)
  2) sacarlo con pulso + salto único y soltar casi de inmediato (3 veces)
  3) entrar y salir varias veces seguidas, lento y rápido, alternando arrastre y dock
  4) soltar en bordes y esquinas (incluida la franja entre el lugarcito y la pantalla): siempre visible
     y dentro del visibleFrame; luego se puede volver a agarrar desde donde quedó
  5) mouseUp perdido (el evento no llega al controlador) → el vigilante suelta a Nebu y lo deja flotando
  6) reloj de 60 fps detenido en pleno agarre → el vigilante mantiene el arrastre y completa el asiento
  7) guardar la pieza y restaurarla sigue funcionando

Uso: python3 scripts/grab-test.py   (con Nebu.app v0.50+ en marcha; mueve el cursor real y lo restaura)
"""
import json, os, subprocess, sys, time, urllib.request

P = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
HELPER_SRC = "/tmp/nebu_grab_test_cur.swift"
HELPER = "/tmp/nebu_grab_test_cur"

CUR_SWIFT = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
func post(_ src: CGEventSource?, _ type: CGEventType, _ p: CGPoint) {
    if let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left) { e.post(tap: .cghidEventTap) }
}
func d(_ i: Int) -> Double { Double(a[i])! }
let src = CGEventSource(stateID: .hidSystemState)
if a[1] == "pos" {
    if let p = CGEvent(source: nil)?.location { print("\(p.x) \(p.y)") }
} else if a[1] == "move" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); post(src, .mouseMoved, p); usleep(25000)
} else if a[1] == "down" {
    let p = CGPoint(x: d(2), y: d(3)); CGAssociateMouseAndMouseCursorPosition(1); CGWarpMouseCursorPosition(p); post(src, .mouseMoved, p); usleep(70000); post(src, .leftMouseDown, p); usleep(25000)
} else if a[1] == "drag" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); post(src, .leftMouseDragged, p); usleep(18000)
} else if a[1] == "up" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); usleep(20000); post(src, .leftMouseUp, p); usleep(25000)
} else if a[1] == "warp" {
    let p = CGPoint(x: d(2), y: d(3)); CGWarpMouseCursorPosition(p); post(src, .mouseMoved, p); usleep(60000)
}
'''


def req(path, data=None, timeout=8):
    r = urllib.request.Request(P + path) if data is None else urllib.request.Request(
        P + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f:
        return json.load(f)


def state():
    return req("/state")


def lugar():
    return req("/lugarcito")


def post(path, data=None):
    return req(path, data or {})


def inp(*args):
    subprocess.run([HELPER] + [str(a) for a in args], check=True)


def wait_for(fn, timeout=3.0, step=0.05):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


def compile_helper():
    open(HELPER_SRC, "w").write(CUR_SWIFT)
    subprocess.run(["swiftc", "-O", HELPER_SRC, "-o", HELPER], check=True, capture_output=True)


def screen_height():
    return float(lugar()["boxes"][0]["screen_frame"][3])


def visible_frame():
    code = ("import AppKit; let p = NSPoint(x: NSScreen.main!.frame.midX, y: NSScreen.main!.frame.midY); "
            "let s = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main!; "
            "let v = s.visibleFrame; print(v.minX, v.minY, v.width, v.height)")
    out = subprocess.run(["swift", "-e", code], capture_output=True, text=True, timeout=60).stdout.strip().split()
    return tuple(float(x) for x in out[:4])


results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail, flush=True)


def docked():
    return bool(lugar().get("docked")) and bool(state().get("docked_at_home"))


def dock():
    if state().get("collapsed") is not True:
        post("/collapse"); wait_for(lambda: state().get("collapsed") is True)
        time.sleep(0.25)
    if lugar().get("docked"):
        post("/lugarcito/call"); wait_for(lambda: not lugar().get("docked"), 2.0)
        time.sleep(0.45)
    post("/lugarcito/dock")
    ok = wait_for(lambda: docked() and lugar().get("grab_state") == "idle" and not lugar().get("grab_busy"), 3.0, 0.05)
    time.sleep(0.55)  # aterrizaje / decisión inicial
    return ok


def room_pet_cg(H):
    l = lugar(); b = l["boxes"][0]
    hx, hy, hw, hh = b["pet_hit"]
    return (hx + hw / 2, H - (hy + hh / 2))


def panel_pet_cg(H):
    s = state(); f = s["frame"]
    sx, sy = s["hit_pet_sample"]
    return (f["x"] + sx, H - (f["y"] + sy))


def float_ok(frame, vis, tol=0.7):
    x, y, w, h = frame["x"], frame["y"], frame["w"], frame["h"]
    vx, vy, vw, vh = vis
    return x >= vx - tol and y >= vy - tol and x + w <= vx + vw + tol and y + h <= vy + vh + tol


def summary():
    s = state(); l = lugar()
    return (f"grab={l.get('grab_state')} busy={l.get('grab_busy')} timer={l.get('held_timer_running')} "
            f"lug_docked={l.get('docked')} stored={l.get('stored')} | panel: collapsed={s.get('collapsed')} "
            f"docked_at_home={s.get('docked_at_home')} visible={s.get('visible')} frame={s.get('frame')} "
            f"held={[round(v, 1) for v in l.get('held_center', [])]}")


# ----------------------------------------------------------------------------------------------
def case_fast_flicks(H, vis):
    okn = 0; details = []
    for i in range(5):
        if not dock():
            details.append(f"#{i+1}: no ancló"); continue
        x, y = room_pet_cg(H)
        inp("move", x, y); time.sleep(0.32)
        inp("down", x, y); time.sleep(0.04)
        inp("drag", 1000, 520); time.sleep(0.03)
        inp("drag", 900, 450); time.sleep(0.05)
        inp("up", 900, 450)
        done = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("docked") and not lugar().get("grab_busy"), 2.0, 0.04)
        time.sleep(0.25)
        s = state(); l = lugar()
        ok = (done and not l.get("docked") and not s.get("docked_at_home") and s.get("collapsed") is True and s.get("visible") is True
              and l.get("held_timer_running") is False and l.get("grab_state") == "idle" and float_ok(s["frame"], vis))
        if ok: okn += 1
        else: details.append(f"#{i+1}: {summary()}")
    check("sacar a Nebu MUY rápido del lugarcito (flick) nunca lo deja pegado (5/5)", okn == 5,
          f"{okn}/5 · " + ("; ".join(details) if details else f"último: {summary()}"))


def case_hold_and_jump(H, vis):
    okn = 0; details = []
    for i in range(3):
        if not dock():
            details.append(f"#{i+1}: no ancló"); continue
        x, y = room_pet_cg(H)
        inp("move", x, y); time.sleep(0.32)
        inp("down", x, y); time.sleep(0.32)
        inp("drag", 700, 300); time.sleep(0.02)
        inp("up", 700, 300)
        done = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("docked") and not lugar().get("grab_busy"), 2.0, 0.04)
        time.sleep(0.2)
        s = state(); l = lugar()
        ok = done and not s.get("docked_at_home") and s.get("visible") is True and s.get("collapsed") is True and l.get("grab_state") == "idle" and float_ok(s["frame"], vis)
        if ok: okn += 1
        else: details.append(f"#{i+1}: {summary()}")
    check("sacar con click sostenido + salto único y soltar casi inmediato (3/3)", okn == 3,
          f"{okn}/3 · " + ("; ".join(details) if details else f"último: {summary()}"))


def case_enter_leave_cycles(H, vis):
    okn = 0; details = []; trials = []
    for i in range(4):
        # --- salir: alterna lento (pasos) y rápido (flick)
        if not dock():
            details.append(f"ciclo {i+1}: no ancló"); break
        x, y = room_pet_cg(H)
        inp("move", x, y); time.sleep(0.32)
        if i % 2 == 0:
            inp("down", x, y); time.sleep(0.31)
            for k in range(1, 9):
                t = k / 8.0
                inp("drag", round(x + (760 - x) * t, 1), round(y + (360 - y) * t, 1)); time.sleep(0.025)
            time.sleep(0.1); inp("up", 760, 360); mode = "lento"
        else:
            inp("down", x, y); time.sleep(0.04)
            inp("drag", 1000, 520); time.sleep(0.03); inp("drag", 820, 380); time.sleep(0.04)
            inp("up", 820, 380); mode = "rápido"
        left = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("docked") and not lugar().get("grab_busy"), 2.0, 0.04)
        time.sleep(0.3)
        s1 = state(); l1 = lugar()
        if not (left and not s1.get("docked_at_home") and s1.get("visible") and s1.get("collapsed") and float_ok(s1["frame"], vis) and l1.get("grab_state") == "idle"):
            details.append(f"ciclo {i+1} ({mode}) al salir: {summary()}"); break
        # --- volver a entrar ARRASTRANDO desde flotante hasta la habitación
        px, py = panel_pet_cg(H)
        rx, ry = room_pet_cg(H)
        inp("move", px, py); time.sleep(0.32)
        inp("down", px, py); time.sleep(0.30)
        for k in range(1, 11):
            t = k / 10.0
            inp("drag", round(px + (rx - px) * t, 1), round(py + (ry - py) * t, 1)); time.sleep(0.025)
        time.sleep(0.15); inp("up", rx, ry)
        back = wait_for(lambda: docked() and lugar().get("grab_state") == "idle" and not lugar().get("grab_busy"), 2.5, 0.05)
        time.sleep(0.25)
        s2 = state(); l2 = lugar()
        if not (back and l2.get("docked") and s2.get("docked_at_home") and l2.get("grab_state") == "idle" and l2.get("held_timer_running") is False):
            details.append(f"ciclo {i+1} ({mode}) al volver: {summary()}"); break
        okn += 1; trials.append(f"{mode} ✓")
    check("entrar/salir 4 veces seguidas (lento y rápido, saliendo del rincón y volviendo arrastrando) sin quedar pegado", okn == 4,
          f"{okn}/4 · " + (" ".join(trials) if trials else "") + (" · " + "; ".join(details) if details else ""))


def case_edges(H, vis):
    okn = 0; details = []; docked_count = 0; floating_count = 0
    drops = [(6, 6), (1274, 6), (6, 794), (640, 798), (640, 4), (4, 420), (1276, 480), (1030, 640), (990, 600), (1050, 560)]
    for (dx, dy) in drops:
        if not dock():
            details.append(f"({dx},{dy}): no ancló"); continue
        x, y = room_pet_cg(H)
        inp("move", x, y); time.sleep(0.3)
        inp("down", x, y); time.sleep(0.31)
        for k in range(1, 7):
            t = k / 6.0
            inp("drag", round(x + (dx - x) * t, 1), round(y + (dy - y) * t, 1)); time.sleep(0.02)
        time.sleep(0.08); inp("up", dx, dy)
        done = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("grab_busy"), 2.0, 0.04)
        time.sleep(0.3)
        s = state(); l = lugar()
        # Un punto cerca del rincón puede quedar magnetizado y volver al sillón; ambos finales son válidos
        # siempre que el estado sea consistente y la ventana (píldora o mascota) quede dentro del área útil.
        if l.get("docked") is True:
            good = (done and l.get("docked") is True and s.get("docked_at_home") is True and s.get("collapsed") is True
                    and s.get("visible") is True and float_ok(s["frame"], vis) and l.get("grab_state") == "idle" and l.get("held_timer_running") is False)
            tag = "vuelve al lugarcito"
            docked_count += 1
        else:
            good = (done and l.get("docked") is False and s.get("docked_at_home") is False and s.get("collapsed") is True
                    and s.get("visible") is True and float_ok(s["frame"], vis) and l.get("grab_state") == "idle" and l.get("held_timer_running") is False)
            tag = "queda flotando dentro del visibleFrame"
            floating_count += 1
        if good: okn += 1
        else: details.append(f"({dx},{dy}) [{tag}]: {summary()}")
    check("soltar en bordes/esquinas y en la franja entre el lugarcito y la pantalla: siempre visible y alcanzable (10/10)", okn == len(drops) and floating_count >= 6,
          f"{okn}/{len(drops)} válidos ({floating_count} flotando en bordes, {docked_count} magnetizados al rincón) · " + ("; ".join(details) if details else "todos dentro del área útil"))


def case_reachable_after_edge(H, vis):
    # Tras los bordes, Nebu quedó flotando (último drop 1050,560 fuera de zona). Intentar agarrarlo de nuevo.
    if docked():
        post("/lugarcito/call"); wait_for(lambda: not lugar().get("docked"), 2.0); time.sleep(0.4)
    s = state(); l = lugar()
    if not (s.get("visible") and s.get("collapsed") and not s.get("docked_at_home") and float_ok(s["frame"], vis) and l.get("grab_state") == "idle"):
        check("tras soltar en el borde, Nebu se puede volver a agarrar y arrastrar", False, "estado previo inesperado: " + summary()); return
    px, py = panel_pet_cg(H)
    inp("move", px, py); time.sleep(0.32)
    inp("down", px, py); time.sleep(0.3)
    l_held = lugar()
    held = l_held.get("grab_state") == "held" and "panel" in str(l_held.get("held_source"))
    for k in range(1, 7):
        t = k / 6.0
        inp("drag", round(px + (640 - px) * t, 1), round(py + (420 - py) * t, 1)); time.sleep(0.025)
    time.sleep(0.1); inp("up", 640, 420)
    done = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("grab_busy"), 2.0, 0.04)
    time.sleep(0.3)
    s2 = state()
    good = held and done and s2.get("visible") and s2.get("collapsed") and not s2.get("docked_at_home") and float_ok(s2["frame"], vis)
    check("tras soltar en el borde, Nebu se puede volver a agarrar y arrastrar (alcanzable)", good,
          f"held={held} ({l_held.get('held_source')}) · {summary()}")


def case_lost_mouseup(H, vis):
    if not dock(): check("mouseUp perdido: el vigilante suelta a Nebu", False, "no ancló"); return
    x, y = room_pet_cg(H)
    inp("move", x, y); time.sleep(0.3)
    inp("down", x, y); time.sleep(0.04)
    inp("drag", 1000, 520); time.sleep(0.04)
    inp("drag", 900, 450); time.sleep(0.06)
    before = lugar()
    post("/lugarcito/selftest", {"swallow_next_mouseup": True})
    inp("up", 900, 450)  # el mouseUp se pierde a propósito: el controlador no lo recibe
    t0 = time.time()
    done = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("docked") and not lugar().get("grab_busy"), 1.6, 0.04)
    dt = time.time() - t0
    time.sleep(0.3)
    s = state(); l = lugar()
    good = (before.get("grab_state") == "held" and done and not s.get("docked_at_home") and s.get("visible") is True
            and s.get("collapsed") is True and float_ok(s["frame"], vis) and l.get("grab_state") == "idle" and l.get("held_timer_running") is False)
    check("mouseUp perdido en pleno agarre: el vigilante suelta a Nebu (~0,2 s) y lo deja flotando visible", good,
          f"held_antes={before.get('grab_state')} · suelto_en={dt:.2f}s · {summary()}")


def case_timer_stopped(H, vis):
    if not dock(): check("reloj de 60 fps detenido: el vigilante mantiene el arrastre y completa el asiento", False, "no ancló"); return
    x, y = room_pet_cg(H)
    inp("move", x, y); time.sleep(0.3)
    inp("down", x, y); time.sleep(0.04)
    inp("drag", 1100, 600); time.sleep(0.06)
    b0 = lugar()
    post("/lugarcito/selftest", {"stop_held_timer": True})
    time.sleep(0.06)
    mid = lugar()
    pts = [(1000, 520), (950, 490), (900, 450)]
    for (px, py) in pts:
        inp("drag", px, py); time.sleep(0.17)
    after = lugar()
    # el objetivo debe alcanzar el cursor (cocoa y = H - py + 12) y el centro debe haberse movido con el vigilante
    exp_x, exp_y = 900.0, (H - 450.0) + 12.0
    tgt = after.get("held_target", [0, 0]); c0 = b0.get("held_center", [0, 0]); c1 = after.get("held_center", [0, 0])
    moved = ((c1[0] - c0[0]) ** 2 + (c1[1] - c0[1]) ** 2) ** 0.5
    followed = abs(tgt[0] - exp_x) < 12 and abs(tgt[1] - exp_y) < 16
    inp("up", 900, 450)
    done = wait_for(lambda: lugar().get("grab_state") == "idle" and not lugar().get("docked") and not lugar().get("grab_busy"), 2.0, 0.04)
    time.sleep(0.3)
    s = state(); l = lugar()
    good = (b0.get("grab_state") == "held" and mid.get("held_timer_running") is False and after.get("grab_state") == "held"
            and followed and moved > 60 and done and not s.get("docked_at_home") and s.get("collapsed") and s.get("visible") and float_ok(s["frame"], vis) and l.get("grab_state") == "idle")
    check("reloj de 60 fps detenido en pleno agarre: el vigilante mantiene el arrastre (sigue al cursor) y completa el asiento", good,
          f"timer_antes={b0.get('held_timer_running')} tras_stop={mid.get('held_timer_running')} · estado={after.get('grab_state')} · target={[round(v,1) for v in tgt]} esperado≈({exp_x:.0f},{exp_y:.0f}) · centro {[round(v,1) for v in c0]}→{[round(v,1) for v in c1]} ({moved:.0f} pt) · final {summary()}")


def case_store_restore(H, vis):
    if not dock(): check("guardar la pieza y restaurarla", False, "no ancló"); return
    r = post("/lugarcito/store")
    started = bool(r.get("started"))
    stored = wait_for(lambda: lugar().get("stored") is True and not lugar().get("storing") and lugar().get("grab_state") == "idle", 4.0, 0.05)
    time.sleep(0.4)
    s = state(); l = lugar()
    ok_store = started and stored and l.get("stored") is True and not l.get("docked") and not s.get("docked_at_home") and s.get("collapsed") and s.get("visible") and float_ok(s["frame"], vis) and l.get("grab_state") == "idle"
    r2 = post("/lugarcito/restore")
    restored = wait_for(lambda: docked() and lugar().get("stored") is False and lugar().get("grab_state") == "idle" and not lugar().get("grab_busy"), 3.0, 0.05)
    time.sleep(0.4)
    s2 = state(); l2 = lugar()
    ok_restore = restored and l2.get("docked") is True and l2.get("stored") is False and s2.get("docked_at_home") is True and s2.get("collapsed") is True and l2.get("grab_state") == "idle"
    check("guardar en su pieza y restaurar sigue funcionando", ok_store and ok_restore,
          f"guardar: started={started} stored={stored} -> {summary_short(l, s)} · restaurar: {restored} -> {summary_short(l2, s2)}")


def case_pill_drag_with_refresh(H, vis):
    # Arrastrar la píldora (Nebu flotante) mientras llega un refreshUI() en medio (p. ej. estado del agente):
    # la ventana no debe volver al punto de partida (colisión layoutViews vs dragPanel).
    if docked():
        post("/lugarcito/call"); wait_for(lambda: not lugar().get("docked"), 2.0); time.sleep(0.45)
    if state().get("collapsed") is not True:
        post("/collapse"); wait_for(lambda: state().get("collapsed") is True); time.sleep(0.3)
    s = state(); f = s["frame"]; pl = s["hit_pill"]; orb = s["hit_orb"]
    vx, vy, vw, vh = vis
    dx = 70.0 if f["x"] + f["w"] + 80 <= vx + vw else -70.0
    bx = f["x"] + pl[0] + 56
    by = H - (f["y"] + pl[1] + pl[3] / 2)
    pet0 = f["x"] + orb[0] + orb[2] / 2
    inp("move", round(bx, 1), round(by, 1)); time.sleep(0.32)
    inp("down", round(bx, 1), round(by, 1)); time.sleep(0.03)
    for k in range(1, 7):
        inp("drag", round(bx + dx * k / 12, 1), round(by, 1)); time.sleep(0.016)
    # refreshUI en pleno arrastre (equivale a un cambio de estado/reacción/plan del agente)
    post("/say", {"kind": "status", "text": "Prueba de arrastre en curso"})
    time.sleep(0.03)
    for k in range(7, 13):
        inp("drag", round(bx + dx * k / 12, 1), round(by, 1)); time.sleep(0.016)
    time.sleep(0.06)
    inp("up", round(bx + dx, 1), round(by, 1))
    time.sleep(0.35)
    s2 = state(); f2 = s2["frame"]; orb2 = s2["hit_orb"]
    pet1 = f2["x"] + orb2[0] + orb2[2] / 2
    moved = pet1 - pet0
    good = abs(moved - dx) < 3 and s2.get("collapsed") is True and not s2.get("docked_at_home") and s2.get("visible") is True and float_ok(f2, vis)
    post("/say", {"kind": "status", "text": "Nebu · en espera"}); time.sleep(0.15)
    check("arrastrar la píldora con un refreshUI() en medio no devuelve la ventana al punto de partida", good,
          f"delta esperado={dx:+.0f} pt · movido={moved:+.1f} pt · frame {f['x']:.0f}→{f2['x']:.0f} · {summary()}")


def summary_short(l, s):
    return f"lug_docked={l.get('docked')} stored={l.get('stored')} panel_docked={s.get('docked_at_home')} collapsed={s.get('collapsed')} frame={s.get('frame')}"


def main():
    compile_helper()
    orig = subprocess.run([HELPER, "pos"], capture_output=True, text=True).stdout.strip()
    H = screen_height()
    vis = visible_frame()
    print(f"— pantalla {H:.0f} pt · visibleFrame={vis} · cursor original={orig}", flush=True)
    # punto de partida: flotando, colapsado
    if not state().get("collapsed"):
        post("/collapse"); wait_for(lambda: state().get("collapsed") is True); time.sleep(0.3)
    if lugar().get("docked"):
        post("/lugarcito/call"); wait_for(lambda: not lugar().get("docked"), 2.0); time.sleep(0.45)
    try:
        case_fast_flicks(H, vis)
        case_hold_and_jump(H, vis)
        case_enter_leave_cycles(H, vis)
        case_edges(H, vis)
        case_reachable_after_edge(H, vis)
        case_lost_mouseup(H, vis)
        case_timer_stopped(H, vis)
        case_store_restore(H, vis)
        case_pill_drag_with_refresh(H, vis)
    finally:
        # restaurar cursor del usuario y dejar el panel colapsado
        try:
            if orig:
                ox, oy = orig.split()[:2]
                inp("warp", ox, oy)
        except Exception:
            pass
        try:
            if not state().get("collapsed"):
                post("/collapse"); time.sleep(0.3)
        except Exception:
            pass
    ok = sum(1 for _, o, _ in results if o)
    print(f"\n{ok}/{len(results)} pruebas de agarre/lugarcito OK")
    return 0 if ok == len(results) else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        import traceback
        traceback.print_exc()
        print("❌ prueba interrumpida:", e)
        try:
            post("/lugarcito/selftest", {"swallow_next_mouseup": False})
        except Exception:
            pass
        sys.exit(2)
