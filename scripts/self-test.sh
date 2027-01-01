#!/bin/sh
# Autodiagnóstico completo de Nebu (backend, helper, permisos, hotkeys, apps, atajos, turbo, memoria, portapapeles, anotaciones y latencia).
set -u
cd "$(dirname "$0")/.."
URL="${NEBU_BACKEND_URL:-http://127.0.0.1:47821}/selftest"
OUT="$(curl -s --max-time 70 "$URL" 2>/dev/null)"
if [ -z "$OUT" ]; then
  echo "✗ No pude conectar con el backend de Nebu en 127.0.0.1:47821"
  echo "  Inicia Nebu o ejecuta: ./scripts/start-panel.sh"
  exit 1
fi
OUT="$OUT" python3 - <<'PY'
import json, sys, os
try:
    d = json.loads(os.environ.get("OUT", ""))
except Exception as e:
    print("✗ Respuesta inválida del backend:", e)
    sys.exit(1)
if not d.get("ok") and "checks" not in d:
    print("✗", d.get("error", "el autodiagnóstico no se pudo ejecutar"))
    sys.exit(1)
checks = d.get("checks", [])
passed = d.get("passed", 0); total = d.get("total", len(checks))
print("Nebu · autodiagnóstico")
print("=" * 56)
for c in checks:
    mark = "✓" if c.get("ok") else "✗"
    print(f"{mark} {c.get('name','?'):<24} {c.get('detail','')}")
print("=" * 56)
m = d.get("metrics", {}) or {}
lat = m.get("latency_ms"); tin = m.get("in_tokens"); tout = m.get("out_tokens"); model = m.get("model")
extra = ""
if lat is not None:
    extra = f" · latencia {lat} ms · {tin} in / {tout} out tokens · {model}"
print(f"{'✅' if passed == total else '⚠️'} {passed}/{total} correctas · {d.get('ms',0)} ms{extra}")
sys.exit(0 if passed == total else 1)
PY
