#!/bin/sh
# Instala accesos cómodos para Nebu:
#  - enlace en /Applications (Spotlight/Launchpad/Dock)
#  - LaunchAgent para que el panel arranque solo al iniciar sesión
set -e
cd "$(dirname "$0")/.."
APP="$(pwd)/Nebu.app"
UID_NUM="$(id -u)"

# limpiar instalaciones anteriores (Skydive / Dive)
launchctl bootout "gui/$UID_NUM/local.skydive.panel" 2>/dev/null || true
launchctl bootout "gui/$UID_NUM/local.dive.panel" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/local.skydive.panel.plist" "$HOME/Library/LaunchAgents/local.dive.panel.plist" /Applications/Skydive.app /Applications/Dive.app "$HOME/Applications/Dive.app" 2>/dev/null || true

# 1) Enlace en /Applications
if ln -sfn "$APP" /Applications/Nebu.app 2>/dev/null; then
  echo "OK: /Applications/Nebu.app -> $APP"
else
  mkdir -p "$HOME/Applications"
  ln -sfn "$APP" "$HOME/Applications/Nebu.app"
  echo "OK: ~/Applications/Nebu.app -> $APP"
fi

# 2) LaunchAgent (inicio de sesión). NEBU_HOME apunta a esta carpeta; NEBU_DEBUG solo si se pide
#    explícitamente al instalar en modo desarrollo (NEBU_DEBUG=1 ./scripts/install-login.sh).
ROOT="$(pwd)"
PLIST="$HOME/Library/LaunchAgents/local.nebu.panel.plist"
mkdir -p "$HOME/Library/LaunchAgents"
ENV_DEBUG=""
if [ -n "${NEBU_DEBUG:-}" ]; then ENV_DEBUG="		<string>--env</string>
		<string>NEBU_DEBUG=1</string>
"; fi
cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>local.nebu.panel</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/bin/open</string>
		<string>-g</string>
		<string>--env</string>
		<string>NEBU_HOME=$ROOT</string>
${ENV_DEBUG}		<string>$APP</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
</dict>
</plist>
PLISTEOF
launchctl bootout "gui/$UID_NUM/local.nebu.panel" 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$PLIST" 2>/dev/null || launchctl load -w "$PLIST" 2>/dev/null || true
echo "OK: LaunchAgent $PLIST"
launchctl list 2>/dev/null | grep -i 'nebu.panel' || true
