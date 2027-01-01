#!/usr/bin/env python3
"""Prueba del scroll estable de la tarjeta grande (panel expandido) — Nebu v0.35, re-verificada en v0.49.

Reproduce el bug original: estando arriba leyendo un listado largo, cada trozo de streaming
(refreshUI) tiraba la vista al fondo. Comprueba en la app real (127.0.0.1:47820):
  1) se expande el panel y se transmite un listado largo por /live (streaming) → queda abajo;
  2) se sube con scroll real (eventos CGEvent de trackpad) hasta el tope (chat_scroll_y ≈ 0);
  3) con la vista ARRIBA se envían 3 trozos más de streaming y el cierre → el documento crece
     (chat_doc_h / chat_scroll_max aumentan) pero chat_scroll_y se queda arriba;
  4) se baja al fondo con scroll real y un trozo nuevo → vuelve a seguir el fondo (autofollow);
  5) limpia: quita el mensaje live de prueba (POST /say status), colapsa de nuevo si estaba colapsado.

No deja burbujas de prueba en el chat (el mensaje live se reemplaza por el último texto original como estado).
Uso: python3 scripts/scroll-test.py
"""
import json, os, subprocess, sys, time, urllib.request

PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
SCROLL_SWIFT = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let x = Double(a[1])!, y = Double(a[2])!, dy = Double(a[3])!
let steps = max(1, Int(a[4])!)
let src = CGEventSource(stateID: .hidSystemState)
let p = CGPoint(x: x, y: y)
func post(_ phase: Int64, _ d: Double) {
    guard let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1, wheel1: Int32(d), wheel2: 0, wheel3: 0) else { return }
    e.location = p
    e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: d)
    e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(d))
    e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
    e.post(tap: .cghidEventTap)
}
post(1, 0); usleep(15000)
for _ in 0..<steps { post(2, dy / Double(steps)); usleep(12000) }
usleep(10000); post(4, 0); usleep(80000)
'''
BIN = "/tmp/nebu_scroll_test"
try:
    if not os.path.exists(BIN):
        open("/tmp/nebu_scroll_test.swift", "w").write(SCROLL_SWIFT)
        subprocess.run(["swiftc", "-O", "/tmp/nebu_scroll_test.swift", "-o", BIN], check=True, capture_output=True)
except Exception as e:
    print("⚠ no pude compilar el helper de scroll:", e)
    sys.exit(2)


def req(path, data=None, timeout=8):
    r = urllib.request.Request(PANEL + path) if data is None else urllib.request.Request(
        PANEL + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f:
        return json.load(f)


def state():
    return req("/state")


def post(path, data=None):
    return req(path, data or {})


def wait_for(fn, timeout=3.0, step=0.06):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


def wheel(x, y, dy, steps=10):
    subprocess.run([BIN, str(x), str(y), str(dy), str(steps)], check=True)
    time.sleep(0.22)


def listing(tag, n):
    return "\n".join(f"{i}. {tag}: punto {i} del listado largo para comprobar que la tarjeta grande no tira el scroll hacia abajo." for i in range(1, n + 1))


results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail, flush=True)


def main():
    s0 = state()
    orig_collapsed = bool(s0.get("collapsed"))
    orig_last = s0.get("last_message") or ""
    orig_count = s0.get("messages_count")
    print(f"— estado inicial: collapsed={orig_collapsed} · mensajes={orig_count} · último={orig_last[:70]!r}", flush=True)
    if not orig_collapsed:
        post("/collapse"); wait_for(lambda: state().get("collapsed") is True)
        time.sleep(0.3)
    post("/expand")
    ok_exp = wait_for(lambda: (lambda s: s.get("collapsed") is False and (s.get("chat_visible_h") or 0) > 100)(state()), 3.0)
    time.sleep(0.7)  # animación de expansión
    s = state()
    check("panel expandido con la tarjeta grande visible", ok_exp and s.get("collapsed") is False and (s.get("chat_visible_h") or 0) > 100,
          f"collapsed={s.get('collapsed')} · visible={s.get('chat_visible_h')} pt · doc={s.get('chat_doc_h')} pt · frame={s.get('frame')}")

    fr = s.get("frame") or {}
    # Punto sobre la zona del chat (parte superior del panel expandido), en coordenadas de pantalla CG (origen arriba-izquierda).
    screen_h = 800.0
    cx = float(fr.get("x", 0)) + float(fr.get("w", 380)) * 0.5
    cy = screen_h - (float(fr.get("y", 0)) + float(fr.get("h", 430)) - 150.0)

    texto = "Listado de prueba (parte 1):\n" + listing("Parte 1", 55)
    post("/live", {"text": texto, "done": False})
    ok_live = wait_for(lambda: (lambda q: q.get("live") is True and (q.get("chat_scroll_max") or 0) > 600 and (q.get("messages_count") or 0) == (orig_count or 0) + 1)(state()), 2.0)
    time.sleep(0.3)
    s = state()
    check("con un listado largo transmitido en streaming, el documento crece y la vista queda abajo",
          ok_live and (s.get("chat_doc_h") or 0) > (s.get("chat_visible_h") or 0) + 500 and s.get("chat_scroll_y") >= s.get("chat_scroll_max") - 6,
          f"doc={s.get('chat_doc_h'):.0f} pt · ventana={s.get('chat_visible_h'):.0f} pt · y={s.get('chat_scroll_y'):.0f}/{s.get('chat_scroll_max'):.0f} · mensajes={s.get('messages_count')}")

    # Subir con scroll real hasta el tope
    y_top = None
    for _ in range(12):
        wheel(cx, cy, 420, 10)
        y_top = state().get("chat_scroll_y") or 0
        if y_top <= 4:
            break
    time.sleep(0.4)
    s = state()
    top_y = s.get("chat_scroll_y") or 0
    doc0 = s.get("chat_doc_h") or 0
    max0 = s.get("chat_scroll_max") or 0
    check("al subir con scroll real hasta arriba, chat_scroll_y queda en ~0 (leyendo el principio del listado)",
          top_y <= 4 and max0 > 600 and doc0 > 600,
          f"y={top_y:.0f} · max={max0:.0f} · doc={doc0:.0f} pt · ventana={s.get('chat_visible_h'):.0f} pt")

    # Con la vista arriba: 3 trozos más de streaming + cierre
    ys = []; docs = []
    for i in range(2, 5):
        texto += f"\n\nListado de prueba (parte {i}):\n" + listing(f"Parte {i}", 22)
        post("/live", {"text": texto, "done": False})
        time.sleep(0.28)
        q = state()
        ys.append(q.get("chat_scroll_y") or 0); docs.append(q.get("chat_doc_h") or 0)
    post("/live", {"text": texto, "done": True})
    time.sleep(0.3)
    s = state()
    stayed = all(abs(y - top_y) <= 4 for y in ys) and abs((s.get("chat_scroll_y") or 0) - top_y) <= 4
    grew = docs[-1] > doc0 + 300 and (s.get("chat_scroll_max") or 0) > max0 + 300
    check("con la vista ARRIBA, 3 trozos más de streaming y el cierre hacen crecer el documento pero NO tiran el scroll al fondo",
          stayed and grew and (s.get("live") is False),
          f"y durante el streaming={ys} → final={s.get('chat_scroll_y'):.0f} (tope inicial {top_y:.0f}); doc {doc0:.0f}→{docs[-1]:.0f} pt; max {max0:.0f}→{s.get('chat_scroll_max'):.0f}")

    # Bajar al fondo con scroll real y comprobar autofollow
    for _ in range(16):
        wheel(cx, cy, -520, 12)
        q = state()
        if (q.get("chat_scroll_y") or 0) >= (q.get("chat_scroll_max") or 0) - 6:
            break
    time.sleep(0.4)
    s = state()
    bottom_ok = (s.get("chat_scroll_y") or 0) >= (s.get("chat_scroll_max") or 0) - 8
    check("al bajar con scroll real hasta el fondo, la vista vuelve al final",
          bottom_ok, f"y={s.get('chat_scroll_y'):.0f}/{s.get('chat_scroll_max'):.0f} · doc={s.get('chat_doc_h'):.0f} pt")
    max_before = s.get("chat_scroll_max") or 0
    texto += "\n\nListado de prueba (parte 5):\n" + listing("Parte 5", 25)
    post("/live", {"text": texto, "done": False})
    time.sleep(0.35)
    s = state()
    check("estando abajo, un trozo nuevo sí hace autofollow (la vista sigue el fondo)",
          (s.get("chat_scroll_y") or 0) >= (s.get("chat_scroll_max") or 0) - 8 and (s.get("chat_scroll_max") or 0) > max_before + 200,
          f"y={s.get('chat_scroll_y'):.0f}/{s.get('chat_scroll_max'):.0f} · max {max_before:.0f}→{s.get('chat_scroll_max'):.0f}")

    # Limpieza: cerrar streaming, quitar el mensaje live de prueba con /say status y colapsar como estaba
    post("/live", {"text": texto, "done": True})
    time.sleep(0.15)
    post("/say", {"kind": "status", "text": orig_last})
    time.sleep(0.4)
    post("/collapse")
    wait_for(lambda: state().get("collapsed") is True, 2.0)
    time.sleep(0.4)
    s = state()
    clean = s.get("collapsed") is True and s.get("live") is False and s.get("messages_count") == orig_count and (s.get("last_message") or "") == orig_last
    check("limpieza: sin mensaje live ni burbujas de prueba, panel colapsado como estaba y último mensaje intacto",
          clean, f"collapsed={s.get('collapsed')} · mensajes={s.get('messages_count')} (era {orig_count}) · live={s.get('live')} · último={(s.get('last_message') or '')[:60]!r}")

    ok = sum(1 for _, o, _ in results if o)
    print(f"\n{ok}/{len(results)} pruebas de scroll OK")
    return 0 if ok == len(results) else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        import traceback
        traceback.print_exc()
        print("❌ prueba interrumpida:", e)
        try:
            post("/live", {"text": "", "done": True})
            st = state()
            post("/say", {"kind": "status", "text": st.get("last_message") or "Nebu · en espera"})
            post("/collapse")
        except Exception:
            pass
        sys.exit(2)
