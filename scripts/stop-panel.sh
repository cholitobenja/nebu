#!/bin/sh
# Detiene Nebu.app (panel + voz).
if pkill -f 'Nebu.app/Contents/MacOS/nebu-panel' 2>/dev/null || pkill -f 'Dive.app/Contents/MacOS/dive-panel' 2>/dev/null || pkill -f 'Skydive.app/Contents/MacOS/skydive-panel' 2>/dev/null || pkill -x nebu-panel 2>/dev/null || pkill -x dive-panel 2>/dev/null; then
  echo "panel detenido"
else
  echo "el panel no estaba corriendo"
fi
