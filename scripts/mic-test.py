#!/usr/bin/env python3
"""Prueba de resistencia del micrófono de Nebu (v0.48).

Cubre el arreglo del error transitorio de AVAudioEngine ('what' / 2003329396):
  · permiso de micrófono concedido
  · iniciar/cancelar la grabación 4 veces seguidas por el mismo camino del atajo ⌥T (/ptt)
    sin que aparezca ningún error de micrófono
  · si los 2 primeros intentos de arranque fallan (simulados con POST /mic/selftest), el panel
    reintenta solo, muestra «🎤 Preparando micrófono…» y termina grabando sin error
  · si fallan todos los intentos (8), muestra un error claro, deja de intentar, limpia el estado
    y el siguiente gesto vuelve a grabar normalmente (no queda pegado)
Al terminar deja el panel colapsado, sin grabar y con el estado normal.

Uso: python3 scripts/mic-test.py   (con Nebu.app en marcha)
"""
import json, os, sys, time, urllib.request

PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")
ERR_TXT = "No pude encender el micrófono"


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


def wait_for(fn, timeout=4.0, step=0.04):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


def idle_say():
    post("/say", {"text": "Nebu · en espera", "kind": "info"})


def discard_any():
    """Descarta grabación o preparación en curso (cancelación explícita, como Esc)."""
    post("/voice/selftest", {"cancel_recording": True})
    time.sleep(0.15)
    post("/ptt", {"down": False})
    wait_for(lambda: (not state().get("recording")) and (not state().get("recording_starting")) and (not state().get("transcribing")), 3.0)
    post("/collapse"); time.sleep(0.2)
    time.sleep(0.15)


results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail, flush=True)


def main():
    discard_any()
    post("/mic/selftest", {"simulate_failures": 0})
    idle_say(); time.sleep(0.3)
    s0 = state()
    check("permiso de micrófono concedido", s0.get("mic_permission") == "authorized", f"mic_permission={s0.get('mic_permission')}")

    # ------------------------------------------------------------------ 1) iniciar/cancelar 4 veces seguidas
    ok_cycles = 0; details = []
    for i in range(4):
        post("/expand"); time.sleep(0.3)
        idle_say(); time.sleep(0.15)
        r = post("/ptt", {"down": True})
        got = wait_for(lambda: state().get("recording") is True, 4.5)
        s = state()
        ok_i = got and s.get("voice_overlay") == "🎤 Escuchando…" and "No pude encender" not in (s.get("last_message") or "") and not s.get("recording_starting")
        if ok_i:
            ok_cycles += 1
        else:
            details.append(f"ciclo {i + 1}: rec={s.get('recording')} start={s.get('recording_starting')} overlay={s.get('voice_overlay')!r} msg={s.get('last_message')!r}")
        post("/voice/selftest", {"cancel_recording": True}); time.sleep(0.15)
        post("/ptt", {"down": False}); time.sleep(0.1)
        wait_for(lambda: (not state().get("recording")) and (not state().get("recording_starting")), 2.0)
    check("iniciar/cancelar la grabación 4 veces seguidas sin error de micrófono", ok_cycles == 4, f"{ok_cycles}/4 ciclos OK" + (" · " + " | ".join(details) if details else ""))

    # ------------------------------------------------------------------ 2) reintento automático: fallan los 2 primeros intentos
    discard_any(); idle_say(); time.sleep(1.05)  # enfriamiento del gesto
    post("/mic/selftest", {"simulate_failures": 2})
    t0 = time.time()
    post("/mic/gesture", {"simulate": "left"})
    saw_starting = False; saw_error = False; got_rec = False; saw_prep = False
    while time.time() - t0 < 5.0:
        s = state()
        if s.get("recording_starting"):
            saw_starting = True
        if s.get("voice_overlay") == "🎤 Preparando micrófono…":
            saw_prep = True
        if ERR_TXT in (s.get("last_message") or ""):
            saw_error = True
        if s.get("recording"):
            got_rec = True
            break
        time.sleep(0.04)
    elapsed = time.time() - t0
    s = state()
    check("si fallan los primeros intentos, reintenta solo y termina grabando (sin error)", got_rec and saw_starting and not saw_error and s.get("voice_overlay") == "🎤 Escuchando…", f"grabando={got_rec} · preparando={saw_starting}/{saw_prep} · error_mostrado={saw_error} · t={elapsed:.2f}s · overlay={s.get('voice_overlay')!r}")
    discard_any()
    check("tras cancelar queda limpio (sin grabar, sin preparar, sin overlay)", (not state().get("recording")) and (not state().get("recording_starting")) and not state().get("voice_overlay"), f"rec={state().get('recording')} start={state().get('recording_starting')} overlay={state().get('voice_overlay')!r}")

    # ------------------------------------------------------------------ 3) si fallan todos (8 intentos): error claro y luego se recupera
    idle_say(); time.sleep(0.3); time.sleep(1.05)
    post("/mic/selftest", {"simulate_failures": 8})
    post("/mic/gesture", {"simulate": "left"})
    t0 = time.time(); failed_msg = False; still_starting = True
    while time.time() - t0 < 9.5:
        s = state()
        still_starting = bool(s.get("recording_starting"))
        if ERR_TXT in (s.get("last_message") or "") and not still_starting:
            failed_msg = True
        if failed_msg:
            break
        time.sleep(0.05)
    s = state()
    ok_fail = failed_msg and (not s.get("recording")) and (not s.get("recording_starting")) and not s.get("voice_overlay") and s.get("dot_kind") == "error"
    check("si fallan todos los intentos: error claro, deja de intentar y limpia el estado", ok_fail, f"mensaje={ (s.get('last_message') or '')[:70]!r} · rec={s.get('recording')} start={s.get('recording_starting')} overlay={s.get('voice_overlay')!r} dot={s.get('dot_kind')} · t={time.time() - t0:.1f}s")
    # recuperación: el siguiente gesto (ya sin fallos simulados) debe grabar normal
    idle_say(); time.sleep(0.3); time.sleep(1.05)
    post("/mic/gesture", {"simulate": "left"})
    rec_ok = wait_for(lambda: state().get("recording") is True, 2.5)
    s = state()
    check("se recupera solo: el siguiente gesto vuelve a encender el micrófono", rec_ok and s.get("voice_overlay") == "🎤 Escuchando…" and (not s.get("recording_starting")), f"recording={s.get('recording')} overlay={s.get('voice_overlay')!r}")
    discard_any()

    # ------------------------------------------------------------------ estado final limpio
    idle_say(); time.sleep(0.25)
    post("/collapse"); time.sleep(0.3)
    s = state()
    ok_final = (not s.get("recording")) and (not s.get("recording_starting")) and s.get("collapsed") and s.get("dot_kind") in ("idle", "info") and not s.get("voice_overlay")
    check("estado final: colapsado, sin grabar, sin preparar y en reposo", ok_final, f"collapsed={s.get('collapsed')} rec={s.get('recording')} start={s.get('recording_starting')} overlay={s.get('voice_overlay')!r} dot={s.get('dot_kind')}")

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
