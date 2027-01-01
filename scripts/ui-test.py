#!/usr/bin/env python3
"""Pruebas de UI de Nebu: panel (colapsar/expandir), hitbox precisa por silueta,
libertad de movimiento (arrastre real, techo), turbo, avisos, ventanas auxiliares y anotaciones.
Restaura el estado (colapsado/turbo/posición) y el cursor del usuario al terminar."""
import json, os, subprocess, sys, time, urllib.request, pathlib
ROOT = pathlib.Path(__file__).resolve().parent.parent
PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
BACKEND = os.environ.get("NEBU_BACKEND_URL", "http://127.0.0.1:47821")

def req(url, data=None, timeout=8):
    r = urllib.request.Request(url) if data is None else urllib.request.Request(url, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f: return json.load(f)
def get_state(): return req(PANEL + "/state")
def post(path, data=None): return req(PANEL + path, data or {})

results = []
def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail)

def wait_for(fn, timeout=2.5):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn(): return True
        except Exception: pass
        time.sleep(0.06)
    return False

# Herramienta nativa: leer cursor, teclas sintéticas, mover cursor y arrastrar con eventos reales (se restaura al final).
CUR_SWIFT = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
func post(_ src: CGEventSource?, _ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left) {
    if let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: button) { e.post(tap: .cghidEventTap) }
}
if a[1] == "pos" {
    if let p = CGEvent(source: nil)?.location { print("\(p.x) \(p.y)") }
} else if a[1] == "key" {
    let code = CGKeyCode(UInt16(a[2])!)
    let flags: CGEventFlags = a[3] == "opt" ? .maskAlternate : []
    let down = a[4] == "down"
    let src = CGEventSource(stateID: .hidSystemState)
    if let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down) { e.flags = flags; e.post(tap: .cghidEventTap) }
    usleep(60000)
} else if a[1] == "warp" {
    let p = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
    CGAssociateMouseAndMouseCursorPosition(1)
    CGWarpMouseCursorPosition(p)
    post(nil, .mouseMoved, p)
    usleep(90000)
} else if a[1] == "drag" {
    let x1 = Double(a[2])!, y1 = Double(a[3])!, x2 = Double(a[4])!, y2 = Double(a[5])!
    let steps = max(4, Int(a.count > 6 ? a[6] : "24") ?? 24)
    let src = CGEventSource(stateID: .hidSystemState)
    let p1 = CGPoint(x: x1, y: y1)
    CGAssociateMouseAndMouseCursorPosition(1)
    CGWarpMouseCursorPosition(p1)
    post(src, .mouseMoved, p1); usleep(120000)
    post(src, .leftMouseDown, p1); usleep(90000)
    if steps > 0 {
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let p = CGPoint(x: x1 + (x2 - x1) * t, y: y1 + (y2 - y1) * t)
            CGWarpMouseCursorPosition(p)
            post(src, .leftMouseDragged, p)
            usleep(12000)
        }
    }
    usleep(90000)
    let p2 = CGPoint(x: x2, y: y2)
    post(src, .leftMouseUp, p2)
    usleep(120000)
} else if a[1] == "click" {
    // clic corto de verdad (~55 ms): no alcanza el umbral de agarre de Nebu (190 ms)
    let p = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
    let src = CGEventSource(stateID: .hidSystemState)
    CGAssociateMouseAndMouseCursorPosition(1)
    CGWarpMouseCursorPosition(p)
    post(src, .mouseMoved, p); usleep(90000)
    post(src, .leftMouseDown, p); usleep(55000)
    post(src, .leftMouseUp, p); usleep(30000)
} else if a[1] == "scroll" {
    // rueda/trackpad sintético en un punto (para el desplazamiento interno de la tarjeta de texto)
    let x = Double(a[2])!, y = Double(a[3])!, dy = Double(a[4])!
    let steps = max(1, Int(a[5])!)
    let src = CGEventSource(stateID: .hidSystemState)
    let p = CGPoint(x: x, y: y)
    func sp(_ phase: Int64, _ d: Double) {
        guard let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1, wheel1: Int32(d), wheel2: 0, wheel3: 0) else { return }
        e.location = p
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: d)
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(d))
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        e.post(tap: .cghidEventTap)
    }
    sp(1, 0); usleep(15000)
    for _ in 0..<steps { sp(2, dy / Double(steps)); usleep(12000) }
    usleep(10000); sp(4, 0); usleep(80000)
}
'''
cur_bin = "/tmp/nebu_ui_cursor"
try:
    src = "/tmp/nebu_ui_cursor.swift"
    open(src, "w").write(CUR_SWIFT)
    subprocess.run(["swiftc", "-O", src, "-o", cur_bin], check=True, capture_output=True)
except Exception as e:
    print("⚠ no pude compilar el helper de cursor para probar la hitbox:", e)

def cursor_pos():
    return tuple(map(float, subprocess.run([cur_bin, "pos"], capture_output=True, text=True).stdout.split()))
def cursor_warp(x, y):
    subprocess.run([cur_bin, "warp", f"{x:.2f}", f"{y:.2f}"], capture_output=True)
def cursor_drag(x1, y1, x2, y2, steps=22):
    subprocess.run([cur_bin, "drag", f"{x1:.2f}", f"{y1:.2f}", f"{x2:.2f}", f"{y2:.2f}", str(steps)], capture_output=True)
def cursor_scroll(x, y, dy, steps=6):
    subprocess.run([cur_bin, "scroll", f"{x:.2f}", f"{y:.2f}", f"{dy:.2f}", str(steps)], capture_output=True)
    time.sleep(0.25)
def cursor_click(x, y):
    subprocess.run([cur_bin, "click", f"{x:.2f}", f"{y:.2f}"], capture_output=True)

# Alto de pantalla (puntos) y área útil del panel
try:
    scr = json.loads(subprocess.run([str(ROOT / "bin/skydive-helper"), "screens"], capture_output=True, text=True).stdout)
    SCREEN_H = float(scr["screens"][0]["height"])
except Exception:
    SCREEN_H = 800.0

def root_to_cg(st, rx, ry):
    """Coordenadas raíz (origen abajo-izquierda) → coordenadas CG (origen arriba-izquierda)."""
    f = st["frame"]
    return (f["x"] + rx, SCREEN_H - (f["y"] + ry))

def frame_top(st):
    f = st["frame"]; return f["y"] + f["h"]

def pet_screen_rect(st):
    f = st["frame"]; orb = st["hit_orb"]
    return (f["x"] + orb[0], f["y"] + orb[1], orb[2], orb[3])

def pill_screen_rect(st):
    f = st["frame"]; pill = st["hit_pill"]
    return (f["x"] + pill[0], f["y"] + pill[1], pill[2], pill[3])

def find_transparent_point(st):
    """Punto de la ventana colapsada que no cae ni sobre la silueta de la mascota ni sobre la píldora."""
    f = st["frame"]; orb = st["hit_orb"]
    fw, fh = f["w"], f["h"]
    cands = [
        (orb[0] - 5.0, orb[1] + orb[3] / 2),
        (orb[0] + orb[2] + 5.0, orb[1] + orb[3] / 2),
        (orb[0] + 1.0, orb[1] - 2.0),
        (orb[0] + orb[2] - 1.0, orb[1] - 2.0),
    ]
    hole = st.get("hit_pet_hole") or []
    if hole: cands.append((hole[0], hole[1]))
    for c in cands:
        if c[0] < 1 or c[0] > fw - 1 or c[1] < 1 or c[1] > fh - 1: continue
        d = post("/debug/hit", {"x": c[0], "y": c[1]})
        if d.get("inside") is False: return c
    return (max(1.0, orb[0] - 5.0), orb[1] + orb[3] / 2)

def wait_hover_state(ignores, hovering, timeout=1.8):
    return wait_for(lambda: (lambda s: s.get("hit_ignores_mouse") is ignores and s.get("hit_hovering") is hovering)(get_state()), timeout)

_pre = get_state()
_was_docked = bool(_pre.get("docked_at_home"))
if _was_docked:
    # Las pruebas de UI miden la mascota flotante (hitbox, arrastre, tarjeta de voz): si está en su lugarcito, se saca un momento.
    post("/lugarcito/call", {})
    wait_for(lambda: get_state().get("docked_at_home") is False, 3.0)
    time.sleep(0.3)
st0 = get_state()
orig_collapsed = bool(st0.get("collapsed")); orig_turbo = bool(st0.get("turbo"))
orig_cursor = cursor_pos() if os.path.exists(cur_bin) else None
orig_frame = st0.get("frame", {})
orig_orb = st0.get("hit_orb") or [orig_frame.get("w", 0) / 2, 0, 1, 1]
orig_pet_cx = float(orig_frame.get("x", 0)) + float(orig_orb[0]) + float(orig_orb[2]) / 2
orig_top = float(orig_frame.get("y", 0)) + float(orig_frame.get("h", 0))
orig_effort = st0.get("nebu_effort", "default")
try:
    # Estado inicial limpio para la mascota: colapsado y en reposo (animación de esfuerzo actual)
    post("/say", {"text": "Nebu · en espera", "kind": "info"})
    post("/collapse")
    wait_for(lambda: get_state().get("collapsed") and get_state().get("nebu_displayed", "").startswith("nebu_esfuerzo_"), 2.5)
    time.sleep(0.25)

    # 1) colapsado compacto / expandido / restaurar
    st = get_state(); f = st.get("frame", {}); orb = st.get("hit_orb", [0, 0, 0, 0]); pill0 = st.get("hit_pill", [0, 0, 0, 0])
    win_top = frame_top(st); orb_top = orb[1] + orb[3]   # hit_orb está en coords de la ventana (base 0 = fondo)
    col_w = max(orb[2], pill0[2])
    col_pet_cx = f.get("x", 0) + orb[0] + orb[2] / 2
    # Caja canónica fija: la mascota ocupa siempre una celda de 120×120 pt; la ventana es esa caja + píldora.
    ok = (st.get("collapsed") and 145 <= f.get("h", 0) <= 152 and abs(orb[2] - 120) < 0.1 and abs(orb[3] - 120) < 0.1
          and abs(orb_top - f.get("h", 0)) <= 0.75 and abs(f.get("w", 999) - col_w) < 0.6 and f.get("w", 999) <= 321)
    check("panel colapsado compacto (caja canónica 120×120 + píldora)", ok, f"{f.get('w'):.0f}x{f.get('h'):.0f} · caja {orb[2]:.0f}x{orb[3]:.0f} · aire superior={abs(orb_top - f.get('h', 0)):.2f} pt · ancho={col_w:.0f}")
    col_top = win_top

    post("/expand")
    ok = wait_for(lambda: (lambda s: (not s.get("collapsed")) and s.get("frame", {}).get("w") == 380 and s.get("frame", {}).get("h") == 430)(get_state()), 2.0)
    st = get_state(); f = st.get("frame", {})
    d_center = post("/debug/hit", {"x": f.get("w", 0) / 2, "y": f.get("h", 0) / 2})
    d_corner = post("/debug/hit", {"x": 1, "y": 1})
    check("panel expandido 380x430", ok, f"{f.get('w')}x{f.get('h')}")
    check("hitbox expandida: dentro sí, esquina redondeada no", d_center.get("in_panel") is True and d_corner.get("inside") is False, f"centro={d_center.get('in_panel')} esquina={d_corner.get('inside')}")
    # la tarjeta grande desplegada debe verse ~75 % opaca (antes 0,58): menos transparente y más legible
    ok_a = wait_for(lambda: abs(float(get_state().get("panel_alpha") or 0) - 0.75) < 0.03, 2.2)
    st_a = get_state()
    check("panel expandido ~75 % opaco (menos transparente)", ok_a and abs(float(st_a.get("expanded_panel_alpha") or 0) - 0.75) < 0.001 and abs(float(st_a.get("panel_alpha") or 0) - 0.75) < 0.03,
          f"expanded_panel_alpha={st_a.get('expanded_panel_alpha')} · panel_alpha={float(st_a.get('panel_alpha') or 0):.2f}")

    post("/collapse")
    ok = wait_for(lambda: (lambda s: s.get("collapsed") and abs(frame_top(s) - col_top) < 1.0 and abs((pet_screen_rect(s)[0] + pet_screen_rect(s)[2] / 2) - col_pet_cx) < 1.0)(get_state()), 2.0)
    st = get_state(); pr = pet_screen_rect(st)
    check("colapsar restaura posición (mismo techo y centro de mascota)", ok, f"mascota cx={pr[0] + pr[2] / 2:.0f} techo={frame_top(st)}")

    # 2) hitbox lógica: silueta real de la mascota + píldora; lo transparente pasa
    st = get_state(); f = st.get("frame", {}); orb = st.get("hit_orb", [0, 0, 0, 0]); pill = st.get("hit_pill", [0, 0, 0, 0])
    sample = st.get("hit_pet_sample") or [orb[0] + orb[2] / 2, orb[1] + orb[3] / 2]
    hole = st.get("hit_pet_hole") or []
    fw, fh = f.get("w", 157), f.get("h", 104)
    trans = find_transparent_point(st)             # zona transparente real de la ventana compacta
    pill_pt = (pill[0] + pill[2] * 0.45, pill[1] + pill[3] / 2)
    d_sample = post("/debug/hit", {"x": sample[0], "y": sample[1]})
    d_trans = post("/debug/hit", {"x": trans[0], "y": trans[1]})
    d_pill = post("/debug/hit", {"x": pill_pt[0], "y": pill_pt[1]})
    d_hole = post("/debug/hit", {"x": hole[0], "y": hole[1]}) if hole else {"inside": False}
    ok = d_sample.get("in_pet") is True and d_trans.get("inside") is False and d_pill.get("in_pill") is True and d_hole.get("inside") is False
    check("hitbox lógica: muestra/hueco/píldora/transparente", ok, f"muestra={d_sample.get('in_pet')} hueco={d_hole.get('inside')} píldora={d_pill.get('in_pill')} esquina={d_trans.get('inside')}")

    if os.path.exists(cur_bin):
        px, py = root_to_cg(st, *trans)
        cursor_warp(px, py)
        ok = wait_hover_state(True, False, 1.6)
        check("hitbox: zona transparente deja pasar clic", ok, f"ignores={get_state().get('hit_ignores_mouse')}")

        if hole:
            hx, hy = root_to_cg(st, hole[0], hole[1])
            cursor_warp(hx, hy)
            ok = wait_hover_state(True, False, 1.6)
            check("hitbox: hueco transparente dentro de la caja de la mascota pasa", ok, f"ignores={get_state().get('hit_ignores_mouse')} hover={get_state().get('hit_hovering')}")

        sx, sy = root_to_cg(st, sample[0], sample[1])
        cursor_warp(sx, sy)
        ok = wait_hover_state(False, True, 1.8)
        check("hitbox: mascota (píxeles visibles) captura y activa hover", ok, f"ignores={get_state().get('hit_ignores_mouse')} hover={get_state().get('hit_hovering')}")

        lx, ly = root_to_cg(st, *pill_pt)
        cursor_warp(lx, ly)
        ok = wait_hover_state(False, True, 1.8)
        check("hitbox: píldora captura", ok, f"ignores={get_state().get('hit_ignores_mouse')}")

        cursor_warp(px, py)
        ok = wait_hover_state(True, False, 1.6)
        check("hitbox: vuelve a dejar pasar al salir", ok, f"ignores={get_state().get('hit_ignores_mouse')}")

        # 2b) movimiento de la ventana: la píldora es el asa (arrastrar a Nebu ahora lo agarra a él)
        #     El agarre de la mascota y su lugarcito se prueban en scripts/lugarcito-test.py
        ceiling = float(st.get("hit_bounds", {}).get("max_y", col_top))
        bounds = get_state().get("hit_bounds", {})
        min_x = float(bounds.get("min_x", 0)); max_x = float(bounds.get("max_x", 1280)); min_y = float(bounds.get("min_y", 60))

        def pill_drag_cg(s, local_x=None):
            pl = s.get("hit_pill", [0, 0, 0, 0])
            lx = (pl[0] + pl[2] - 84) if local_x == "right" else ((pl[0] + 22) if local_x == "left" else (pl[0] + 10 + 46))
            return root_to_cg(s, lx, pl[1] + pl[3] / 2)

        # a) bajar la ventana arrastrando desde la píldora (respetando el tope inferior útil)
        st = get_state(); f = st.get("frame", {})
        sx0, sy0 = pill_drag_cg(st)
        start_top, start_x = frame_top(st), f.get("x", 0)
        max_down = max(0.0, start_top - (min_y + float(f.get("h", 0))))
        want_down = min(150.0, max_down)
        cursor_warp(sx0, sy0); time.sleep(0.22); wait_hover_state(False, True, 1.5); time.sleep(0.1)
        cursor_drag(sx0, sy0, sx0, sy0 + want_down)
        time.sleep(0.3)
        st2 = get_state(); top2 = frame_top(st2); x2 = st2.get("frame", {}).get("x", 0)
        orb2 = st2.get("hit_orb", [0, 0, 0, 0])
        ok = abs((start_top - top2) - want_down) < 12 and abs((orb2[1] + orb2[3]) - st2.get("frame", {}).get("h", 0)) <= 0.75
        check("arrastre libre: la píldora mueve la ventana (y sigue pegada arriba)", ok, f"Δy={start_top - top2:.0f} pt (tope {want_down:.0f}) · x {start_x:.0f}→{x2:.0f}")

        # b) subir hasta el techo: el clic se acerca al borde y la ventana se detiene pegada al techo
        ux, uy = pill_drag_cg(st2)
        cursor_warp(ux, uy); time.sleep(0.22); wait_hover_state(False, True, 1.5); time.sleep(0.1)
        cursor_drag(ux, uy, ux, 0.0)
        time.sleep(0.3)
        st3 = get_state(); top3 = frame_top(st3); orb3 = st3.get("hit_orb", [0, 0, 0, 0])
        ok = abs(top3 - ceiling) < 0.6 and abs((orb3[1] + orb3[3]) - st3.get("frame", {}).get("h", 0)) <= 0.75
        check("libertad arriba: toca el techo de la pantalla", ok, f"techo ventana={top3:.1f} · mascota en ventana={orb3[1] + orb3[3]:.0f}/{st3.get('frame', {}).get('h')} · límite={ceiling:.1f}")

        # c) arrastrar por la píldora mueve la ventana (horizontal, hacia donde haya espacio)
        st3 = get_state(); f3 = st3.get("frame", {})
        bx, by = pill_drag_cg(st3)
        pr3 = pet_screen_rect(st3); x_before = pr3[0] + pr3[2] / 2
        dirx = 90.0 if (f3.get("x", 0) + f3.get("w", 0) + 95.0 <= max_x) else -90.0
        cursor_warp(bx, by); time.sleep(0.22); wait_hover_state(False, True, 1.5); time.sleep(0.1)
        cursor_drag(bx, by, bx + dirx, by)
        time.sleep(0.3)
        st4 = get_state(); pr4 = pet_screen_rect(st4); x_after = pr4[0] + pr4[2] / 2
        ok = abs((x_after - x_before) - dirx) < 4
        check("arrastre por la píldora: más libertad de movimiento", ok, f"centro mascota x {x_before:.0f}→{x_after:.0f} (Δ{dirx:+.0f})")

        # d) borde izquierdo: agarrando la píldora por su lado derecho se llega al tope izquierdo
        st = get_state(); sx0, sy0 = pill_drag_cg(st, "right")
        cursor_warp(sx0, sy0); time.sleep(0.22); wait_hover_state(False, True, 1.5); time.sleep(0.1)
        cursor_drag(sx0, sy0, 0.5, sy0)
        time.sleep(0.3)
        sl = get_state(); petL = pet_screen_rect(sl); pillL = pill_screen_rect(sl); fl = sl.get("frame", {})
        ok = abs(petL[0] - min_x) < 0.9 and pillL[0] >= min_x - 0.1 and pillL[0] + pillL[2] <= max_x + 0.1 and abs(fl.get("w", 999) - pillL[2]) < 0.6 and fl.get("x", -1) >= min_x - 0.1
        check("libertad izquierda: mascota toca el borde y píldora visible", ok, f"mascota x={petL[0]:.1f} · píldora {pillL[0]:.0f}..{pillL[0] + pillL[2]:.0f} · ventana x={fl.get('x'):.0f} ancho={fl.get('w'):.0f}")

        # e) borde derecho: agarrando la píldora por su lado izquierdo se llega al tope derecho
        st = get_state(); sx0, sy0 = pill_drag_cg(st, "left")
        cursor_warp(sx0, sy0); time.sleep(0.22); wait_hover_state(False, True, 1.5); time.sleep(0.1)
        cursor_drag(sx0, sy0, max_x - 0.5, sy0)
        time.sleep(0.3)
        sr = get_state(); petR = pet_screen_rect(sr); pillR = pill_screen_rect(sr); fr_ = sr.get("frame", {})
        ok = abs((petR[0] + petR[2]) - max_x) < 0.9 and pillR[0] >= min_x - 0.1 and pillR[0] + pillR[2] <= max_x + 0.1 and abs(fr_.get("w", 999) - pillR[2]) < 0.6 and abs(frame_top(sr) - ceiling) < 0.6
        check("libertad derecha: mascota toca el borde y píldora visible", ok, f"mascota fin={petR[0] + petR[2]:.1f} · píldora {pillR[0]:.0f}..{pillR[0] + pillR[2]:.0f} · ventana x={fr_.get('x'):.0f} ancho={fr_.get('w'):.0f}")

        # 2d) animación de "listo" del esfuerzo actual (se restaura a reposo)
        eff_cur = get_state().get("nebu_effort", "default")
        post("/say", {"text": "Tarea lista", "kind": "done"})
        ok_l = wait_for(lambda: get_state().get("nebu_displayed") == f"nebu_listo_{eff_cur}", 1.8)
        st_d = get_state(); f_d = st_d.get("frame", {}); orb_d = st_d.get("hit_orb", [0, 0, 0, 0])
        ok_l = ok_l and abs((orb_d[1] + orb_d[3]) - f_d.get("h", 0)) <= 0.75 and abs(frame_top(st_d) - ceiling) < 0.7
        check("animación de listo por esfuerzo", ok_l, f"nebu_listo_{eff_cur} · {f_d.get('w'):.0f}x{f_d.get('h'):.0f} · techo={frame_top(st_d):.0f}")
        post("/say", {"text": "Nebu · en espera", "kind": "info"})
        wait_for(lambda: get_state().get("nebu_displayed") == f"nebu_esfuerzo_{eff_cur}", 1.5)

        # 2e) evolución al cambiar de esfuerzo: 7 clics recorren todos los esfuerzos y vuelven al inicio
        order = ["default", "minimal", "low", "medium", "high", "xhigh", "max"]
        def next_eff(e): return order[(order.index(e) + 1) % len(order)] if e in order else "default"
        start_eff = get_state().get("nebu_effort", "default")
        evo_all = True; evo_steps = []
        # Invariantes de consistencia: misma caja, misma píldora, misma hitbox y misma escala
        # durante TODA la evolución (antes, durante y después de cada cambio de esfuerzo).
        def layout_sig(s):
            f = s.get("frame", {}); o = s.get("hit_orb", [0, 0, 0, 0]); p = s.get("hit_pill", [0, 0, 0, 0])
            return (f.get("x", 0) + o[0], f.get("y", 0) + o[1], o[2], o[3],
                    f.get("x", 0) + p[0], f.get("y", 0) + p[1], p[2], p[3])
        sc0 = get_state()
        base_sig = layout_sig(sc0)
        base_sample = list(sc0.get("hit_pet_sample") or [])
        base_hole = list(sc0.get("hit_pet_hole") or [])
        base_scale = sc0.get("hit_stage_scale", 0)
        drift = 0.0; scales_bad = set(); anims_seen = set()
        for k in range(7):
            wait_for(lambda: not get_state().get("nebu_evolving"), 4.8)
            sc = get_state(); cur = sc.get("nebu_effort", "default"); nxt = next_eff(cur)
            fc = sc.get("frame", {}); smpc = sc.get("hit_pet_sample") or [fc.get("w", 0) / 2, fc.get("h", 0) / 2]
            cx0, cy0 = root_to_cg(sc, smpc[0], smpc[1])
            cursor_warp(cx0, cy0); ok_h = wait_hover_state(False, True, 1.8)
            if not ok_h:
                cursor_warp(cx0, cy0); ok_h = wait_hover_state(False, True, 1.2)
            cursor_click(cx0, cy0)
            ok_s = False; ok_e = False; t0 = time.time()
            while time.time() - t0 < 5.0:
                ts = get_state(); sg = layout_sig(ts)
                drift = max(drift, max(abs(a - b) for a, b in zip(sg, base_sig)))
                if abs(ts.get("hit_stage_scale", 0) - base_scale) > 1e-6: scales_bad.add(ts.get("nebu_displayed") or "?")
                anims_seen.add(ts.get("nebu_displayed") or "?")
                if base_sample and (not ts.get("hit_pet_sample") or max(abs(a - b) for a, b in zip(ts["hit_pet_sample"], base_sample)) > 0.01): drift = max(drift, 99)
                if base_hole and (not ts.get("hit_pet_hole") or max(abs(a - b) for a, b in zip(ts["hit_pet_hole"], base_hole)) > 0.01): drift = max(drift, 99)
                if bool(ts.get("nebu_evolving")) or (ts.get("nebu_displayed") or "").startswith("nebu_evo_"): ok_s = True
                if (not ts.get("nebu_evolving")) and ts.get("nebu_effort") == nxt and (ts.get("nebu_displayed") or "") == f"nebu_esfuerzo_{nxt}":
                    ok_e = True
                    if ok_s: break
                time.sleep(0.03)
            ok_step = ok_h and ok_s and ok_e
            evo_steps.append(f"{cur}→{nxt}{'' if ok_step else '✗'}")
            evo_all = evo_all and ok_step
        end_eff = get_state().get("nebu_effort", "default")
        stable = drift < 0.02 and not scales_bad
        check("evolución al cambiar de esfuerzo (7 pasos, vuelve al inicio)", evo_all and end_eff == start_eff,
              f"{start_eff}→…→{end_eff} · " + ("todos los clips OK" if evo_all else " ".join(evo_steps)))
        check("caja, píldora, hitbox y escala fijas durante toda la evolución", stable,
              f"deriva máx={drift:.3f} pt · escala={base_scale:.4f} · {len(anims_seen)} animaciones" + (f" · escalas distintas: {sorted(scales_bad)}" if scales_bad else ""))
    else:
        check("hitbox precisa", False, "sin helper de cursor")

    # 2c) atajo ⌥T = push-to-talk (mantener habla, soltar envía)
    if os.path.exists(cur_bin):
        post("/collapse"); wait_for(lambda: get_state().get("collapsed"))
        subprocess.run([cur_bin, "key", "17", "opt", "down"], capture_output=True)
        ok = wait_for(lambda: get_state().get("recording") is True and get_state().get("collapsed") is True, 2.0)
        st = get_state()
        check("atajo ⌥T inicia micrófono (push-to-talk)", ok, f"recording={st.get('recording')} overlay={st.get('voice_overlay')} collapsed={st.get('collapsed')}")
        subprocess.run([cur_bin, "key", "17", "opt", "up"], capture_output=True)
        ok2 = wait_for(lambda: get_state().get("recording") is False, 2.0)
        check("soltar ⌥T corta y envía", ok2, f"recording={get_state().get('recording')}")
        post("/say", {"text": "Nebu · en espera", "kind": "info"})
        post("/collapse")
        time.sleep(0.2)
    else:
        check("atajo ⌥T push-to-talk", False, "sin helper de teclado")

    # 3) modo turbo (solo estado UI; se restaura)
    post("/turbo", {"enabled": True}); ok = wait_for(lambda: get_state().get("turbo") is True)
    check("interruptor turbo ON", ok, (get_state().get("menu_status") or ""))
    post("/turbo", {"enabled": False}); ok = wait_for(lambda: get_state().get("turbo") is False)
    check("interruptor turbo OFF", ok, (get_state().get("menu_status") or ""))

    # 4) ventanas auxiliares y aviso accionable
    okall = True
    for name, op, cl in [("Rutinas", "/open/routines", "/close/routines"), ("Memoria", "/open/memory", "/close/memory"), ("Historial", "/open/history", "/close/history"), ("Portapapeles", "/open/clipboard", "/close/clipboard"), ("Guía", "/guide", None)]:
        if name == "Guía":
            # la guía se abre desde el menú; no hay endpoint dedicado: se omite apertura
            continue
        try:
            a = post(op); b = post(cl); okall = okall and a.get("ok") is True and b.get("ok") is True
        except Exception:
            okall = False
    time.sleep(0.25)
    check("ventanas auxiliares abren/cierran", okall, "Rutinas · Memoria · Historial · Portapapeles")
    post("/notice", {"id": "uitest_" + str(int(time.time())), "title": "Prueba UI", "body": "Aviso de prueba", "actions": [{"id": "ok", "label": "Ok"}], "timeout_ms": 700})
    ok = wait_for(lambda: get_state().get("notice_visible") is True, 1.5)
    check("aviso accionable aparece", ok, "notice_visible=true")
    ok = wait_for(lambda: get_state().get("notice_visible") is False, 2.5)
    check("aviso se oculta solo", ok, "timeout 0,7 s")

    # 5) anotaciones
    a = req(PANEL + "/fx/annotate", {"type": "box", "x": 8, "y": 8, "width": 30, "height": 16, "color": "blue", "duration_ms": 500})
    b = req(PANEL + "/fx/annotate_steps", {"steps": [{"type": "circle", "x": 40, "y": 40, "radius": 14, "color": "green"}], "duration_ms": 500, "gap_ms": 150})
    req(PANEL + "/fx/clear_annotations", {})
    check("anotaciones y pasos", a.get("ok") is True and b.get("ok") is True, "annotate + annotate_steps")

    # 6) tarjeta de lo que Nebu dice: lectura ~15 s, se oculta sola, se arrastra, clic la oculta,
    #    recuerda la posición elegida y no se muestra si el panel expandido ya enseña el mensaje.
    post("/collapse"); wait_for(lambda: get_state().get("collapsed"), 2.0)
    post("/speech/hide"); time.sleep(0.3); post("/speech/reset-position"); time.sleep(0.15)
    st_sp = get_state(); read_s = float(st_sp.get("speech_read_seconds") or 0)
    post("/say", {"text": "Prueba de tiempo de lectura de la tarjeta de Nebu.", "kind": "info"})
    ok_v = wait_for(lambda: (lambda t: t.get("speech_visible") is True and t.get("speech_shown", 0) >= t.get("speech_len", 1))(get_state()), 2.5)
    t_complete = time.time(); st_c = get_state(); hide_in0 = float(st_c.get("speech_hide_in", -1))
    check("tarjeta de voz: aparece y programa ~15 s de lectura", ok_v and abs(read_s - 15.0) < 0.01 and 13.0 <= hide_in0 <= 15.2, f"lectura={read_s:.0f}s · restante={hide_in0:.2f}s")
    ok_auto = wait_for(lambda: get_state().get("speech_visible") is False, 18.0)
    dt_hide = time.time() - t_complete
    check("tarjeta de voz: se oculta sola tras ~15 s (no se queda 30+ s)", ok_auto and 14.0 <= dt_hide <= 16.8, f"ocultada {dt_hide:.2f}s después de completarse")

    # 6b) respuestas de distinta longitud: la tarjeta de la vista pequeña debe mostrar TODO el texto,
    #     sin el viejo tope de 600 pt ni frases cortadas, y sin salirse de la pantalla.
    _rem_base = ("Lo que me dijiste antes fue esto: primero hablaste de ordenar la pieza de Nebu y de que las animaciones nuevas del lugarcito se vieran bien; "
                 "después me pediste que revisara el flujo para pasarme tus ideas a OpenCode sin perder detalle; luego anotaste que querías que las respuestas normales se pudieran leer completas en la vista pequeña sin abrir la pestaña grande; "
                 "y al final me pediste cambiar la transparencia de la tarjeta grande desplegada. ")
    def _visible_ok(stq):
        sfq = stq.get("speech_frame", {})
        return (float(stq.get("speech_text_h") or 0) <= float(stq.get("speech_view_h") or 0) + 0.6 and not stq.get("speech_overflow")
                and sfq.get("x", -999) >= 4 and sfq.get("y", -999) >= 60 and sfq.get("x", 9e9) + sfq.get("w", 0) <= 1276 and sfq.get("y", 9e9) + sfq.get("h", 0) <= 774)
    for tag, txt, min_h in [
        ("recordatorio", "Recordatorio: " + _rem_base * 3, 520),
        ("recordatorio largo", "Recordatorio: " + _rem_base * 8, 640),
    ]:
        post("/speech/reset-position"); time.sleep(0.1)
        post("/say", {"text": txt, "kind": "info"})
        ok_l = wait_for(lambda: (lambda t: t.get("speech_visible") is True and t.get("speech_shown", 0) >= t.get("speech_len", 1) >= len(txt) - 1)(get_state()), 6.0)
        time.sleep(0.2); st_l = get_state(); sf_l = st_l.get("speech_frame", {})
        check(f"respuesta larga ({tag}) visible completa sin cortes en la vista pequeña",
              ok_l and _visible_ok(st_l) and sf_l.get("h", 0) >= min_h,
              f"{len(txt)} car. · caja {sf_l.get('w', 0):.0f}×{sf_l.get('h', 0):.0f} pt · texto {st_l.get('speech_text_h', 0):.0f}/{st_l.get('speech_view_h', 0):.0f} pt · fuente {st_l.get('speech_font_size')} · overflow={st_l.get('speech_overflow')}")
        post("/speech/hide"); time.sleep(0.35)
    # mientras escribe (streaming) una respuesta larga tampoco se corta ni se sale de pantalla
    _txt_stream = "Recordatorio: " + _rem_base * 8
    post("/speech/reset-position"); time.sleep(0.1)
    post("/live", {"text": _txt_stream[:int(len(_txt_stream) * 0.62)]})
    ok_m = wait_for(lambda: (lambda t: t.get("live") is True and t.get("speech_visible") is True and t.get("speech_shown", 0) >= 200)(get_state()), 4.0)
    time.sleep(0.25); st_m = get_state()
    check("respuesta larga mientras escribe: tarjeta completa sin cortes ni fuera de pantalla",
          ok_m and _visible_ok(st_m), f"mostrado {st_m.get('speech_shown')}/{st_m.get('speech_len')} · caja {st_m.get('speech_frame', {}).get('w', 0):.0f}×{st_m.get('speech_frame', {}).get('h', 0):.0f} · texto {st_m.get('speech_text_h', 0):.0f}/{st_m.get('speech_view_h', 0):.0f} pt")
    post("/live", {"text": _txt_stream, "done": True}); time.sleep(0.1)
    post("/say", {"text": _txt_stream, "kind": "info"})
    ok_f = wait_for(lambda: (lambda t: t.get("speech_visible") is True and t.get("speech_shown", 0) >= t.get("speech_len", 1) >= len(_txt_stream) - 1 and t.get("live") is False)(get_state()), 6.0)
    time.sleep(0.2); st_f = get_state()
    check("respuesta larga al terminar de escribir: sigue completa y legible",
          ok_f and _visible_ok(st_f), f"mostrado {st_f.get('speech_shown')}/{st_f.get('speech_len')} · caja {st_f.get('speech_frame', {}).get('w', 0):.0f}×{st_f.get('speech_frame', {}).get('h', 0):.0f} · texto {st_f.get('speech_text_h', 0):.0f}/{st_f.get('speech_view_h', 0):.0f} pt")
    post("/speech/hide"); time.sleep(0.35)
    # texto extremo (más alto que toda la pantalla): la tarjeta no recorta en silencio: se desplaza por dentro
    _txt_huge = "Recordatorio: " + _rem_base * 16
    post("/speech/reset-position"); time.sleep(0.1)
    post("/say", {"text": _txt_huge, "kind": "info"})
    ok_h = wait_for(lambda: (lambda t: t.get("speech_visible") is True and t.get("speech_shown", 0) >= t.get("speech_len", 1) >= 6000)(get_state()), 9.0)
    time.sleep(0.2); st_h = get_state(); sf_h = st_h.get("speech_frame", {})
    in_screen = sf_h.get("x", -999) >= 4 and sf_h.get("y", -999) >= 60 and sf_h.get("y", 9e9) + sf_h.get("h", 0) <= 774
    ok_scroll = False
    if os.path.exists(cur_bin):
        cx_h = sf_h.get("x", 0) + sf_h.get("w", 0) / 2
        cy_h = SCREEN_H - (sf_h.get("y", 0) + sf_h.get("h", 0) / 2)
        cursor_scroll(cx_h, cy_h, -100, 8)
        st_h2 = get_state()
        ok_scroll = float(st_h2.get("speech_scroll_y") or 0) > 10 and st_h2.get("speech_scroll_max", 0) > 100
        st_h = st_h2
    check("respuesta extremadamente larga: tarjeta dentro de pantalla y desplazable sin recortar en silencio",
          ok_h and st_h.get("speech_overflow") is True and float(st_h.get("speech_scroll_max") or 0) > 50 and in_screen and ok_scroll,
          f"{len(_txt_huge)} car. · caja {sf_h.get('w', 0):.0f}×{sf_h.get('h', 0):.0f} · texto {st_h.get('speech_text_h', 0):.0f}/{st_h.get('speech_view_h', 0):.0f} pt · scroll {float(st_h.get('speech_scroll_y') or 0):.0f}/{float(st_h.get('speech_scroll_max') or 0):.0f}")
    post("/speech/hide"); time.sleep(0.35)

    if os.path.exists(cur_bin):
        post("/say", {"text": "Mensaje para arrastrar la tarjeta de Nebu.", "kind": "info"})
        wait_for(lambda: (lambda t: t.get("speech_visible") is True and t.get("speech_shown", 0) >= t.get("speech_len", 1))(get_state()), 2.5)
        time.sleep(0.12)
        st_b = get_state(); sf = st_b.get("speech_frame", {}); sb = st_b.get("hit_bounds", {})
        bminx = float(sb.get("min_x", 0)); bmaxx = float(sb.get("max_x", 1280))
        bminy = float(sb.get("min_y", 0)); bmaxy = float(sb.get("max_y", 800))
        sfx = float(sf.get("x", 0)); sfw = float(sf.get("w", 0)); sfy = float(sf.get("y", 0)); sfh = float(sf.get("h", 0))
        want_dx = 140 if sfx + sfw + 140 <= bmaxx - 6 else (-140 if sfx - 140 >= bminx + 6 else 0)
        want_dy = 70 if sfy + sfh + 70 <= bmaxy - 6 else (-70 if sfy - 70 >= bminy + 6 else 0)
        scx = sfx + sfw / 2
        scy = SCREEN_H - (sfy + sfh / 2)
        cursor_drag(scx, scy, scx + want_dx, scy - want_dy, steps=20)  # CG y hacia abajo = Cocoa -dy
        time.sleep(0.25)
        st_d = get_state(); sf2 = st_d.get("speech_frame", {})
        dx = float(sf2.get("x", 0)) - sfx
        dtop = (float(sf2.get("y", 0)) + float(sf2.get("h", 0))) - (sfy + sfh)
        ok_drag = st_d.get("speech_visible") is True and st_d.get("speech_user_moved") is True and abs(dx - want_dx) < 4 and abs(dtop - want_dy) < 4
        check("tarjeta de voz: se arrastra para moverla", ok_drag, f"Δx={dx:.0f} pt · Δarriba={dtop:.0f} pt · movida={st_d.get('speech_user_moved')} · reinicio lectura={st_d.get('speech_hide_in', -1):.1f}s")
        # clic sin arrastrar la oculta al instante
        scx2 = float(sf2.get("x", 0)) + float(sf2.get("w", 0)) / 2
        scy2 = SCREEN_H - (float(sf2.get("y", 0)) + float(sf2.get("h", 0)) / 2)
        cursor_click(scx2, scy2)
        ok_click = wait_for(lambda: get_state().get("speech_visible") is False, 1.2)
        check("tarjeta de voz: clic la oculta al instante", ok_click, f"visible={get_state().get('speech_visible')}")
        # el siguiente mensaje recuerda la posición elegida
        post("/say", {"text": "Otro mensaje en la posición elegida.", "kind": "info"})
        wait_for(lambda: (lambda t: t.get("speech_visible") is True and t.get("speech_shown", 0) >= t.get("speech_len", 1))(get_state()), 2.5)
        time.sleep(0.1)
        sf3 = get_state().get("speech_frame", {})
        top2 = float(sf2.get("y", 0)) + float(sf2.get("h", 0)); top3 = float(sf3.get("y", 0)) + float(sf3.get("h", 0))
        ok_remember = abs(float(sf3.get("x", 0)) - float(sf2.get("x", 0))) < 4 and abs(top3 - top2) < 4
        post("/speech/reset-position"); time.sleep(0.12)
        ok_reset = get_state().get("speech_user_moved") is False
        check("tarjeta de voz: recuerda la posición elegida y se puede restaurar", ok_remember and ok_reset, f"recuerda={ok_remember} · reset={ok_reset}")
        post("/speech/hide"); time.sleep(0.3)

    # con el panel expandido (el chat ya muestra el mensaje) no aparece la tarjeta flotante
    post("/expand"); wait_for(lambda: not get_state().get("collapsed"), 2.0)
    post("/say", {"text": "Mensaje con el panel abierto.", "kind": "info"}); time.sleep(0.45)
    st_ex = get_state()
    ok_ex = (not st_ex.get("collapsed")) and st_ex.get("speech_visible") is False
    post("/collapse"); wait_for(lambda: get_state().get("collapsed"), 2.0)
    check("tarjeta de voz: no tapa la pantalla si el panel ya está abierto", ok_ex, f"expandido={not st_ex.get('collapsed')} · tarjeta={st_ex.get('speech_visible')}")
finally:
    # Restaurar esfuerzo original si la prueba de evolución quedó a medias
    try:
        if os.path.exists(cur_bin):
            for _ in range(8):
                s_e = get_state()
                if s_e.get("nebu_effort") == orig_effort and not s_e.get("nebu_evolving"):
                    break
                wait_for(lambda: not get_state().get("nebu_evolving"), 4.8)
                s_e = get_state(); f_e = s_e.get("frame", {}); smp_e = s_e.get("hit_pet_sample") or [f_e.get("w", 0) / 2, f_e.get("h", 0) / 2]
                xe, ye = root_to_cg(s_e, smp_e[0], smp_e[1])
                cursor_warp(xe, ye); wait_hover_state(False, True, 1.2); cursor_click(xe, ye); time.sleep(0.4)
    except Exception:
        pass
    try: post("/say", {"text": "Nebu · en espera", "kind": "info"})
    except Exception: pass
    try:
        post("/speech/hide"); post("/speech/reset-position"); time.sleep(0.25)
    except Exception: pass
    # Restaurar posición original (x y techo) arrastrando por la mascota si hace falta
    try:
        if os.path.exists(cur_bin):
            post("/collapse"); time.sleep(0.25)
            st = get_state()
            if st.get("collapsed"):
                pr = pet_screen_rect(st)
                cur_pet_cx = pr[0] + pr[2] / 2; cur_top = frame_top(st)
                dx = orig_pet_cx - cur_pet_cx; dtop = cur_top - orig_top
                if abs(dx) > 1.5 or abs(dtop) > 1.5:
                    smp = st.get("hit_pet_sample") or [78.0, 68.0]
                    sx0, sy0 = root_to_cg(st, smp[0], smp[1])
                    # dtop = techo actual − techo original (Cocoa); el cursor se mueve lo mismo en CG
                    cursor_drag(sx0, sy0, sx0 + dx, sy0 + dtop)
                    time.sleep(0.2)
    except Exception:
        pass
    if orig_cursor and os.path.exists(cur_bin): cursor_warp(*orig_cursor)
    try: post("/turbo", {"enabled": orig_turbo})
    except Exception: pass
    try:
        (post("/collapse") if orig_collapsed else post("/expand"))
    except Exception:
        pass
    if _was_docked:
        try:
            post("/lugarcito/dock", {}); time.sleep(0.4)
        except Exception:
            pass
passed = sum(1 for _, ok, _ in results if ok)
print("=" * 60)
print(("✅" if passed == len(results) else "⚠️"), f"{passed}/{len(results)} pruebas de UI correctas")
sys.exit(0 if passed == len(results) else 1)
