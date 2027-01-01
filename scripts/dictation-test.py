#!/usr/bin/env python3
"""Prueba del dictado largo y resistente de Nebu (v0.49).

Usa el modo de prueba de voz del panel (los dictados NO se envían al agente; se registran en
`last_voice_transcript`) y audio TTS inyectado por el mismo camino que el micrófono (VoiceManager).
Cubre:
  1) indicador visible con cronómetro («🎤 Escuchando… mm:ss») que avanza; colapsar el panel NO corta la grabación
  2) interrupción no recuperable: avisa (error + sonido), conserva lo dictado y al reanudar concatena sin perder nada
  3) glitch recuperable: el motor se reinicia solo y no se pierde audio (antes ni después)
  4) DICTADO LARGO real de ~3:35 min (10 puntos seguidos): sigue grabando más allá de los 190 s reales
     (el viejo tope de 180 s ya no existe), la píldora muestra el tiempo, al detener transcribe por partes con
     progreso y el texto final contiene los 10 puntos completos (del uno al diez) y el cierre.

Requiere: Nebu.app en marcha (v0.49+), `say` y `afconvert` (macOS), whisper-cli + modelo (ya instalados).
Uso: python3 scripts/dictation-test.py
"""
import json, os, re, subprocess, sys, time, urllib.request

PANEL = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")

LONG_TEXT = """Hola Nebu, necesito que guardes este dictado largo para OpenCode. Voy a enumerar diez puntos seguidos, con calma, y quiero que escuches todos sin cortar el micrófono.

Punto uno: revisar la manzana roja que dejamos en la mesa del comedor. Hay que mirar su color, su tamaño y anotar si está madura o si todavía le falta unos días. Si está muy blanda, conviene preparar una compota sencilla con canela y un poco de azúcar.

Punto dos: la ballena azul del cuadro del pasillo debe ir colgada más arriba, porque ahora queda tapada por la lámpara y nadie la alcanza a ver bien cuando entra a la casa. Revisa también que el clavo esté firme y que el marco no se incline hacia un lado.

Punto tres: el tren de la estación antigua necesita una limpieza profunda de las ruedas y del carbón. Además hay que revisar los rieles antes del invierno para que no se oxiden. Si encontramos repuestos, guardémoslos en la caja grande del taller para tenerlos a mano.

Punto cuatro: la montaña nevada del fondo del paisaje tiene que verse más grande y con más detalle en la parte de la cumbre. También hay que suavizar un poco las sombras de la ladera. Procura que la nieve se vea blanca y limpia, sin manchas grises que confundan al visitante.

Punto cinco: guardar la guitarra española dentro de su estuche antes de salir de viaje, y revisar que las cuerdas no estén demasiado tensas ni flojas. Aprovecha de limpiar la madera con un paño suave y de cambiar la funda del mástil si está gastada.

Punto seis: el farol del jardín se queda encendido hasta tarde. Conviene programarlo para que se apague solo a las once de la noche y así ahorrar electricidad. Fíjate también que la ampolleta no parpadee cuando baja la temperatura.

Punto siete: la ventana del dormitorio tiene un marco de madera que cruje cuando hace viento. Hay que ajustar los tornillos y poner un poco de sellante en las esquinas. Después de eso, revisa que la cortina corra suave y que el pestillo cierre sin esfuerzo.

Punto ocho: el dragón de juguete del estante pequeño perdió una de sus alas verdes. Búscala en la caja de cosas viejas y pégala con cuidado, sin apuro. Cuando esté listo, déjalo en la repisa más alta para que los niños no lo alcancen a romper de nuevo.

Punto nueve: preparar un café bien cargado para la tarde y dejar la taza limpia sobre la repisa. No olvides guardar el pan dulce en un recipiente cerrado. También sería bueno lavar la cafetera y secar bien el filtro antes de guardarlo en el armario.

Punto diez: la estrella dorada del móvil que cuelga del techo está torcida hacia la izquierda. Gírala con calma hasta que quede justo en el centro, mirando hacia la puerta. Revisa que los hilos estén firmes y que las demás figuras cuelguen a la misma altura.

Eso es todo, muchas gracias. Por favor confirma que escuchaste los diez puntos completos, desde el uno hasta el diez, sin saltarte ninguno.
"""
SHORT = {
    "A": "Primera parte del dictado: la manzana roja y la ballena azul.",
    "B": "Segunda parte del dictado: el tren antiguo y la montaña nevada.",
    "C": "Tercera parte: la guitarra española y el farol del jardín.",
}
LONG_WAV = "/tmp/dictado10.wav"
DUR_LONG = 217.0


def req(path, data=None, timeout=20):
    r = urllib.request.Request(PANEL + path) if data is None else urllib.request.Request(
        PANEL + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=timeout) as f:
        return json.load(f)


def state():
    return req("/state")


def post(path, data=None):
    return req(path, data or {})


def selftest(**kw):
    return post("/voice/selftest", kw)


def wait_for(fn, timeout=20.0, step=0.08):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            if fn():
                return True
        except Exception:
            pass
        time.sleep(step)
    return False


def af_duration(path):
    try:
        out = subprocess.run(["afinfo", path], capture_output=True, text=True).stdout
        m = re.search(r"estimated duration:\s*([0-9.]+)", out)
        return float(m.group(1)) if m else 0.0
    except Exception:
        return 0.0


def make_wav(name, text, rate=None):
    aiff = f"/tmp/{name}.aiff"; wav = f"/tmp/{name}.wav"
    cmd = ["say", "-v", "Paulina"] + (["-r", str(rate)] if rate else []) + ["-o", aiff]
    if name == "dictado10":
        txt = "/tmp/dictado10.txt"; open(txt, "w").write(text); cmd += ["-f", txt]
    else:
        cmd += [text]
    subprocess.run(cmd, check=True, capture_output=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@48000", "-c", "1", aiff, wav], check=True, capture_output=True)
    return wav


def ensure_audio():
    if not (os.path.exists(LONG_WAV) and af_duration(LONG_WAV) > 205):
        make_wav("dictado10", LONG_TEXT, rate=100)
    for k, txt in SHORT.items():
        p = f"/tmp/dict_{k}.wav"
        if not os.path.exists(p):
            make_wav(f"dict_{k}", txt)


_last_fire = 0.0


def gesture_fire():
    """Un deslizamiento ← (simulado, global). Respeta el enfriamiento de 0.9 s del detector."""
    global _last_fire
    dt = time.time() - _last_fire
    if dt < 1.05:
        time.sleep(1.05 - dt)
    r = post("/mic/gesture", {"simulate": "left"})
    _last_fire = time.time()
    return r.get("simulated", {})


def inject(name):
    r = selftest(inject_wav=f"/tmp/dict_{name}.wav")
    return r.get("inject", {})


def clean_voice():
    """Deja el panel colapsado, sin grabar, sin transcribir y con el modo de prueba activo."""
    if state().get("recording") or state().get("recording_starting"):
        selftest(cancel_recording=True)
        post("/ptt", {"down": False})
        time.sleep(0.25)
    wait_for(lambda: not state().get("transcribing"), 40)
    selftest(test_mode=True, suppress_live_input=True, simulate_failures=0)
    post("/collapse")
    time.sleep(0.35)


def reset_transcript():
    selftest(reset_voice_test=True)


def elapsed_seconds_from_pill(pill):
    m = re.search(r"(\d{2}):(\d{2})", pill or "")
    return int(m.group(1)) * 60 + int(m.group(2)) if m else -1


def deaccent(s):
    return "".join(c for c in unicodedata.normalize("NFD", s.lower()) if unicodedata.category(c) != "Mn")


import unicodedata  # noqa: E402

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("✓" if ok else "✗"), name, "·", detail, flush=True)


def main():
    ensure_audio()
    post("/mic/gesture", {"enabled": True})
    clean_voice()
    reset_transcript()
    s0 = state()
    check("modo de prueba de voz activo (no envía dictados al agente) y micrófono autorizado",
          s0.get("voice_test_mode") is True and s0.get("mic_permission") == "authorized" and not s0.get("recording"),
          f"test_mode={s0.get('voice_test_mode')} · mic={s0.get('mic_permission')} · píldora={s0.get('pill_text')!r}")

    # ================================================================== 1) indicador + cronómetro + colapsar no corta
    clean_voice(); reset_transcript()
    gesture_fire()
    rec = wait_for(lambda: state().get("recording") is True, 5)
    time.sleep(0.25)
    s = state(); p0 = s.get("pill_text") or ""; e0 = elapsed_seconds_from_pill(p0)
    time.sleep(2.3)
    s = state(); p1 = s.get("pill_text") or ""; e1 = elapsed_seconds_from_pill(p1)
    check("mientras escucha, la píldora muestra «🎤 Escuchando… mm:ss» y el cronómetro avanza",
          rec and p0.startswith("🎤 Escuchando…") and e0 >= 0 and e1 >= e0 + 2 and f"{e1 // 60:02d}:{e1 % 60:02d}" in p1,
          f"t0: {p0!r} ({e0}s) → t+2.3s: {p1!r} ({e1}s) · overlay={s.get('voice_overlay')!r} · dot={s.get('dot_kind')}")
    check("el estado de grabación es visible y sin atenuar (píldora alpha=1, overlay de escucha)",
          (s.get("voice_overlay") or "").startswith("🎤 Escuchando…") and s.get("dot_kind") == "recording" and float(s.get("panel_alpha") or 0) >= 0.95,
          f"overlay={s.get('voice_overlay')!r} · dot={s.get('dot_kind')} · alpha={s.get('panel_alpha')}")
    inj = inject("A")
    check("audio inyectado por el mismo camino del micrófono", inj.get("ok") is True and abs((inj.get("seconds") or 0) - 4.18) < 0.5, f"{inj}")
    post("/collapse"); time.sleep(0.7)
    s = state()
    check("colapsar el panel mientras dictas NO corta la grabación",
          s.get("recording") is True and not s.get("transcribing") and (s.get("voice_overlay") or "").startswith("🎤 Escuchando…") and (s.get("captured_seconds") or 0) >= 4.1 and (s.get("dictation_saved_len") or 0) == 0,
          f"recording={s.get('recording')} · overlay={s.get('voice_overlay')!r} · pill={s.get('pill_text')!r} · capturado={s.get('captured_seconds'):.2f}s")
    gesture_fire()
    wait_for(lambda: state().get("transcribing") is True, 3)
    ok = wait_for(lambda: (not state().get("transcribing")) and "manzana" in deaccent(state().get("last_voice_transcript") or ""), 30)
    tr = state().get("last_voice_transcript") or ""
    check("al detener con el gesto: transcribe y conserva el texto («manzana roja… ballena azul»)",
          ok and "manzana" in deaccent(tr) and "ballena" in deaccent(tr) and (state().get("dictation_saved_len") or 0) == 0,
          f"texto={tr!r}")

    # ================================================================== 2) interrupción no recuperable: aviso + conserva + reanuda
    clean_voice(); reset_transcript()
    gesture_fire(); wait_for(lambda: state().get("recording") is True, 5); time.sleep(0.25)
    inject("C"); time.sleep(0.25)
    selftest(simulate_interruption=True)
    ok_int = wait_for(lambda: (not state().get("transcribing")) and (state().get("dictation_saved_len") or 0) > 0, 30)
    time.sleep(0.25)
    s = state()
    check("interrupción del micrófono: se detiene, avisa con error visible y conserva lo dictado",
          ok_int and s.get("recording") is False and s.get("dot_kind") == "error" and "Micrófono interrumpido" in (s.get("last_message") or "") and (s.get("dictation_saved_len") or 0) > 20 and "guitarra" in deaccent(s.get("last_voice_transcript") or "") and (s.get("recording_interruptions") or 0) >= 1,
          f"recording={s.get('recording')} · dot={s.get('dot_kind')} · guardado={s.get('dictation_saved_len')} · msg={(s.get('last_message') or '')[:90]!r} · texto={s.get('last_voice_transcript')!r}")
    check("el aviso explica que puede continuar sin perder nada",
          "continuar" in (s.get("last_message") or "").lower() and "guard" in (s.get("last_message") or "").lower(),
          f"{s.get('last_message')!r}")
    gesture_fire(); ok_r = wait_for(lambda: state().get("recording") is True, 5); time.sleep(0.3)
    s = state(); pill = s.get("pill_text") or ""
    check("al reanudar, la píldora indica que continúa lo ya dictado", ok_r and "continúo" in pill and pill.startswith("🎤 Escuchando"),
          f"pill={pill!r} · guardado={s.get('dictation_saved_len')}")
    inject("A"); time.sleep(0.35)
    gesture_fire()
    wait_for(lambda: state().get("transcribing") is True, 3)
    ok = wait_for(lambda: (not state().get("transcribing")) and (state().get("dictation_saved_len") or 0) == 0 and "guitarra" in deaccent(state().get("last_voice_transcript") or "") and "manzana" in deaccent(state().get("last_voice_transcript") or ""), 40)
    tr = state().get("last_voice_transcript") or ""
    check("reanudar concatena lo anterior + lo nuevo intacto (guitarra/farol + manzana/ballena)",
          ok and "guitarra" in deaccent(tr) and "farol" in deaccent(tr) and "manzana" in deaccent(tr) and "ballena" in deaccent(tr) and "\n" in tr,
          f"texto={tr!r}")

    # ================================================================== 3) glitch recuperable: el motor se reinicia solo
    clean_voice(); reset_transcript()
    gesture_fire(); wait_for(lambda: state().get("recording") is True, 5); time.sleep(0.25)
    inject("C"); time.sleep(0.3)
    r = selftest(simulate_engine_restart=True)
    time.sleep(0.3)
    s = state()
    check("glitch de audio: el motor se reinicia solo, la grabación sigue y no se pierde lo capturado",
          r.get("engine_restarted") is True and s.get("recording") is True and (s.get("recording_restarts") or 0) >= 1 and (s.get("captured_seconds") or 0) >= 3.9 and (s.get("voice_overlay") or "").startswith("🎤 Escuchando…"),
          f"engine_restarted={r.get('engine_restarted')} · rec={s.get('recording')} · reinicios={s.get('recording_restarts')} · capturado={s.get('captured_seconds'):.2f}s · pill={s.get('pill_text')!r}")
    inject("A"); time.sleep(0.35)
    gesture_fire()
    wait_for(lambda: state().get("transcribing") is True, 3)
    ok = wait_for(lambda: (not state().get("transcribing")) and "guitarra" in deaccent(state().get("last_voice_transcript") or "") and "manzana" in deaccent(state().get("last_voice_transcript") or ""), 40)
    tr = state().get("last_voice_transcript") or ""
    check("tras el glitch se conserva todo lo capturado antes y después", ok and "guitarra" in deaccent(tr) and "manzana" in deaccent(tr), f"texto={tr!r}")

    # ================================================================== 3b) cancelar (Esc) durante la transcripción no envía nada después
    clean_voice(); reset_transcript()
    gesture_fire(); wait_for(lambda: state().get("recording") is True, 5); time.sleep(0.25)
    inject("A"); time.sleep(0.25)
    gesture_fire()
    tr_started = wait_for(lambda: state().get("transcribing") is True, 4)
    selftest(cancel_recording=True)  # igual que doble Esc / abortVoice
    stopped = wait_for(lambda: state().get("transcribing") is False, 2)
    time.sleep(3.0)  # deja terminar Whisper en segundo plano: su resultado debe ignorarse
    s_ab = state()
    check("cancelar durante la transcripción (Esc / abortVoice) descarta el dictado: aunque Whisper termine después, no se envía ni aparece",
          tr_started and stopped and not (s_ab.get("last_voice_transcript") or "") and not s_ab.get("recording") and not s_ab.get("transcribing") and not (s_ab.get("voice_overlay") or "") and (s_ab.get("dictation_saved_len") or 0) == 0,
          f"transcribiendo={tr_started}→{stopped} · texto={s_ab.get('last_voice_transcript')!r} · overlay={s_ab.get('voice_overlay')!r} · guardado={s_ab.get('dictation_saved_len')}")

    if os.environ.get("NEBU_DICTATION_QUICK") == "1":
        selftest(test_mode=False, suppress_live_input=False)
        post("/collapse"); time.sleep(0.3)
        okq = sum(1 for _, o, _ in results if o)
        print(f"\n{okq}/{len(results)} pruebas OK (modo rápido: sin dictado largo)")
        return 0 if okq == len(results) else 1

    # ================================================================== 4) DICTADO LARGO (3:35 min, 10 puntos)
    clean_voice(); reset_transcript()
    dlong = af_duration(LONG_WAV)
    print(f"— dictado largo: {dlong:.1f} s de audio TTS · 10 puntos · se probarán {max(190, int(dlong) - 20)} s reales de grabación continua", flush=True)
    gesture_fire()
    rec = wait_for(lambda: state().get("recording") is True, 5)
    r = selftest(inject_wav=LONG_WAV); inj = r.get("inject", {})
    check("audio largo inyectado (~3:35 min, 10 puntos) en la grabación en curso",
          rec and inj.get("ok") is True and (inj.get("seconds") or 0) > 210,
          f"segundos={inj.get('seconds'):.1f} · total_capturado={inj.get('total_seconds'):.1f}")

    t0 = time.time()
    target = 190.0   # el viejo tope de 3 min (180 s) habría cortado y enviado antes de esto
    samples = []; running = True; overlay_ok = True; tick_ok = True; auto_transcribed = False
    last_sample_t = -999
    while time.time() - t0 < target:
        s = state()
        el = time.time() - t0
        if not s.get("recording"):
            running = False
            break
        if s.get("transcribing") or (s.get("last_voice_transcript") or ""):
            auto_transcribed = True
        ov = s.get("voice_overlay") or ""
        pill = s.get("pill_text") or ""
        if not ov.startswith("🎤 Escuchando…") or not pill.startswith("🎤 Escuchando…"):
            overlay_ok = False
        if el - last_sample_t >= 5.0 or not samples:
            sec = elapsed_seconds_from_pill(pill)
            samples.append((round(el, 1), pill, sec))
            last_sample_t = el
        time.sleep(0.5)
    real = time.time() - t0
    s = state()
    check("DICTADO LARGO: a los 190 s reales sigue grabando (el tope de 180 s ya no existe) y no se auto-envió nada",
          running and s.get("recording") is True and not s.get("transcribing") and not auto_transcribed and (state().get("dictation_saved_len") or 0) == 0 and real >= 189.5,
          f"tiempo_real={real:.1f}s · recording={s.get('recording')} · transcribing={s.get('transcribing')} · auto_enviado={auto_transcribed} · pill={s.get('pill_text')!r}")
    tick_ok = len(samples) >= 4 and all(samples[i][2] >= 0 for i in range(len(samples))) and samples[-1][2] >= samples[0][2] + 150 and samples[-1][2] >= 180
    check("durante todo el dictado la píldora mantiene «🎤 Escuchando… mm:ss» con el cronómetro avanzando",
          overlay_ok and tick_ok,
          " · ".join(f"{t}s→{p!r}" for t, p, _ in [samples[0], samples[len(samples) // 2], samples[-1]]) if samples else "sin muestras")

    # detener con el gesto → transcripción por partes con progreso
    gesture_fire()
    started = wait_for(lambda: state().get("transcribing") is True, 4)
    t1 = time.time(); progress = []
    while time.time() - t1 < 360:
        s = state()
        ov = s.get("voice_overlay") or ""
        if ov.startswith("✍️ Transcribiendo"):
            for m in re.finditer(r"(\d+)/(\d+)", ov):
                tag = f"{m.group(1)}/{m.group(2)}"
                if tag not in progress:
                    progress.append(tag)
        if (not s.get("transcribing")) and (s.get("last_voice_transcript") or "").strip() and not s.get("recording"):
            break
        time.sleep(0.35)
    t_trans = time.time() - t1
    s = state(); tr = s.get("last_voice_transcript") or ""; norm = deaccent(tr)
    chunks_total = s.get("voice_chunks_total") or 0
    chunks_done = s.get("voice_chunks_done") or 0
    # Los 10 puntos del dictado: cada uno con sus dos ideas clave (no depende de si Whisper escribe
    # «Punto 1» o «Punto uno», o de cómo numera al cortar en pausas).
    point_pairs = [
        ("1", ["manzana", "compota"]),
        ("2", ["ballena", "lampara"]),
        ("3", ["tren", "rieles"]),
        ("4", ["montana", "cumbre"]),
        ("5", ["guitarra", "cuerdas"]),
        ("6", ["farol", "ampolleta"]),
        ("7", ["ventana", "cortina"]),
        ("8", ["dragon", "alas"]),
        ("9", ["cafe", "pan dulce"]),
        ("10", ["estrella", "hilos"]),
    ]
    missing_pts = [n for n, ks in point_pairs if not all(k in norm for k in ks)]
    missing = [k for _, ks in point_pairs for k in ks if k not in norm]
    tail_ok = "gracias" in norm and "completos" in norm and ("diez" in norm or "10" in norm)
    check("el dictado largo se transcribe COMPLETO: los 10 puntos (del 1 al 10) con sus ideas y palabras clave",
          started and not missing and not missing_pts and len(tr) > 2200,
          f"caracteres={len(tr)} · faltan_claves={missing} · faltan_puntos={missing_pts} · t_transcripción={t_trans:.1f}s")
    check("conserva también el cierre del dictado («muchas gracias… diez puntos completos»)",
          tail_ok, f"final={tr[-140:]!r}")
    check("transcripción por partes con progreso visible (dictado largo troceado)",
          chunks_total > 1 and chunks_done == chunks_total and (len(progress) >= 1 or chunks_total >= 2),
          f"partes={chunks_done}/{chunks_total} · progreso_visto={progress[:6]} · t={t_trans:.1f}s")
    check("estado final tras el dictado: sin grabar, sin guardado pendiente, sin error ni overlay",
          (not s.get("recording")) and (not s.get("transcribing")) and (s.get("dictation_saved_len") or 0) == 0 and not (s.get("voice_overlay") or "") and s.get("dot_kind") != "error" and s.get("collapsed") is True,
          f"rec={s.get('recording')} · transc={s.get('transcribing')} · guardado={s.get('dictation_saved_len')} · overlay={s.get('voice_overlay')!r} · dot={s.get('dot_kind')} · collapsed={s.get('collapsed')}")

    # limpieza: apagar modo de prueba
    selftest(test_mode=False, suppress_live_input=False)
    time.sleep(0.2)
    if state().get("recording") or state().get("recording_starting"):
        selftest(cancel_recording=True); time.sleep(0.2)
    post("/collapse"); time.sleep(0.3)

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
            selftest(test_mode=False, suppress_live_input=False, cancel_recording=True)
        except Exception:
            pass
        sys.exit(2)
