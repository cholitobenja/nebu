#!/bin/sh
# Arranca Nebu.app (panel + voz) si no está corriendo (idempotente).
set -e
cd "$(dirname "$0")/.."
if curl -fsS --max-time 1 http://127.0.0.1:47820/health >/dev/null 2>&1; then
  echo "panel ya está corriendo"
  exit 0
fi
[ -x "Nebu.app/Contents/MacOS/nebu-panel" ] || ./scripts/build-panel.sh
ROOT="$(pwd)"
set -- /usr/bin/open -g
[ -n "${NEBU_DEBUG:-}" ] && set -- "$@" --env "NEBU_DEBUG=$NEBU_DEBUG"
[ "$ROOT" != "$HOME/nebu" ] && set -- "$@" --env "NEBU_HOME=$ROOT"
"$@" "$ROOT/Nebu.app"
i=0
while [ "$i" -lt 30 ]; do
  sleep 0.15
  if curl -fsS --max-time 1 http://127.0.0.1:47820/health >/dev/null 2>&1; then
    echo "panel iniciado"
    exit 0
  fi
  i=$((i + 1))
done
echo "el panel no respondió" >&2
exit 1
