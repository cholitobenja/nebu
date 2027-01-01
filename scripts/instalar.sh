#!/bin/sh
# Instala y arranca Nebu desde la Terminal (recomendado).
# Uso: ./scripts/instalar.sh [--login]
#   --login  además crea el acceso en /Applications y el LaunchAgent de inicio de sesión.
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
for bin in node npm swiftc; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    if [ "$bin" = "swiftc" ]; then
      echo "Falta swiftc. Instala las Command Line Tools de Xcode: xcode-select --install" >&2
    else
      echo "Falta $bin. Instala Node.js 20 o superior (por ejemplo: brew install node)." >&2
    fi
    exit 1
  fi
done
MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
if [ "${MAJOR:-0}" -lt 20 ]; then
  echo "Se requiere Node.js 20 o superior (tienes $(node -v))." >&2
  exit 1
fi
if [ ! -d node_modules/playwright-core ]; then
  echo "· Instalando dependencia (npm ci)…"
  npm ci
fi
if [ ! -f config.json ]; then
  cp config.example.json config.json
  echo "· Creado config.json desde config.example.json (agrega tu API key en ⚙️)."
fi
chmod 600 config.json 2>/dev/null || true
echo "· Compilando helper y Nebu.app…"
./scripts/build-helper.sh
./scripts/build-panel.sh
if [ "${1:-}" = "--login" ]; then
  ./scripts/install-login.sh
fi
./scripts/start-panel.sh
echo "Listo. Nebu corre desde $ROOT; configura tu API key en el panel (⚙️)."
