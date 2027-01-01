#!/usr/bin/env python3
"""Pruebas de reacciones de Nebu sin tocar el cursor ni el portapapeles.

Uso: python3 scripts/reactions-test.py  (con el panel en marcha)
Verifica:
  - POST /react para las 16 animaciones extra (reacción, etiqueta y clip mostrado)
  - palabras clave y comandos escritos (vía hook de texto de /react)
  - baile con música (bucle, interrupción puntual y vuelta al baile)
  - modo fiesta (bucle, interrupción puntual y vuelta a la fiesta)
"""
import json, os, sys, time, urllib.request

P = os.environ.get("NEBU_PANEL_URL", "http://127.0.0.1:47820")


def req(path, data=None, timeout=5):
    r = urllib.request.Request(P + path) if data is None else urllib.request.Request(
        P + path, data=json.dumps(data).encode(), headers={"Content-Type": "application/json"}, method="POST")
    return json.load(urllib.request.urlopen(r, timeout=timeout))


def state():
    return req("/state")


def post(path, data=None):
    return req(path, {} if data is None else data)


def wait_for(pred, timeout=3.0):
    t0 = time.time()
    s = None
    while time.time() - t0 < timeout:
        s = state()
        if pred(s):
            return True, s
        time.sleep(0.05)
    return False, s


results = []


def check(name, cond, info=""):
    results.append(bool(cond))
    print(("✓" if cond else "✗"), name, ("· " + str(info)) if info else "", flush=True)


def clear_reaction():
    post("/react", {"kind": "mortal"})
    wait_for(lambda s: not s.get("nebu_reaction"), 2.2)


def main():
    s0 = state()
    # Las reacciones ambientales (música/fiesta) solo ocurren con Nebu flotando, no dentro de su lugarcito.
    restore_dock = bool(s0.get("docked_at_home"))
    if restore_dock:
        post("/lugarcito/call", {})
        wait_for(lambda s: not s.get("docked_at_home"), 3.0)
        time.sleep(0.3)
        s0 = state()
    base_eff = s0.get("nebu_effort", "default")
    base_disp = s0.get("nebu_displayed", "")
    check("panel responde y está en reposo", base_disp == f"nebu_esfuerzo_{base_eff}", (base_eff, base_disp))
    if s0.get("nebu_party_mode"):
        post("/react", {"kind": "party"})
        time.sleep(0.2)

    # 1) Animaciones extra por /react
    cases = [
        ("copy_short", "nebu_copia_feliz", "copy"), ("copy_long", "nebu_copia_larga", "copy"),
        ("download", "nebu_atrapa", "download"),
        ("hambre", "nebu_hambre", "keyword"), ("fiesta", "nebu_fiesta", "keyword"),
        ("dormir", "nebu_dormir", "keyword"), ("cafe", "nebu_cafe", "keyword"),
        ("command_baila", "nebu_baila", "command"), ("command_corre", "nebu_corre", "command"),
        ("command_vuela", "nebu_vuela", "command"), ("command_rey", "nebu_rey", "command"),
        ("detective_emote", "nebu_detective", "emote"), ("pomodoro", "nebu_pijama", "pomodoro"),
        ("battery", "nebu_bateria_baja", "battery"), ("mortal", "nebu_mortal", "drag"),
    ]
    for kind, exp, tag in cases:
        post("/react", {"kind": kind, "level": 12})
        time.sleep(0.14)
        s = state()
        ok = s.get("nebu_reaction") == exp and s.get("nebu_reaction_tag") == tag
        if kind != "mortal":
            ok = ok and s.get("nebu_displayed") == exp
        check(f"/react {kind} -> {exp}", ok, (s.get("nebu_reaction"), s.get("nebu_reaction_tag"), s.get("nebu_displayed")))
        if kind == "mortal":
            wait_for(lambda s: not s.get("nebu_reaction"), 2.0)
        else:
            clear_reaction()
        post("/speech/hide")

    # 2) Palabras clave y comandos escritos
    text_cases = [
        ("tengo hambre", "nebu_hambre", "keyword"), ("quiero fiesta", "nebu_fiesta", "keyword"),
        ("a dormir", "nebu_dormir", "keyword"), ("un café", "nebu_cafe", "keyword"),
        ("nebu baila", "nebu_baila", "command"), ("Nebu, corre!", "nebu_corre", "command"),
        ("nebu vuela alto", "nebu_vuela", "command"), ("Nebu... rey", "nebu_rey", "command"),
    ]
    for text, exp, tag in text_cases:
        post("/react", {"kind": "text", "text": text})
        time.sleep(0.16)
        s = state()
        ok = s.get("nebu_reaction") == exp and s.get("nebu_reaction_tag") == tag
        check(f"texto {text!r} -> {exp}", ok, (s.get("nebu_reaction"), s.get("nebu_reaction_tag")))
        clear_reaction()
    for text in ["cafetería", "durmiendo", "nebulosa", "reyes", "nebu correos"]:
        before = state().get("nebu_reaction")
        post("/react", {"kind": "text", "text": text})
        time.sleep(0.18)
        after = state().get("nebu_reaction")
        check(f"texto {text!r} no dispara reacción", before == after, after)

    # 3) Música: bucle, interrupción puntual y vuelta al baile
    wait_for(lambda s: not s.get("nebu_reaction"), 2.0)
    post("/react", {"kind": "music_on"})
    ok, s = wait_for(lambda s: s.get("nebu_reaction") == "nebu_baila" and s.get("nebu_reaction_tag") == "music", 1.5)
    check("música -> baile en bucle", ok and s.get("nebu_music") is True, (s.get("nebu_reaction"), s.get("nebu_music")))
    time.sleep(3.6)  # cruza un ciclo del sondeo automático
    s = state()
    check("el baile sigue activo (control manual)", s.get("nebu_reaction") == "nebu_baila" and s.get("nebu_music") is True, s.get("nebu_reaction"))
    post("/react", {"kind": "copy_short"})
    ok, s = wait_for(lambda s: s.get("nebu_reaction") == "nebu_copia_feliz", 1.0)
    check("reacción puntual interrumpe el baile", ok, s.get("nebu_reaction"))
    ok, s = wait_for(lambda s: s.get("nebu_reaction") == "nebu_baila" and s.get("nebu_reaction_tag") == "music", 2.6)
    check("al terminar la reacción vuelve a bailar", ok, (s.get("nebu_reaction"), s.get("nebu_reaction_tag")))
    post("/react", {"kind": "music_off"})
    ok, s = wait_for(lambda s: s.get("nebu_music") is False and not s.get("nebu_reaction"), 2.0)
    check("música off -> reposo", ok and s.get("nebu_displayed") == base_disp, (s.get("nebu_music"), s.get("nebu_reaction")))

    # 4) Modo fiesta: bucle, interrupción y vuelta
    post("/react", {"kind": "party"})
    ok, s = wait_for(lambda s: s.get("nebu_party_mode") is True and s.get("nebu_reaction") == "nebu_fiesta", 1.2)
    check("modo fiesta -> nebu_fiesta en bucle", ok, (s.get("nebu_party_mode"), s.get("nebu_reaction")))
    post("/react", {"kind": "hambre"})
    ok, s = wait_for(lambda s: s.get("nebu_reaction") == "nebu_hambre", 1.0)
    check("reacción puntual interrumpe la fiesta", ok, s.get("nebu_reaction"))
    ok, s = wait_for(lambda s: s.get("nebu_reaction") == "nebu_fiesta" and s.get("nebu_reaction_tag") == "party", 2.8)
    check("al terminar la reacción vuelve la fiesta", ok, (s.get("nebu_reaction"), s.get("nebu_reaction_tag")))
    post("/react", {"kind": "party"})
    ok, s = wait_for(lambda s: s.get("nebu_party_mode") is False and not s.get("nebu_reaction"), 2.0)
    check("fin de fiesta -> reposo sin cambiar esfuerzo", ok and s.get("nebu_displayed") == base_disp and s.get("nebu_effort") == base_eff,
          (s.get("nebu_party_mode"), s.get("nebu_reaction"), s.get("nebu_effort")))
    post("/speech/hide")
    if restore_dock:
        try:
            post("/lugarcito/dock", {})
            wait_for(lambda s: s.get("docked_at_home") is True, 3.0)
        except Exception:
            pass

    passed = sum(1 for x in results if x)
    print(f"\nReacciones Nebu: {passed}/{len(results)}")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print("✗ Error:", e)
        sys.exit(2)
