#!/usr/bin/env python3
"""Prueba de «la pieza» vs «tu pieza/habitación» (Nebu v0.49).

Verifica de punta a punta el backend (127.0.0.1:47821) y el panel (127.0.0.1:47820):
  A) el último archivo creado con write_file queda recordado como «la pieza» (contexto de la conversación)
  B) «guarda la pieza / guárdala / el archivo» se entiende sin preguntar: copia a ~/Desktop (o a la carpeta
     pedida: escritorio / skydive / documentos…) y confirma la ruta absoluta exacta
  C) si ya está en ~/Desktop no la duplica; si el nombre choca, crea «nombre (2).ext»
  D) «ábrela / abre la pieza / muéstrala» abre el archivo con `open` y lo confirma
  E) «guarda tu pieza / guarda tu habitación / abre tu habitación» (con «tu») son del lugarcito y responden al tiro
  F) el lugarcito se guarda aunque Nebu no esté anidado (lo manda a su rincón y luego hace la animación de guardar)
  G) el comando local del panel («guarda tu habitación» dictado/escrito) también es instantáneo
  H) estado final limpio (archivos de prueba borrados, pieza de contexto reiniciada y lugarcito anidado normal)

Uso: python3 scripts/artifact-test.py
"""
import json, os, subprocess, sys, time, urllib.request

PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
BACK = os.environ.get("NEBU_BACKEND_URL", "http://127.0.0.1:47821")
HOME = os.path.expanduser("~")
DESK = os.path.join(HOME, "Desktop")
SRC = "/tmp/nebu-pieza-prueba.txt"
DESK1 = os.path.join(DESK, "nebu-pieza-prueba.txt")
DESK2 = os.path.join(DESK, "nebu-pieza-prueba (2).txt")
CONTENT1 = "Hola, soy la pieza de prueba de Nebu v0.49.\nLínea dos: guardar y abrir sin adivinar.\n"
CONTENT2 = "Versión 2 de la pieza de prueba (para probar el choque de nombres).\n"


def req(base, path, data=None, timeout=15):
    url = base + path
    r = urllib.request.Request(url) if data is None else urllib.request.Request(
        url, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f:
        raw = f.read().decode("utf-8", "replace")
    try:
        return json.loads(raw)
    except Exception:
        return {"raw": raw}


def P(path, data=None, timeout=15):
    return req(PANEL, path, data, timeout)


def B(path, data=None, timeout=15):
    return req(BACK, path, data, timeout)


def wait_for(fn, timeout=10.0, step=0.08):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


def shortcut(text, dry_run=True):
    r = B("/artifact/selftest", {"action": "shortcut", "text": text, "dry_run": dry_run})
    return r.get("shortcut") or {}


def lug():
    return P("/lugarcito")


def lug_state():
    s = lug()
    return {"docked": s.get("docked"), "stored": s.get("stored"), "storing": s.get("storing"), "activity": s.get("activity")}


def rm(path):
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def reset_all():
    rm(SRC); rm(DESK1); rm(DESK2)
    B("/artifact/selftest", {"action": "reset"})


results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail, flush=True)


def textedit_docs():
    try:
        out = subprocess.run(["osascript", "-e", 'tell application "System Events" to get name of every window of process "TextEdit"'],
                             capture_output=True, text=True, timeout=6)
        if out.returncode != 0:
            return []
        return [x.strip() for x in out.stdout.strip().split(",") if x.strip()]
    except Exception:
        return []


def textedit_running():
    return subprocess.run(["pgrep", "-x", "TextEdit"], capture_output=True).returncode == 0


def main():
    st = B("/status")
    pst = P("/state")
    check("backend y panel activos (v0.49)", st.get("ok") is True and st.get("pid") and pst.get("pid") is not None,
          f"backend pid {st.get('pid')} · panel pid {pst.get('pid')} · engine {st.get('engine')}")
    if st.get("busy"):
        print("⚠ backend ocupado; esperando a que termine…", flush=True)
        wait_for(lambda: not B("/status").get("busy"), 120)
    # dejar el modo de prueba de voz apagado por si acaso
    try:
        P("/voice/selftest", {"test_mode": False, "suppress_live_input": False})
    except Exception:
        pass
    reset_all()

    # ---------------------------------------------------------------- A) «la pieza» = último archivo creado
    w = B("/artifact/selftest", {"action": "write", "path": SRC, "content": CONTENT1})
    la = w.get("last_artifact") or {}
    check("el último archivo creado con write_file queda recordado como «la pieza»",
          os.path.exists(SRC) and la.get("path") == SRC and la.get("kind") == "documento" and la.get("source") == "write_file",
          f"texto={w.get('text')!r} · last_artifact={{'path': {la.get('path')!r}, 'kind': {la.get('kind')!r}, 'source': {la.get('source')!r}}}")

    # ---------------------------------------------------------------- B/C) interpretación y destinos (simulación)
    cases = [
        ("guarda la pieza", DESK1, "Escritorio"),
        ("guárdala", DESK1, "Escritorio"),
        ("guarda la pieza en el escritorio", DESK1, "Escritorio"),
        ("guarda el archivo en skydive", os.path.join(HOME, "skydive", "nebu-pieza-prueba.txt"), "skydive"),
        ("guarda la pieza en documentos", os.path.join(HOME, "Documents", "nebu-pieza-prueba.txt"), "Documentos"),
        ("guárdala en descargas", os.path.join(HOME, "Downloads", "nebu-pieza-prueba.txt"), "Descargas"),
    ]
    ok_cases, det = True, []
    for text, expect, label in cases:
        r = shortcut(text, dry_run=True)
        good = r.get("handled") is True and r.get("kind") == "done" and (r.get("reply") or "").startswith("simulado: guardaría en " + expect)
        ok_cases = ok_cases and good
        det.append(f"{text!r}→{r.get('reply')!r}")
        if not good:
            print("   ✗ caso:", text, "esperado", expect, "->", r)
    check("«guarda la pieza / guárdala / el archivo» se resuelve directo al Escritorio o a la carpeta pedida (sin preguntar)", ok_cases,
          " · ".join(det[:3]) + f" · … ({len(det)} casos)")

    ok_open, deto = True, []
    for text in ["ábrela", "abre la pieza", "abre el archivo que creaste", "muéstrala", "abre eso"]:
        r = shortcut(text, dry_run=True)
        good = r.get("handled") is True and (r.get("reply") or "") == "simulado: abriría " + SRC
        ok_open = ok_open and good
        deto.append(f"{text!r}→{r.get('reply')!r}")
        if not good:
            print("   ✗ abrir:", text, "->", r)
    check("«ábrela / abre la pieza / muéstrala» se entiende como abrir esa pieza (simulado)", ok_open, " · ".join(deto[:2]) + f" · … ({len(deto)} casos)")

    room_ok, room_det = True, []
    for text in ["guarda tu habitación", "guarda tu pieza", "guarda tu lugarcito", "guarda tu rincón", "guárda tu habitación porfa"]:
        r = shortcut(text, dry_run=True)
        good = r.get("handled") is True and r.get("reply") == "simulado"
        room_ok = room_ok and good
        room_det.append(f"{text!r}→{r.get('reply')!r}")
        if not good:
            print("   ✗ lugarcito guardar:", text, "->", r)
    for text in ["abre tu habitación", "abre tu pieza", "muestra tu lugarcito", "abre tu rincón"]:
        r = shortcut(text, dry_run=True)
        good = r.get("handled") is True and "lugarcito" in (r.get("reply") or "")
        room_ok = room_ok and good
        room_det.append(f"{text!r}→{r.get('reply')!r}")
        if not good:
            print("   ✗ lugarcito abrir:", text, "->", r)
    check("«guarda/abre tu pieza/habitación/lugarcito/rincón» (con «tu») son del lugarcito y no de archivos", room_ok,
          " · ".join(room_det[:3]) + f" · … ({len(room_det)} casos)")

    # ---------------------------------------------------------------- D) guardar de verdad en el Escritorio
    rm(DESK1); rm(DESK2)
    r = shortcut("guarda la pieza", dry_run=False)
    ok_file = os.path.exists(DESK1) and open(DESK1, encoding="utf-8").read() == CONTENT1
    la = (B("/artifact/selftest").get("last_artifact") or {})
    check("«guarda la pieza» copia el archivo a ~/Desktop y confirma la ruta absoluta exacta",
          ok_file and (r.get("reply") or "") == f"Listo, guardé la pieza (documento) en {DESK1} · Escritorio." and la.get("path") == DESK1,
          f"reply={r.get('reply')!r} · existe={os.path.exists(DESK1)} · contenido_ok={ok_file} · last_artifact={la.get('path')!r}")
    sess = json.load(open(os.path.join(HOME, "skydive", "state", "session.json"), encoding="utf-8"))
    check("la pieza recordada se persiste en state/session.json (sobrevive reinicios)",
          (sess.get("lastArtifact") or {}).get("path") == DESK1,
          f"session.lastArtifact={sess.get('lastArtifact')}")

    r2 = shortcut("guárdala", dry_run=False)
    no_dup = os.path.exists(DESK1) and not os.path.exists(DESK2)
    check("si la pieza ya está en el Escritorio no la duplica: responde que ya estaba ahí con la misma ruta",
          no_dup and (r2.get("reply") or "") == f"Listo, guardé la pieza (documento) en {DESK1} · ya estaba ahí.",
          f"reply={r2.get('reply')!r} · sin duplicado={no_dup}")

    # ---------------------------------------------------------------- C2) choque de nombres
    B("/artifact/selftest", {"action": "reset"})
    w2 = B("/artifact/selftest", {"action": "write", "path": SRC, "content": CONTENT2})
    r3 = shortcut("guarda la pieza en el escritorio", dry_run=False)
    ok2 = os.path.exists(DESK2) and open(DESK2, encoding="utf-8").read() == CONTENT2 and os.path.exists(DESK1) and open(DESK1, encoding="utf-8").read() == CONTENT1
    check("si el nombre ya existe en el destino, guarda como «nombre (2).ext» sin pisar la anterior y confirma la ruta nueva",
          ok2 and (r3.get("reply") or "") == f"Listo, guardé la pieza (documento) en {DESK2} · Escritorio.",
          f"reply={r3.get('reply')!r} · (2) existe={os.path.exists(DESK2)} · original intacto={os.path.exists(DESK1)}")

    # ---------------------------------------------------------------- E) abrir de verdad
    te_was_running = textedit_running()
    before_docs = textedit_docs() if te_was_running else []
    r4 = shortcut("ábrela", dry_run=False)
    opened = wait_for(lambda: any("nebu-pieza-prueba" in d for d in textedit_docs()), 8.0, 0.25) if True else False
    check("«ábrela» abre la pieza guardada en su app (TextEdit) y confirma cuál abrió",
          (r4.get("reply") or "") == f"Abriendo la pieza (documento): {DESK2}" and opened,
          f"reply={r4.get('reply')!r} · documentos TextEdit={textedit_docs()} · pid_app={r4.get('pid')}")
    # cerrar lo que abrimos
    try:
        if te_was_running:
            subprocess.run(["osascript", "-e", 'tell application "TextEdit" to close (every document whose name contains "nebu-pieza-prueba") saving no'], capture_output=True, timeout=8)
        else:
            subprocess.run(["osascript", "-e", 'tell application "TextEdit" to quit saving no'], capture_output=True, timeout=8)
    except Exception:
        pass
    time.sleep(0.5)

    # ---------------------------------------------------------------- E2) si se pierde el registro, lo busca en el historial reciente o avisa claro
    B("/artifact/selftest", {"action": "reset"})
    r5 = shortcut("guarda la pieza", dry_run=True)
    rec_ok = (r5.get("handled") is True and ((r5.get("kind") == "done" and ("simulado: guardaría en " in (r5.get("reply") or "") or "simulado: ya está en " in (r5.get("reply") or ""))) or (r5.get("kind") == "error" and "No tengo una pieza reciente" in (r5.get("reply") or ""))))
    check("si se pierde el registro de la pieza, la busca en el historial reciente de la conversación (o avisa claro si no hay ninguna)",
          rec_ok, f"reply={r5.get('reply')!r}")

    # ---------------------------------------------------------------- F) lugarcito: guardar aunque no esté anidado (vía backend /chat)
    s0 = lug_state()
    print("   estado lugarcito inicial:", s0, flush=True)
    # 1) guardar con «tu habitación» por el atajo del backend → panel: dock (si hace falta) + store
    t0 = time.time()
    cr = B("/chat", {"text": "guarda tu habitación"})
    chat_dt = time.time() - t0
    sc_ok = cr.get("ok") is True and cr.get("shortcut") is True
    replied = wait_for(lambda: "Guardando tu pieza" in (P("/state").get("last_message") or "") or "ya estaba guardado" in (P("/state").get("last_message") or ""), 3.0)
    state_msg = P("/state").get("last_message")
    stored_ok = wait_for(lambda: (lambda l: l.get("stored") is True and l.get("storing") is False)(lug()), 6.0, 0.15)
    s1 = lug_state()
    check("«guarda tu habitación» por el backend → atajo directo (sin modelo), avisa al tiro y guarda el lugarcito aunque Nebu anduviera suelto",
          sc_ok and replied and stored_ok,
          f"chat.ok={cr.get('ok')} shortcut={cr.get('shortcut')} · respuesta={state_msg!r} ({time.time() - t0:.2f}s; /chat {chat_dt:.2f}s) · lugarcito final={s1}")
    # 2) abrir con «abre tu habitación» → se restaura (vuelve a estar anidado)
    cr2 = B("/chat", {"text": "abre tu habitación"})
    restored = wait_for(lambda: (lambda l: l.get("stored") is False and l.get("storing") is False and l.get("docked") is True)(lug()), 5.0, 0.15)
    msg2 = P("/state").get("last_message")
    s2 = lug_state()
    check("«abre tu habitación» → atajo directo, la pieza reaparece y Nebu queda anidado en su rincón",
          cr2.get("shortcut") is True and restored and "Abriendo tu lugarcito" in (msg2 or ""),
          f"chat.shortcut={cr2.get('shortcut')} · respuesta={msg2!r} · lugarcito={s2}")

    # ---------------------------------------------------------------- G) comando local del panel (dictado/escrito): «guarda tu habitación» estando suelto
    # soltar a Nebu (queda flotando, lugarcito no anidado)
    P("/lugarcito/call", {})
    wait_for(lambda: lug().get("docked") is False, 3.0, 0.12)
    suelto = lug_state()
    t1 = time.time()
    tr = P("/transcript", {"text": "Oye Nebu, guarda tu habitación porfa"})
    dt = time.time() - t1
    st3 = P("/state")
    msg3 = st3.get("pill_text") or st3.get("last_message") or ""
    stored_ok2 = wait_for(lambda: (lambda l: l.get("stored") is True and l.get("storing") is False)(lug()), 6.0, 0.15)
    s3 = lug_state()
    check("comando local del panel «oye Nebu, guarda tu habitación porfa» estando suelto: responde al instante, lo anida y guarda la pieza",
          tr.get("ok") is True and dt < 1.0 and "Guardando tu pieza" in msg3 and stored_ok2,
          f"respuesta {dt:.2f}s · msg={msg3!r} · antes={suelto} · después={s3}")
    tr2 = P("/transcript", {"text": "abre tu habitación"})
    restored2 = wait_for(lambda: (lambda l: l.get("stored") is False and l.get("docked") is True)(lug()), 5.0, 0.15)
    st4 = P("/state")
    msg4 = st4.get("pill_text") or ""
    check("comando local «abre tu habitación»: responde al instante y reaparece la pieza",
          tr2.get("ok") is True and restored2 and "Abriendo tu lugarcito" in msg4,
          f"msg={msg4!r} · lugarcito={lug_state()}")

    # ---------------------------------------------------------------- H) limpieza
    reset_all()
    rm(os.path.join(HOME, "skydive", "state", "lugarcito-test-xyz.txt"))
    final = lug_state()
    clean = not any(os.path.exists(p) for p in [SRC, DESK1, DESK2])
    check("limpieza: archivos de prueba borrados, «la pieza» reiniciada y lugarcito anidado normal",
          clean and final.get("docked") is True and final.get("stored") is False and (B("/status").get("last_artifact") is None),
          f"archivos_limpios={clean} · lugarcito={final} · last_artifact={B('/status').get('last_artifact')}")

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
        try:
            reset_all()
        except Exception:
            pass
        sys.exit(2)
